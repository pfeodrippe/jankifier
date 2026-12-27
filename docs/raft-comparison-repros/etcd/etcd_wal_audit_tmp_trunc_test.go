package wal

import (
	"errors"
	"io"
	"os"
	"path/filepath"
	"testing"

	"go.uber.org/zap/zaptest"

	"go.etcd.io/etcd/server/v3/storage/wal/walpb"
	"go.etcd.io/raft/v3/raftpb"
)

func TestAuditFilePipelineMissingOTruncCorruptsWAL(t *testing.T) {
	origSegSize := SegmentSizeBytes
	SegmentSizeBytes = 1024
	t.Cleanup(func() { SegmentSizeBytes = origSegSize })

	lg := zaptest.NewLogger(t)

	t.Run("empty_state_after_restart_causes_unrepairable_ErrCRCMismatch", func(t *testing.T) {
		dir := t.TempDir()
		w, err := Create(lg, dir, []byte("cluster-metadata"))
		if err != nil {
			t.Fatalf("Create: %v", err)
		}

		// Fill segment 0 so the next Save triggers cut().
		// Use a HardState with large fields so StateType is written to 0.tmp on cut().
		hs := &raftpb.HardState{Term: new(uint64(5)), Vote: new(uint64(0x8e9e05c52164694d)), Commit: new(uint64(100))}
		payload := make([]byte, 900)
		for i := range payload {
			payload[i] = 0x41
		}
		if err := w.Save(hs, []*raftpb.Entry{{Term: new(uint64(5)), Index: new(uint64(1)), Data: payload}}); err != nil {
			t.Fatalf("Save 1: %v", err)
		}
		// Trigger first cut(): writes CrcType + MetadataType + StateType to 0.tmp and renames to seg 1.
		if err := w.Save(hs, []*raftpb.Entry{{Term: new(uint64(5)), Index: new(uint64(2)), Data: payload}}); err != nil {
			t.Fatalf("Save 2 (triggers cut): %v", err)
		}
		if err := w.Close(); err != nil {
			t.Fatalf("Close: %v", err)
		}

		// Simulate a crash during cut() right AFTER w.sync() on 0.tmp and BEFORE os.Rename("0.tmp", seg1):
		// move seg1 back to "0.tmp" so disk state matches the exact pre-rename crash point.
		names, err := readWALNames(lg, dir)
		if err != nil || len(names) != 2 {
			t.Fatalf("expected 2 wal files, got %v (err=%v)", names, err)
		}
		seg1 := filepath.Join(dir, names[1])
		tmp0 := filepath.Join(dir, "0.tmp")
		if err := os.Rename(seg1, tmp0); err != nil {
			t.Fatalf("rename seg1 -> 0.tmp: %v", err)
		}

		// Restart: Open + ReadAll (note: ReadAll leaves w.state == nil, and filePipeline starts at count=0 -> opens 0.tmp WITHOUT O_TRUNC).
		w2, err := Open(lg, dir, &walpb.Snapshot{})
		if err != nil {
			t.Fatalf("Open after crash 1: %v", err)
		}
		if _, _, _, err := w2.ReadAll(); err != nil {
			t.Fatalf("ReadAll after crash 1: %v", err)
		}

		// Append entries with empty HardState (typical leader/follower append before commit advances).
		// Segment 0 is already >= SegmentSizeBytes, so Save triggers cut(), reusing 0.tmp WITHOUT O_TRUNC!
		// Because w2.state is empty, cut() writes ONLY CrcType + MetadataType, leaving the old StateType record right after!
		if err := w2.Save(&raftpb.HardState{}, []*raftpb.Entry{{Term: new(uint64(5)), Index: new(uint64(3)), Data: []byte("new")}}); err != nil {
			t.Fatalf("Save after restart: %v", err)
		}
		// Even a CLEAN Close() (not even a second crash!) leaves seg1 permanently corrupted!
		if err := w2.Close(); err != nil {
			t.Fatalf("Close after cut 2: %v", err)
		}

		// Reopen: fails with unrepairable ErrCRCMismatch!
		w3, err := Open(lg, dir, &walpb.Snapshot{})
		if err != nil {
			t.Fatalf("Open 3: %v", err)
		}
		_, _, _, readErr := w3.ReadAll()
		_ = w3.Close()
		t.Logf("ReadAll error on cleanly closed WAL: %v", readErr)
		if !errors.Is(readErr, ErrCRCMismatch) {
			t.Fatalf("expected ErrCRCMismatch, got: %v", readErr)
		}

		// Verify wal.Repair CANNOT repair it!
		if repaired := Repair(lg, dir); repaired {
			t.Fatalf("expected Repair to return false on ErrCRCMismatch, got true")
		}
		t.Log("CONFIRMED: WAL fails with ErrCRCMismatch and Repair() returns false (permanently unrecoverable)")
	})

	t.Run("smaller_hardstate_after_restart_leaves_stale_tail_bytes", func(t *testing.T) {
		dir := t.TempDir()
		w, err := Create(lg, dir, []byte("cluster-metadata"))
		if err != nil {
			t.Fatalf("Create: %v", err)
		}
		hsBig := &raftpb.HardState{Term: new(uint64(0x7fffffffffffffff)), Vote: new(uint64(0x8e9e05c52164694d)), Commit: new(uint64(0x7fffffffffffffff))}
		payload := make([]byte, 900)
		for i := range payload {
			payload[i] = 0x42
		}
		if err := w.Save(hsBig, []*raftpb.Entry{{Term: new(uint64(5)), Index: new(uint64(1)), Data: payload}}); err != nil {
			t.Fatalf("Save 1: %v", err)
		}
		if err := w.Save(hsBig, []*raftpb.Entry{{Term: new(uint64(5)), Index: new(uint64(2)), Data: payload}}); err != nil {
			t.Fatalf("Save 2: %v", err)
		}
		if err := w.Close(); err != nil {
			t.Fatalf("Close: %v", err)
		}

		names, err := readWALNames(lg, dir)
		if err != nil || len(names) != 2 {
			t.Fatalf("expected 2 wal files, got %v (err=%v)", names, err)
		}
		if err := os.Rename(filepath.Join(dir, names[1]), filepath.Join(dir, "0.tmp")); err != nil {
			t.Fatalf("rename seg1 -> 0.tmp: %v", err)
		}

		w2, err := Open(lg, dir, &walpb.Snapshot{})
		if err != nil {
			t.Fatalf("Open 2: %v", err)
		}
		if _, _, _, err := w2.ReadAll(); err != nil {
			t.Fatalf("ReadAll 2: %v", err)
		}

		// Save with a smaller HardState (e.g. Vote: 0, small Term/Commit -> shorter varint encoding).
		hsSmall := &raftpb.HardState{Term: new(uint64(6)), Vote: new(uint64(0)), Commit: new(uint64(2))}
		if err := w2.Save(hsSmall, []*raftpb.Entry{{Term: new(uint64(6)), Index: new(uint64(3)), Data: []byte("ok")}}); err != nil {
			t.Fatalf("Save with smaller HardState: %v", err)
		}
		if err := w2.Close(); err != nil {
			t.Fatalf("Close 2: %v", err)
		}

		w3, err := Open(lg, dir, &walpb.Snapshot{})
		if err != nil {
			t.Fatalf("Open 3: %v", err)
		}
		_, _, _, readErr := w3.ReadAll()
		_ = w3.Close()
		t.Logf("ReadAll error with smaller HardState: %v (is UnexpectedEOF=%v, is CRCMismatch=%v)",
			readErr, errors.Is(readErr, io.ErrUnexpectedEOF), errors.Is(readErr, ErrCRCMismatch))
		if readErr == nil {
			t.Fatalf("expected WAL corruption error, got nil")
		}
	})
}
