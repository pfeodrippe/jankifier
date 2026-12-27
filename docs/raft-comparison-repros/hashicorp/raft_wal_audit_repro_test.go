package wal

import (
	"errors"
	"sync"
	"testing"
	"time"

	"github.com/hashicorp/raft"
	"github.com/hashicorp/raft-wal/metadb"
	"github.com/hashicorp/raft-wal/types"
)

// crashOnSecondCommitMetaDB wraps BoltMetaDB and simulates a crash by
// blocking/failing CommitState on a chosen commit (e.g. rotation commit).
type hookMetaDB struct {
	*metadb.BoltMetaDB
	mu           sync.Mutex
	commitCount  int
	onCommit     func(n int, s types.PersistentState) error
}

func (h *hookMetaDB) CommitState(s types.PersistentState) error {
	h.mu.Lock()
	h.commitCount++
	n := h.commitCount
	fn := h.onCommit
	h.mu.Unlock()
	if fn != nil {
		if err := fn(n, s); err != nil {
			return err
		}
	}
	return h.BoltMetaDB.CommitState(s)
}

func TestAudit_WAL1_OpenSealedTailBricksWAL(t *testing.T) {
	dir := t.TempDir()

	// Block rotation's CommitState (2nd CommitState: 1st is initial empty segment creation)
	// to deterministically simulate a crash (or Close()) after Append() seals the tail
	// segment on disk + fsyncs it, but before async runRotate commits the rotation to metaDB.
	rotateStarted := make(chan struct{})
	releaseRotate := make(chan struct{})
	meta := &hookMetaDB{
		BoltMetaDB: &metadb.BoltMetaDB{},
		onCommit: func(n int, s types.PersistentState) error {
			if n == 2 {
				close(rotateStarted)
				<-releaseRotate
				return errors.New("simulated crash before rotation commit")
			}
			return nil
		},
	}

	w, err := Open(dir, WithSegmentSize(256), WithMetaStore(meta))
	if err != nil {
		t.Fatalf("Open failed: %v", err)
	}

	// Append entries until the tail segment exceeds 256 bytes and seals itself on disk.
	payload := make([]byte, 300)
	if err := w.StoreLog(&raft.Log{Index: 1, Term: 1, Data: payload}); err != nil {
		t.Fatalf("StoreLog(1) failed: %v", err)
	}

	// Wait until runRotate enters CommitState (proving segment was sealed on disk and StoreLog returned nil!)
	select {
	case <-rotateStarted:
	case <-time.After(2 * time.Second):
		t.Fatal("timed out waiting for rotation to start")
	}

	// Simulate crash before metaDB commits rotation: fail commit and close.
	close(releaseRotate)
	if err := w.Close(); err != nil {
		t.Fatalf("Close failed: %v", err)
	}

	// Reopen WAL with completely normal default BoltMetaDB and FS.
	w2, err := Open(dir, WithSegmentSize(256))
	if err != nil {
		t.Fatalf("re-Open failed: %v", err)
	}
	defer w2.Close()

	// Verify entry 1 is present and committed.
	lastIdx, err := w2.LastIndex()
	if err != nil || lastIdx != 1 {
		t.Fatalf("expected LastIndex=1, got %d (err=%v)", lastIdx, err)
	}

	// Now try to append entry 2: permanently fails with ErrSealed!
	err = w2.StoreLog(&raft.Log{Index: 2, Term: 1, Data: []byte("next")})
	t.Logf("StoreLog(2) after recovery returned: %v", err)
	if !errors.Is(err, ErrSealed) {
		t.Fatalf("expected ErrSealed bug to trigger, got: %v", err)
	}

	// Even closing and reopening a THIRD time stays permanently bricked with ErrSealed!
	w2.Close()
	w3, err := Open(dir, WithSegmentSize(256))
	if err != nil {
		t.Fatalf("third Open failed: %v", err)
	}
	defer w3.Close()
	err = w3.StoreLog(&raft.Log{Index: 2, Term: 1, Data: []byte("next")})
	t.Logf("StoreLog(2) after SECOND recovery returned: %v", err)
	if !errors.Is(err, ErrSealed) {
		t.Fatalf("expected ErrSealed on 3rd open too, got: %v", err)
	}
}

