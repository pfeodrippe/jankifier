package segment

import (
	"bytes"
	"testing"

	"github.com/hashicorp/raft-wal/fs"
	"github.com/hashicorp/raft-wal/types"
)

// TestAudit_WAL2_DoubleCrashCRCBypass reproduces both double-crash CRC bypass paths in recoverTail().
func TestAudit_WAL2_DoubleCrashCRCBypass(t *testing.T) {
	t.Run("PathA_offsetsLen_skips_CRC_on_torn_second_commit", func(t *testing.T) {
		dir := t.TempDir()
		vfs := fs.New()
		filer := NewFiler(dir, vfs)
		info := types.SegmentInfo{
			ID:        1,
			BaseIndex: 1,
			MinIndex:  1,
			SizeLimit: 64 * 1024,
			Codec:     0,
		}

		// Step 1: Create segment and commit Entry 1 (100 bytes).
		w1, err := filer.Create(info)
		if err != nil {
			t.Fatal(err)
		}
		if err := w1.Append([]types.LogEntry{{Index: 1, Data: bytes.Repeat([]byte("A"), 100)}}); err != nil {
			t.Fatal(err)
		}
		w1.Close()

		// File layout after Commit 1:
		// [0..32):   FileHeader (32B)
		// [32..144): Entry 1 (8B hdr + 100B data + 4B pad = 112B)
		// [144..152): Commit 1 (8B)
		// Next writeOffset = 152.

		// Step 2 (Crash 1): Simulate an uncommitted batch write of Entry 2 (100B -> 112B at 152..264)
		// and Entry 3 (100B -> 112B at 264..376) that crashed before FrameCommit reached disk.
		wf, err := vfs.OpenWriter(dir, FileName(info))
		if err != nil {
			t.Fatal(err)
		}
		buf := make([]byte, 112*2)
		_ = writeFrame(buf[0:112], frameHeader{typ: FrameEntry, len: 100}, bytes.Repeat([]byte("B"), 100))
		_ = writeFrame(buf[112:224], frameHeader{typ: FrameEntry, len: 100}, bytes.Repeat([]byte("C"), 100))
		if _, err := wf.WriteAt(buf, 152); err != nil {
			t.Fatal(err)
		}
		wf.Close()

		// Step 3 (Recovery 1): RecoverTail rewinds writeOffset back to 152 (Commit 1),
		// WITHOUT zeroing bytes [152..376] (leaving Entry 3 intact at offset 264!).
		w2, err := filer.RecoverTail(info)
		if err != nil {
			t.Fatal(err)
		}
		if got := w2.LastIndex(); got != 1 {
			t.Fatalf("Recovery 1 expected LastIndex=1, got %d", got)
		}
		// Now in Run 2, Raft appends Entry 2' (92 bytes -> 104B frame + 8B Commit = 112B, landing at 152..264!)
		// Note: 152 + 104 + 8 = 264 — right before leftover Entry 3 at offset 264!
		goodPayload := bytes.Repeat([]byte("D"), 92)
		if err := w2.Append([]types.LogEntry{{Index: 2, Data: goodPayload}}); err != nil {
			t.Fatal(err)
		}
		w2.Close()

		// Step 4 (Crash 2): Simulate a torn write during Entry 2's Append where Commit 2' at [256..264)
		// hit disk out-of-order, while Entry 2's payload at [160..252) was torn/corrupted!
		// (Commit 2's CRC no longer matches Entry 2's payload!)
		wf2, err := vfs.OpenWriter(dir, FileName(info))
		if err != nil {
			t.Fatal(err)
		}
		corruptBytes := bytes.Repeat([]byte("X"), 92)
		if _, err := wf2.WriteAt(corruptBytes, 152+frameHeaderLen); err != nil {
			t.Fatal(err)
		}
		wf2.Close()

		// Step 5 (Recovery 2): RecoverTail MUST reject Commit 2' because its CRC is invalid!
		// BUG: Because leftover Entry 3 from Crash 1 is still at offset 264,
		// finalCommit.offsetsLen (2) < len(offsets) (3), so recoverTail() SKIPS CRC verification
		// and commits the TORN/CORRUPT Entry 2'!
		w3, err := filer.RecoverTail(info)
		if err != nil {
			t.Fatal(err)
		}
		defer w3.Close()

		t.Logf("Recovery 2 LastIndex = %d (should have rewound to 1 because Commit 2' CRC is invalid!)", w3.LastIndex())
		if w3.LastIndex() != 2 {
			t.Fatalf("bug did not reproduce, LastIndex=%d", w3.LastIndex())
		}
		got, err := w3.GetLog(2)
		if err != nil {
			t.Fatalf("GetLog(2) failed: %v", err)
		}
		defer got.Close()
		t.Logf("CONFIRMED: RecoverTail accepted torn/corrupt Entry 2 (CRC bypassed!): got=%q", string(got.Bs[:16]))
		if !bytes.Equal(got.Bs, corruptBytes) {
			t.Fatalf("expected corrupt bytes, got %q", string(got.Bs))
		}
	})

	t.Run("PathB_prevCommit_not_CRC_checked_after_prior_bad_commit", func(t *testing.T) {
		dir := t.TempDir()
		vfs := fs.New()
		filer := NewFiler(dir, vfs)
		info := types.SegmentInfo{
			ID:        2,
			BaseIndex: 1,
			MinIndex:  1,
			SizeLimit: 64 * 1024,
			Codec:     0,
		}

		// Step 1: Commit Entry 1 (100B -> 32..144, Commit 1 at 144..152).
		w1, err := filer.Create(info)
		if err != nil {
			t.Fatal(err)
		}
		if err := w1.Append([]types.LogEntry{{Index: 1, Data: bytes.Repeat([]byte("A"), 100)}}); err != nil {
			t.Fatal(err)
		}
		w1.Close()

		// Step 2 (Crash 1): Torn batch of Entry 2 (100B at 152..264) + Entry 3 (100B at 264..376) + Commit 2 (BAD CRC at 376..384).
		wf, err := vfs.OpenWriter(dir, FileName(info))
		if err != nil {
			t.Fatal(err)
		}
		buf := make([]byte, 112*2+8)
		_ = writeFrame(buf[0:112], frameHeader{typ: FrameEntry, len: 100}, bytes.Repeat([]byte("B"), 100))
		_ = writeFrame(buf[112:224], frameHeader{typ: FrameEntry, len: 100}, bytes.Repeat([]byte("C"), 100))
		_ = writeFrameHeader(buf[224:232], frameHeader{typ: FrameCommit, crc: 0xdeadbeef})
		if _, err := wf.WriteAt(buf, 152); err != nil {
			t.Fatal(err)
		}
		wf.Close()

		// Step 3 (Recovery 1): CRC of Commit 2 fails -> rewinds to 152 WITHOUT zeroing [152..384]!
		w2, err := filer.RecoverTail(info)
		if err != nil {
			t.Fatal(err)
		}
		if w2.LastIndex() != 1 {
			t.Fatalf("expected LastIndex=1, got %d", w2.LastIndex())
		}
		// Run 2 appends Entry 2' (92B -> 152..256) + Commit 2' (256..264), then crashes with torn payload in Entry 2'!
		if err := w2.Append([]types.LogEntry{{Index: 2, Data: bytes.Repeat([]byte("D"), 92)}}); err != nil {
			t.Fatal(err)
		}
		w2.Close()

		wf2, err := vfs.OpenWriter(dir, FileName(info))
		if err != nil {
			t.Fatal(err)
		}
		corruptBytes := bytes.Repeat([]byte("Z"), 92)
		if _, err := wf2.WriteAt(corruptBytes, 152+frameHeaderLen); err != nil {
			t.Fatal(err)
		}
		wf2.Close()

		// Step 4 (Recovery 2):
		// prevCommit = Commit 2' (at 256, BAD CRC!)
		// finalCommit = leftover Commit 2 (at 376, BAD CRC!)
		// recoverTail checks finalCommit's CRC -> fails -> blindly rewinds to prevCommit WITHOUT checking prevCommit's CRC!
		w3, err := filer.RecoverTail(info)
		if err != nil {
			t.Fatal(err)
		}
		defer w3.Close()

		t.Logf("PathB Recovery 2 LastIndex = %d (should be 1!)", w3.LastIndex())
		if w3.LastIndex() != 2 {
			t.Fatalf("PathB did not reproduce, LastIndex=%d", w3.LastIndex())
		}
		got, err := w3.GetLog(2)
		if err != nil {
			t.Fatal(err)
		}
		defer got.Close()
		t.Logf("CONFIRMED PathB: RecoverTail blindly rewound to unverified corrupt prevCommit: got=%q", string(got.Bs[:16]))
	})
}
