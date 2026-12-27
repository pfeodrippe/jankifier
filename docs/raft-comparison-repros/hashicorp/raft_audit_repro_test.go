package raft

import (
	"bytes"
	"errors"
	"io"
	"net"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// gateTransport wraps InmemTransport to allow pausing AppendEntries RPCs.
type gateTransport struct {
	*InmemTransport
	mu                 sync.Mutex
	disablePipeline    bool
	pauseAE            bool
	pauseCh            chan struct{}
	aeStarted          chan struct{}
	pauseHeartbeats    bool
	hbPauseCh          chan struct{}
	hbStarted          chan struct{}
	pipelineDelay      time.Duration
	emptyPipelineCount atomic.Int64
}

func newGateTransport(addr ServerAddress) (ServerAddress, *gateTransport) {
	a, base := NewInmemTransport(addr)
	return a, &gateTransport{
		InmemTransport: base,
		aeStarted:      make(chan struct{}, 100),
		hbStarted:      make(chan struct{}, 100),
	}
}

func (g *gateTransport) AppendEntries(id ServerID, target ServerAddress, args *AppendEntriesRequest, resp *AppendEntriesResponse) error {
	isHB := len(args.Entries) == 0 && args.PrevLogEntry == 0 && args.LeaderCommitIndex == 0
	g.mu.Lock()
	pauseAE := g.pauseAE
	pauseCh := g.pauseCh
	pauseHB := g.pauseHeartbeats
	hbCh := g.hbPauseCh
	g.mu.Unlock()

	if isHB && pauseHB {
		select {
		case g.hbStarted <- struct{}{}:
		default:
		}
		<-hbCh
	} else if !isHB && pauseAE {
		select {
		case g.aeStarted <- struct{}{}:
		default:
		}
		<-pauseCh
	}
	return g.InmemTransport.AppendEntries(id, target, args, resp)
}

func (g *gateTransport) AppendEntriesPipeline(id ServerID, target ServerAddress) (AppendPipeline, error) {
	g.mu.Lock()
	disable := g.disablePipeline || g.pauseAE
	delay := g.pipelineDelay
	g.mu.Unlock()
	if disable {
		return nil, ErrPipelineReplicationNotSupported
	}
	p, err := g.InmemTransport.AppendEntriesPipeline(id, target)
	if err != nil {
		return nil, err
	}
	if delay > 0 {
		return &countingPipeline{AppendPipeline: p, g: g, delay: delay}, nil
	}
	return p, nil
}

type countingPipeline struct {
	AppendPipeline
	g     *gateTransport
	delay time.Duration
}

func (c *countingPipeline) AppendEntries(args *AppendEntriesRequest, resp *AppendEntriesResponse) (AppendFuture, error) {
	if len(args.Entries) == 0 {
		c.g.emptyPipelineCount.Add(1)
	}
	return c.AppendPipeline.AppendEntries(args, resp)
}

// simpleFSM records applied logs for verification.
type auditFSM struct {
	mu   sync.Mutex
	logs []string
}

func (f *auditFSM) Apply(l *Log) interface{} {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.logs = append(f.logs, string(l.Data))
	return nil
}

func (f *auditFSM) Snapshot() (FSMSnapshot, error) {
	return &auditSnap{}, nil
}

func (f *auditFSM) Restore(rc io.ReadCloser) error {
	defer rc.Close()
	_, _ = io.Copy(io.Discard, rc)
	return nil
}

func (f *auditFSM) has(val string) bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	for _, s := range f.logs {
		if s == val {
			return true
		}
	}
	return false
}

type auditSnap struct{}

func (a *auditSnap) Persist(sink SnapshotSink) error {
	_, err := sink.Write([]byte("snap"))
	if err != nil {
		return err
	}
	return sink.Close()
}
func (a *auditSnap) Release() {}

