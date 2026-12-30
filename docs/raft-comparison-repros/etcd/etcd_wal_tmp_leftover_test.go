package wal

import (
	"bytes"
	"errors"
	"io"
	"os"
	"path/filepath"
	"testing"

	"go.uber.org/zap"

	"go.etcd.io/etcd/server/v3/storage/wal/walpb"
	"go.etcd.io/raft/v3/raftpb"
)

// What a 0.tmp left by a crash in cut() does to the next cut(), which writes over it without
// O_TRUNC (filePipeline.alloc). With the hard states a member writes, the old bytes read as a torn
// tail, which etcd's own startup repairs. They stop it for good in one case: the cut after the
// restart writes an empty hard state (a follower restarted in the same term, its first Ready with
// entries and no new hard state: ReadAll does not restore w.state), and the member stops again
// before it saves anything else.
//
// Copy to server/storage/wal/, then: cd server && go test -v -run TestAuditTmpLeftover ./storage/wal/
func TestAuditTmpLeftover(t *testing.T) {
	SegmentSizeBytes = 4096
	defer func() { SegmentSizeBytes = 64 * 1000 * 1000 }()
	state := func(commit uint64) *raftpb.HardState {
		term, vote := uint64(5), uint64(0x8e9e05c52164694d)
		return &raftpb.HardState{Term: &term, Vote: &vote, Commit: &commit}
	}
	for _, c := range []struct {
		name  string
		first *raftpb.HardState // Saved with the entries that make the member cut again.
		then  *raftpb.HardState // Saved after it, before the member stops; nil: nothing is.
	}{
		{"hard state saved with the entries", state(4), nil},
		{"empty hard state, another saved after", &raftpb.HardState{}, state(4)},
		{"empty hard state, stopped at once", &raftpb.HardState{}, nil},
	} {
		t.Run(c.name, func(t *testing.T) {
			lg, dir := zap.NewNop(), filepath.Join(t.TempDir(), "wal")
			check := func(err error) {
				t.Helper()
				if err != nil {
					t.Fatal(err)
				}
			}
			w, err := Create(lg, dir, bytes.Repeat([]byte("m"), 21))
			check(err)
			index := uint64(0)
			fill := func(hs *raftpb.HardState) string { // Saves until cut() made a second segment.
				for {
					names, err := readWALNames(lg, dir)
					check(err)
					if len(names) == 2 {
						return filepath.Join(dir, names[1])
					}
					index++
					term, at := uint64(5), index
					check(w.Save(hs, []*raftpb.Entry{{Term: &term, Index: &at, Data: bytes.Repeat([]byte("x"), 3000)}}))
				}
			}
			// The crash: the new segment written and synced as 0.tmp, not renamed yet.
			segment := fill(state(3))
			check(w.Close())
			check(os.Rename(segment, filepath.Join(dir, "0.tmp")))

			w, err = Open(lg, dir, &walpb.Snapshot{})
			check(err)
			_, _, _, err = w.ReadAll()
			check(err)
			fill(c.first)
			if c.then != nil {
				check(w.Save(c.then, nil))
			}
			check(w.Close())

			w, err = Open(lg, dir, &walpb.Snapshot{})
			check(err)
			_, _, _, err = w.ReadAll()
			w.Close()
			t.Logf("reopened: %v", err)
			// bootstrap.go: only io.ErrUnexpectedEOF is repaired; any other error is fatal.
			if err != nil && (!errors.Is(err, io.ErrUnexpectedEOF) || !Repair(lg, dir)) {
				t.Errorf("etcd does not start on this WAL again: %v", err)
			}
		})
	}
}
