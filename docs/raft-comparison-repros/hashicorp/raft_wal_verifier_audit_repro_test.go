package verifier

import (
	"bytes"
	"errors"
	"testing"
	"time"

	"github.com/hashicorp/raft"
	"github.com/hashicorp/raft-wal/metrics"
)

func TestAudit_WAL5_VerifierFalsePositiveOnTailTruncation(t *testing.T) {
	isCP := func(l *raft.Log) (bool, error) {
		return bytes.Equal(l.Data, []byte("CP")), nil
	}

	leaderReports := make(chan VerificationReport, 4)
	followerReports := make(chan VerificationReport, 4)

	leader := NewLogStore(raft.NewInmemStore(), isCP, func(r VerificationReport) {
		leaderReports <- r
	}, &metrics.NoOpCollector{})
	defer leader.Close()

	follower := NewLogStore(raft.NewInmemStore(), isCP, func(r VerificationReport) {
		followerReports <- r
	}, &metrics.NoOpCollector{})
	defer follower.Close()

	// 1. Both leader and follower agree on index 1 (CP) and index 2.
	cp1 := &raft.Log{Index: 1, Term: 1, Type: raft.LogCommand, Data: []byte("CP")}
	e2 := &raft.Log{Index: 2, Term: 1, Type: raft.LogCommand, Data: []byte("entry-2")}
	if err := leader.StoreLogs([]*raft.Log{cp1, e2}); err != nil {
		t.Fatal(err)
	}
	// Replicate 1 and 2 to follower (clone so Extensions copy cleanly)
	cp1Copy := *cp1
	e2Copy := *e2
	if err := follower.StoreLogs([]*raft.Log{&cp1Copy, &e2Copy}); err != nil {
		t.Fatal(err)
	}

	// Drain initial checkpoint reports (for index 1)
	<-leaderReports
	<-followerReports

	// 2. Follower receives an uncommitted conflicting entry at index 3 from a deposed leader in term 1.
	conflict3 := &raft.Log{Index: 3, Term: 1, Type: raft.LogCommand, Data: []byte("uncommitted-conflict")}
	if err := follower.StoreLog(conflict3); err != nil {
		t.Fatal(err)
	}

	// 3. New leader in term 2 writes committed entry 3 and checkpoint at index 4.
	real3 := &raft.Log{Index: 3, Term: 2, Type: raft.LogCommand, Data: []byte("committed-entry-3")}
	cp4 := &raft.Log{Index: 4, Term: 2, Type: raft.LogCommand, Data: []byte("CP")}
	if err := leader.StoreLogs([]*raft.Log{real3, cp4}); err != nil {
		t.Fatal(err)
	}
	lr := <-leaderReports
	if lr.Err != nil {
		t.Fatalf("leader report failed: %v", lr.Err)
	}

	// 4. Follower resolves log conflict by truncating index 3 via DeleteRange(3, 3),
	// then appending leader's [real3, cp4].
	if err := follower.DeleteRange(3, 3); err != nil {
		t.Fatal(err)
	}
	real3Copy := *real3
	cp4Copy := *cp4
	if err := follower.StoreLogs([]*raft.Log{&real3Copy, &cp4Copy}); err != nil {
		t.Fatal(err)
	}

	// 5. Follower's verifier falsely reports ErrChecksumMismatch ("in-flight corruption")!
	select {
	case fr := <-followerReports:
		t.Logf("Follower VerificationReport: Range=%s Expected=%08x Written=%08x Read=%08x Err=%v",
			fr.Range, fr.ExpectedSum, fr.WrittenSum, fr.ReadSum, fr.Err)
		var mismatch ErrChecksumMismatch
		if !errors.As(fr.Err, &mismatch) {
			t.Fatalf("expected false-positive ErrChecksumMismatch, got: %v", fr.Err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("timed out waiting for follower report")
	}
}