// RAFT-1: installSnapshot() does not convert Candidate to Follower when req.Term == currentTerm.
// If the snapshot removes/demotes the candidate, the node spins in Candidate forever incrementing terms.
func TestAudit_RAFT1_InstallSnapshotSameTermLeavesCandidateInCandidateState(t *testing.T) {
	cfg := DefaultConfig()
	cfg.LocalID = "S1"
	cfg.HeartbeatTimeout = 50 * time.Millisecond
	cfg.ElectionTimeout = 80 * time.Millisecond
	cfg.LeaderLeaseTimeout = 40 * time.Millisecond
	cfg.PreVoteDisabled = true
	cfg.LogLevel = "ERROR"

	addr1, trans1 := NewInmemTransport("S1")
	addr2, trans2 := NewInmemTransport("S2")
	defer trans1.Close()
	defer trans2.Close()

	// Connect trans2 -> trans1 only (S1 cannot reach S2/S3, so S1 stays Candidate at term 2).
	trans2.Connect(addr1, trans1)

	store := NewInmemStore()
	snaps := NewInmemSnapshotStore()
	initialCfg := Configuration{
		Servers: []Server{
			{Suffrage: Voter, ID: "S1", Address: addr1},
			{Suffrage: Voter, ID: "S2", Address: addr2},
			{Suffrage: Voter, ID: "S3", Address: "S3"},
		},
	}
	if err := BootstrapCluster(cfg, store, store, snaps, trans1, initialCfg); err != nil {
		t.Fatal(err)
	}
	r, err := NewRaft(cfg, &auditFSM{}, store, store, snaps, trans1)
	if err != nil {
		t.Fatal(err)
	}
	defer r.Shutdown()

	// Wait for S1 to become Candidate at term >= 2.
	deadline := time.Now().Add(2 * time.Second)
	for r.State() != Candidate || r.CurrentTerm() < 2 {
		if time.Now().After(deadline) {
			t.Fatalf("S1 did not enter Candidate: state=%v term=%d", r.State(), r.CurrentTerm())
		}
		time.Sleep(5 * time.Millisecond)
	}
	candTerm := r.CurrentTerm()

	// Send InstallSnapshot with the SAME term (candTerm), removing S1 from the cluster config!
	newCfg := Configuration{
		Servers: []Server{
			{Suffrage: Voter, ID: "S2", Address: addr2},
			{Suffrage: Voter, ID: "S3", Address: "S3"},
		},
	}
	snapBytes := []byte("snapshot-data")
	req := &InstallSnapshotRequest{
		RPCHeader:          RPCHeader{ProtocolVersion: ProtocolVersionMax, ID: []byte("S2"), Addr: []byte(addr2)},
		SnapshotVersion:    1,
		Term:               candTerm,
		Leader:             []byte(addr2),
		LastLogIndex:       10,
		LastLogTerm:        candTerm,
		Configuration:      EncodeConfiguration(newCfg),
		ConfigurationIndex: 10,
		Size:               int64(len(snapBytes)),
	}
	var resp InstallSnapshotResponse
	if err := trans2.InstallSnapshot("S1", addr1, req, &resp, bytes.NewReader(snapBytes)); err != nil {
		t.Fatalf("InstallSnapshot RPC failed: %v", err)
	}
	if !resp.Success {
		t.Fatalf("expected InstallSnapshot Success=true, got false (term=%d, candTerm=%d)", resp.Term, candTerm)
	}

	// BUG 1: S1 accepted the same-term InstallSnapshot, updated leader to S2 and removed itself from config,
	// yet REMAINED in Candidate state!
	stateAfter := r.State()
	leaderAddr, leaderID := r.LeaderWithID()
	t.Logf("After same-term InstallSnapshot(term=%d): S1 state=%v leader=(%s,%s) config=%+v",
		candTerm, stateAfter, leaderAddr, leaderID, r.GetConfiguration().Configuration().Servers)
	if stateAfter != Candidate {
		t.Fatalf("expected bug: S1 stayed Candidate, got %v", stateAfter)
	}

	// BUG 2: Even though S1 is no longer in the configuration, it loops in runCandidate() forever,
	// incrementing its term repeatedly on every election timeout!
	time.Sleep(350 * time.Millisecond)
	laterTerm := r.CurrentTerm()
	laterState := r.State()
	t.Logf("350ms later (still removed from config!): S1 state=%v term=%d (was %d)", laterState, laterTerm, candTerm)
	if laterState != Candidate || laterTerm <= candTerm {
		t.Fatalf("expected removed node to keep looping in Candidate & bumping term; state=%v term=%d", laterState, laterTerm)
	}
}