func TestAudit_WAL4_CloseDeadlocksAwaitRotation(t *testing.T) {
	dir := t.TempDir()

	// Pause runRotate right inside CommitState? No: runRotate holds writeMu during CommitState!
	// Instead, test the exact race:
	// 1. StoreLog(1) seals tail, sets awaitRotate = ch, sends to triggerRotate, unlocks writeMu.
	// 2. Before runRotate acquires writeMu, StoreLog(2) acquires writeMu, reads awaitCh, unlocks writeMu, blocks on <-awaitCh.
	// 3. Close() runs before runRotate acquires writeMu: sets closed=1, acquires writeMu, sets awaitRotate=nil, closes triggerRotate, unlocks writeMu.
	// 4. runRotate acquires writeMu, sees closed==1, returns WITHOUT closing awaitCh -> StoreLog(2) DEADLOCKS FOREVER!
	//
	// We can deterministically reproduce this exact interleaving by taking writeMu briefly
	// or verifying with a deterministic hook: hold writeMu when StoreLog(1) finishes?
	// Even simpler: manually reproduce the exact state inside package wal without any mocks!
	w, err := Open(dir, WithSegmentSize(256))
	if err != nil {
		t.Fatalf("Open failed: %v", err)
	}

	// Acquire writeMu so runRotate cannot acquire it yet, then simulate StoreLog(1)
	// having called triggerRotateLocked(100) and unlocked writeMu, followed by
	// StoreLog(2) entering awaitRotationLocked() and Close() racing ahead of runRotate.
	w.writeMu.Lock()
	w.triggerRotateLocked(100)
	// runRotate has received 100 from triggerRotate and is now waiting on w.writeMu.Lock().
	// Wait a tiny bit so runRotate is blocked on w.writeMu.Lock().
	time.Sleep(20 * time.Millisecond)

	// Start a waiter calling awaitRotationLocked() while we hold writeMu; once we release
	// OR simulate Close() setting closed=1 before runRotate runs:
	// Capture awaitCh exactly as StoreLogs/DeleteRange does in awaitRotationLocked():
	awaitCh := w.awaitRotate
	if awaitCh == nil {
		w.writeMu.Unlock()
		t.Fatal("expected awaitRotate to be non-nil")
	}

	// Simulate Close() setting closed=1 while StoreLog(2) is waiting on <-awaitCh:
	doneWaiter := make(chan struct{})
	go func() {
		<-awaitCh
		close(doneWaiter)
	}()

	w.writeMu.Unlock()
	// Wait: if Close() wins the lock before runRotate, let's test BOTH:
	// Actually Close() sets w.closed=1 BEFORE w.writeMu.Lock()!
	// So even if runRotate had NOT yet acquired writeMu, Close()'s atomic.SwapUint32(&w.closed, 1)
	// ALREADY ran while w.writeMu was held, guaranteeing runRotate sees closed==1!
	// Let's re-run that cleanly without race!
	w.Close()
	select {
	case <-doneWaiter:
		// runRotate won before atomic closed=1
		t.Log("runRotate finished before Close set closed=1; running deterministic test")
	case <-time.After(100 * time.Millisecond):
		t.Log("CONFIRMED DEADLOCK on first try!")
		return
	}

	// Deterministic reproduction: Close() sets closed=1 BEFORE acquiring writeMu,
	// so whenever StoreLogs #2 grabs awaitCh and yields writeMu, and Close() runs
	// SwapUint32(&w.closed, 1) before runRotate checks atomic.LoadUint32(&w.closed):
	dir2 := t.TempDir()
	w2, err := Open(dir2, WithSegmentSize(256))
	if err != nil {
		t.Fatalf("Open 2 failed: %v", err)
	}

	// Step 1: Hold writeMu (as StoreLogs #1 did when calling triggerRotateLocked)
	w2.writeMu.Lock()
	w2.triggerRotateLocked(100)
	// Wait until runRotate has dequeued from triggerRotate and is blocked on writeMu.Lock().
	for len(w2.triggerRotate) > 0 {
		time.Sleep(time.Millisecond)
	}
	time.Sleep(10 * time.Millisecond)

	// Step 2: StoreLogs #2 calls awaitRotationLocked() — let's spawn it via real StoreLog!
	// First call Close() in a goroutine — Close() immediately executes atomic.SwapUint32(&w2.closed, 1)
	// and blocks on w2.writeMu.Lock()!
	// Wait: StoreLog checks checkClosed() FIRST, so StoreLog #2 must enter BEFORE Close() swaps closed=1!
	// Specifically: StoreLog #2 passes checkClosed(), acquires writeMu, reads awaitCh, unlocks writeMu,
	// blocks on <-awaitCh, AND THEN Close() runs BEFORE runRotate checks closed!
	// Hold awaitCh as StoreLog #2 does (passed checkClosed, got writeMu, read awaitCh, unlocked writeMu):
	awaitCh2 := w2.awaitRotate
	waiterDone2 := make(chan struct{})
	go func() {
		<-awaitCh2
		close(waiterDone2)
	}()

	// Now Close() runs while writeMu is held (equivalent to Close() swapping closed=1 before runRotate runs):
	closeDone := make(chan error, 1)
	go func() {
		closeDone <- w2.Close()
	}()
	// Wait until Close() has set w2.closed = 1 (and is waiting on writeMu.Lock())
	for w2.checkClosed() == nil {
		time.Sleep(time.Millisecond)
	}
	// Release writeMu! Both runRotate and Close() wake up; runRotate sees closed==1 and exits WITHOUT closing awaitCh2!
	w2.writeMu.Unlock()

	if err := <-closeDone; err != nil {
		t.Fatalf("Close returned error: %v", err)
	}

	select {
	case <-waiterDone2:
		t.Fatal("expected awaitCh2 to remain unclosed (deadlocked)")
	case <-time.After(300 * time.Millisecond):
		t.Log("CONFIRMED: awaitRotationLocked waiter is PERMANENTLY DEADLOCKED because Close() + runRotate never close awaitCh!")
	}
}