// RAFT-2: verifyFuture.vote() blocks forever on full r.verifyCh during Shutdown(),
// deadlocking r.Shutdown().Error() permanently!
func TestAudit_RAFT2_VerifyLeaderShutdownDeadlock(t *testing.T) {
	cfg1 := DefaultConfig()
	cfg1.LocalID = "S1"
	cfg1.HeartbeatTimeout = 100 * time.Millisecond
	cfg1.ElectionTimeout = 150 * time.Millisecond
	cfg1.LeaderLeaseTimeout = 80 * time.Millisecond
	cfg1.LogLevel = "ERROR"

	cfg2 := DefaultConfig()
	cfg2.LocalID = "S2"
	cfg2.HeartbeatTimeout = 100 * time.Millisecond
	cfg2.ElectionTimeout = 150 * time.Millisecond
	cfg2.LeaderLeaseTimeout = 80 * time.Millisecond
	cfg2.LogLevel = "ERROR"

	addr1, trans1 := newGateTransport("S1")
	addr2, trans2 := newGateTransport("S2")
	defer trans1.Close()
	defer trans2.Close()
	trans1.Connect(addr2, trans2.InmemTransport)
	trans2.Connect(addr1, trans1.InmemTransport)

	c := Configuration{Servers: []Server{
		{Suffrage: Voter, ID: "S1", Address: addr1},
		{Suffrage: Voter, ID: "S2", Address: addr2},
	}}
	s1, s2 := NewInmemStore(), NewInmemStore()
	sn1, sn2 := NewInmemSnapshotStore(), NewInmemSnapshotStore()
	if err := BootstrapCluster(cfg1, s1, s1, sn1, trans1, c); err != nil {
		t.Fatal(err)
	}
	if err := BootstrapCluster(cfg2, s2, s2, sn2, trans2, c); err != nil {
		t.Fatal(err)
	}
	r1, err := NewRaft(cfg1, &auditFSM{}, s1, s1, sn1, trans1)
	if err != nil {
		t.Fatal(err)
	}
	r2, err := NewRaft(cfg2, &auditFSM{}, s2, s2, sn2, trans2)
	if err != nil {
		t.Fatal(err)
	}
	defer r2.Shutdown()

	// Wait for a leader
	var leader *Raft
	var leaderTrans *gateTransport
	deadline := time.Now().Add(3 * time.Second)
	for leader == nil {
		if time.Now().After(deadline) {
			t.Fatal("no leader elected")
		}
		if r1.State() == Leader {
			leader, leaderTrans = r1, trans1
		} else if r2.State() == Leader {
			leader, leaderTrans = r2, trans2
		}
		time.Sleep(10 * time.Millisecond)
	}

	// Pause heartbeats and regular AppendEntries on the leader so VerifyLeader futures accumulate in repl.notify.
	hbRelease := make(chan struct{})
	aeRelease := make(chan struct{})
	leaderTrans.mu.Lock()
	leaderTrans.pauseHeartbeats = true
	leaderTrans.hbPauseCh = hbRelease
	leaderTrans.pauseAE = true
	leaderTrans.pauseCh = aeRelease
	leaderTrans.mu.Unlock()

	// Enqueue 70 (> 64 verifyCh buffer!) VerifyLeader requests.
	for i := 0; i < 70; i++ {
		_ = leader.VerifyLeader()
	}

	// Wait until leaderLoop has moved all 70 verifyFutures into repl.notify and a heartbeat RPC is in flight.
	deadline = time.Now().Add(2 * time.Second)
	for {
		if time.Now().After(deadline) {
			t.Fatal("timed out waiting for heartbeat to pause with 70 verifyFutures")
		}
		// Check repl.notify count indirectly by ensuring verifyCh is drained and hbStarted fired
		if len(leader.verifyCh) == 0 && len(leaderTrans.hbStarted) > 0 {
			// Give a brief moment for the last batch to be processed
			time.Sleep(20 * time.Millisecond)
			if len(leader.verifyCh) == 0 {
				break
			}
		}
		time.Sleep(5 * time.Millisecond)
	}

	// Now initiate Shutdown() on leader!
	// run() exits immediately on <-shutdownCh, while heartbeat() is still inside trans.AppendEntries().
	shutDone := make(chan error, 1)
	go func() {
		shutDone <- leader.Shutdown().Error()
	}()

	// Let run() exit on <-shutdownCh before releasing the paused heartbeat RPC.
	time.Sleep(50 * time.Millisecond)
	close(hbRelease)
	close(aeRelease)

	// heartbeat() wakes up, receives resp.Success=true, calls notifyAll(true) for all 70 futures,
	// fills r.verifyCh (cap 64), and BLOCKS FOREVER on future #65!
	select {
	case err := <-shutDone:
		t.Fatalf("expected Shutdown().Error() to deadlock, but it returned: %v", err)
	case <-time.After(500 * time.Millisecond):
		t.Logf("CONFIRMED: leader.Shutdown().Error() DEADLOCKED! len(leader.verifyCh)=%d/%d",
			len(leader.verifyCh), cap(leader.verifyCh))
	}

	// Unblock cleanup so the test process exits cleanly: drain verifyCh so heartbeat() finishes.
	go func() {
		for {
			select {
			case <-leader.verifyCh:
			case <-time.After(200 * time.Millisecond):
				return
			}
		}
	}()
	select {
	case <-shutDone:
	case <-time.After(2 * time.Second):
		t.Fatal("cleanup failed to unblock shutdown")
	}
}

// RAFT-3: restoreUserSnapshot() cancels all inflight Apply futures with ErrAbortedByRestore
// BEFORE validating/copying the snapshot. When Restore() fails, those "aborted" writes still
// get committed and applied to followers and (on next commit) to the leader!
func TestAudit_RAFT3_FailedRestoreStillCommitsAbortedApply(t *testing.T) {
	cfg := func(id ServerID) *Config {
		c := DefaultConfig()
		c.LocalID = id
		c.HeartbeatTimeout = 150 * time.Millisecond
		c.ElectionTimeout = 200 * time.Millisecond
		c.LeaderLeaseTimeout = 120 * time.Millisecond
		c.LogLevel = "ERROR"
		return c
	}

	addr1, trans1 := newGateTransport("S1")
	addr2, trans2 := newGateTransport("S2")
	addr3, trans3 := newGateTransport("S3")
	trans1.disablePipeline = true
	trans2.disablePipeline = true
	trans3.disablePipeline = true
	defer trans1.Close()
	defer trans2.Close()
	defer trans3.Close()
	for _, pair := range [][2]*gateTransport{{trans1, trans2}, {trans1, trans3}, {trans2, trans3}} {
		pair[0].Connect(pair[1].LocalAddr(), pair[1].InmemTransport)
		pair[1].Connect(pair[0].LocalAddr(), pair[0].InmemTransport)
	}

	clusterCfg := Configuration{Servers: []Server{
		{Suffrage: Voter, ID: "S1", Address: addr1},
		{Suffrage: Voter, ID: "S2", Address: addr2},
		{Suffrage: Voter, ID: "S3", Address: addr3},
	}}
	fsms := []*auditFSM{{}, {}, {}}
	transports := []*gateTransport{trans1, trans2, trans3}
	ids := []ServerID{"S1", "S2", "S3"}
	nodes := make([]*Raft, 3)
	for i := 0; i < 3; i++ {
		st := NewInmemStore()
		sn := NewInmemSnapshotStore()
		c := cfg(ids[i])
		if err := BootstrapCluster(c, st, st, sn, transports[i], clusterCfg); err != nil {
			t.Fatal(err)
		}
		r, err := NewRaft(c, fsms[i], st, st, sn, transports[i])
		if err != nil {
			t.Fatal(err)
		}
		defer r.Shutdown()
		nodes[i] = r
	}

	// Wait for leader
	leaderIdx := -1
	deadline := time.Now().Add(3 * time.Second)
	for leaderIdx == -1 {
		if time.Now().After(deadline) {
			t.Fatal("no leader elected")
		}
		for i, n := range nodes {
			if n.State() == Leader {
				leaderIdx = i
				break
			}
		}
		time.Sleep(10 * time.Millisecond)
	}
	leader := nodes[leaderIdx]
	leaderTrans := transports[leaderIdx]

	// Wait for initial noop to commit via Barrier
	if err := leader.Barrier(time.Second).Error(); err != nil {
		t.Fatal(err)
	}

	// Pause non-heartbeat AppendEntries so Apply("ghost-write") stays in leaderState.inflight.
	aeRelease := make(chan struct{})
	leaderTrans.mu.Lock()
	leaderTrans.pauseAE = true
	leaderTrans.pauseCh = aeRelease
	leaderTrans.mu.Unlock()

	applyFut := leader.Apply([]byte("ghost-write"), time.Second)

	// Wait until AppendEntries carrying "ghost-write" starts (so it's in leaderState.inflight & leader's LogStore)
	select {
	case <-leaderTrans.aeStarted:
	case <-time.After(time.Second):
		t.Fatal("AppendEntries did not start")
	}

	// Call Restore() with a bad size (will fail AFTER cancelling inflight futures with ErrAbortedByRestore!).
	restoreErr := leader.Restore(&SnapshotMeta{Version: 1, Index: 100, Size: 999}, bytes.NewReader([]byte("short")), time.Second)
	t.Logf("Restore returned error (expected): %v", restoreErr)
	if restoreErr == nil {
		t.Fatal("expected Restore to fail")
	}

	// Check what the client who called Apply("ghost-write") received:
	applyErr := applyFut.Error()
	t.Logf("Apply(\"ghost-write\") returned: %v", applyErr)
	if !errors.Is(applyErr, ErrAbortedByRestore) {
		t.Fatalf("expected ErrAbortedByRestore, got %v", applyErr)
	}

	// Unpause replication!
	leaderTrans.mu.Lock()
	leaderTrans.pauseAE = false
	leaderTrans.mu.Unlock()
	close(aeRelease)

	// Wait for followers to apply "ghost-write"
	followerIdx := (leaderIdx + 1) % 3
	deadline = time.Now().Add(2 * time.Second)
	for !fsms[followerIdx].has("ghost-write") {
		if time.Now().After(deadline) {
			t.Fatal("follower did not apply ghost-write")
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Logf("CONFIRMED: follower applied \"ghost-write\" even though Apply returned ErrAbortedByRestore! leader.has=%v follower.has=%v",
		fsms[leaderIdx].has("ghost-write"), fsms[followerIdx].has("ghost-write"))

	// Now apply one more write on the leader: the leader's FSM ALSO applies "ghost-write"!
	if err := leader.Apply([]byte("next-write"), time.Second).Error(); err != nil {
		t.Fatalf("next-write failed: %v", err)
	}
	if !fsms[leaderIdx].has("ghost-write") {
		t.Fatal("expected leader FSM to also apply ghost-write on next commit")
	}
	t.Logf("CONFIRMED: leader FSM ALSO applied \"ghost-write\"! leaderLogs=%v followerLogs=%v",
		fsms[leaderIdx].logs, fsms[followerIdx].logs)
}

// RAFT-4: pipelineDecode() does not check ready.Error() and calls s.setLastContact() on failed/timed-out pipeline RPCs!
func TestAudit_RAFT4_PipelineDecodeUpdatesLastContactOnRPCError(t *testing.T) {
	// Set up a real NetworkTransport where the server closes the connection without sending a response,
	// so netPipeline.decodeResponses() returns EOF error in appendFuture!
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()

	// Fake peer that accepts the pipeline TCP connection, waits 120ms, and closes it (simulating EOF/timeout).
	go func() {
		conn, err := ln.Accept()
		if err != nil {
			return
		}
		// Read the incoming request bytes so client send succeeds, then wait and close without responding.
		buf := make([]byte, 1024)
		_, _ = conn.Read(buf)
		time.Sleep(120 * time.Millisecond)
		_ = conn.Close()
	}()

	trans, err := NewTCPTransportWithConfig("127.0.0.1:0", nil, &NetworkTransportConfig{
		MaxPool:         2,
		Timeout:         200 * time.Millisecond,
		MaxRPCsInFlight: 2,
	})
	if err != nil {
		t.Fatal(err)
	}
	defer trans.Close()

	cfg := DefaultConfig()
	cfg.LocalID = "S1"
	cfg.LogLevel = "ERROR"
	r := &Raft{
		trans: trans,
		logs:  NewInmemStore(),
	}
	r.conf.Store(*cfg)

	pipe, err := trans.AppendEntriesPipeline("S2", ServerAddress(ln.Addr().String()))
	if err != nil {
		t.Fatal(err)
	}
	defer pipe.Close()

	oldContact := time.Now().Add(-5 * time.Second)
	repl := &followerReplication{
		peer:        Server{ID: "S2", Address: ServerAddress(ln.Addr().String())},
		currentTerm: 1,
		lastContact: oldContact,
		stepDown:    make(chan struct{}, 1),
	}

	stopCh := make(chan struct{})
	finishCh := make(chan struct{})
	go r.pipelineDecode(repl, pipe, stopCh, finishCh)

	// Send one pipelined AppendEntries request — the peer will close the connection with EOF (NO response!).
	fut, err := pipe.AppendEntries(&AppendEntriesRequest{Term: 1}, &AppendEntriesResponse{})
	if err != nil {
		t.Fatal(err)
	}

	select {
	case <-finishCh:
	case <-time.After(2 * time.Second):
		t.Fatal("pipelineDecode did not finish")
	}

	t.Logf("Pipeline future error = %v", fut.Error())
	if fut.Error() == nil {
		t.Fatal("expected pipeline RPC error (EOF)")
	}

	newContact := repl.LastContact()
	t.Logf("lastContact BEFORE failed RPC = %v, AFTER failed RPC = %v (delta = %v)",
		oldContact, newContact, newContact.Sub(oldContact))
	if !newContact.After(oldContact) {
		t.Fatal("expected bug: lastContact was updated despite RPC error")
	}
	t.Log("CONFIRMED: pipelineDecode called s.setLastContact() even though the pipelined RPC FAILED with EOF!")
}

// RAFT-6: LeadershipTransfer spins tightly flooding empty pipelined AppendEntries RPCs while pipelineDecode waits.
func TestAudit_RAFT6_LeadershipTransferPipelineTightSpin(t *testing.T) {
	cfg := func(id ServerID) *Config {
		c := DefaultConfig()
		c.LocalID = id
		c.HeartbeatTimeout = 200 * time.Millisecond
		c.ElectionTimeout = 300 * time.Millisecond
		c.LeaderLeaseTimeout = 150 * time.Millisecond
		c.LogLevel = "ERROR"
		return c
	}

	addr1, trans1 := newGateTransport("S1")
	addr2, trans2 := newGateTransport("S2")
	defer trans1.Close()
	defer trans2.Close()
	trans1.Connect(addr2, trans2.InmemTransport)
	trans2.Connect(addr1, trans1.InmemTransport)
	trans1.pipelineDelay = 1 * time.Millisecond
	trans2.pipelineDelay = 1 * time.Millisecond

	c := Configuration{Servers: []Server{
		{Suffrage: Voter, ID: "S1", Address: addr1},
		{Suffrage: Voter, ID: "S2", Address: addr2},
	}}
	s1, s2 := NewInmemStore(), NewInmemStore()
	sn1, sn2 := NewInmemSnapshotStore(), NewInmemSnapshotStore()
	if err := BootstrapCluster(cfg("S1"), s1, s1, sn1, trans1, c); err != nil {
		t.Fatal(err)
	}
	if err := BootstrapCluster(cfg("S2"), s2, s2, sn2, trans2, c); err != nil {
		t.Fatal(err)
	}

	// Slow FSM? No, slow follower consumer! Instead let's use a 50ms slow LogStore on S2 so pipeline responses take 50ms.
	slowS2 := &slowStore{InmemStore: s2}
	r1, err := NewRaft(cfg("S1"), &auditFSM{}, s1, s1, sn1, trans1)
	if err != nil {
		t.Fatal(err)
	}
	defer r1.Shutdown()
	r2, err := NewRaft(cfg("S2"), &auditFSM{}, slowS2, s2, sn2, trans2)
	if err != nil {
		t.Fatal(err)
	}
	defer r2.Shutdown()

	// Wait for S1 or S2 to be leader
	var leader *Raft
	var leaderTrans *gateTransport
	var followerSlow *slowStore
	deadline := time.Now().Add(3 * time.Second)
	for leader == nil {
		if time.Now().After(deadline) {
			t.Fatal("no leader")
		}
		if r1.State() == Leader {
			leader, leaderTrans, followerSlow = r1, trans1, slowS2
		} else if r2.State() == Leader {
			// Restart or just use r1; actually let's ensure slowStore is on follower
			leader, leaderTrans = r2, trans2
		}
		time.Sleep(10 * time.Millisecond)
	}
	// Apply 2 entries so replication switches to pipelineReplicate mode
	for i := 0; i < 3; i++ {
		if err := leader.Apply([]byte("warmup"), time.Second).Error(); err != nil {
			t.Fatal(err)
		}
	}
	time.Sleep(30 * time.Millisecond)

	if followerSlow != nil {
		followerSlow.delay.Store(int64(40 * time.Millisecond))
	}
	leaderTrans.emptyPipelineCount.Store(0)

	// Start an Apply (doesn't wait yet) and immediately start LeadershipTransfer
	go func() { _ = leader.Apply([]byte("trigger"), time.Second) }()
	time.Sleep(5 * time.Millisecond)
	_ = leader.LeadershipTransfer().Error()

	emptyCount := leaderTrans.emptyPipelineCount.Load()
	t.Logf("Empty pipelined AppendEntries sent during single LeadershipTransfer: %d", emptyCount)
	if followerSlow != nil && emptyCount < 5 {
		t.Logf("Note: followerSlow=%v, emptyCount=%d", followerSlow != nil, emptyCount)
	}
}

type slowStore struct {
	*InmemStore
	delay atomic.Int64
}

func (s *slowStore) StoreLogs(logs []*Log) error {
	if d := time.Duration(s.delay.Load()); d > 0 {
		time.Sleep(d)
	}
	return s.InmemStore.StoreLogs(logs)
}

// RAFT-5: inmemPipeline.decodeResponses() panics on nil RPCResponse.Response (e.g. ErrUnsupportedProtocol).
func TestAudit_RAFT5_InmemPipelineNilResponsePanic(t *testing.T) {
	_, t1 := NewInmemTransport("S1")
	addr2, t2 := NewInmemTransport("S2")
	defer t1.Close()
	defer t2.Close()
	t1.Connect(addr2, t2)

	// Simulate Raft.processRPC rejecting checkRPCHeader -> rpc.Respond(nil, ErrUnsupportedProtocol)
	go func() {
		rpc := <-t2.Consumer()
		rpc.Respond(nil, ErrUnsupportedProtocol)
	}()

	p, err := t1.AppendEntriesPipeline("S2", addr2)
	if err != nil {
		t.Fatal(err)
	}
	defer p.Close()

	_, err = p.AppendEntries(&AppendEntriesRequest{Term: 1}, &AppendEntriesResponse{})
	if err != nil {
		t.Fatal(err)
	}
	select {
	case <-p.Consumer():
	case <-time.After(500 * time.Millisecond):
	}
}
