package raft

import (
	"testing"

	"github.com/stretchr/testify/require"

	pb "go.etcd.io/raft/v3/raftpb"
)

func TestAuditPendingConfIndexCorruptedOnDroppedProposal(t *testing.T) {
	// Single-node leader with small MaxUncommittedEntriesSize.
	c := newTestConfig(1, 10, 1, newTestMemoryStorage(withPeers(1)))
	c.MaxUncommittedEntriesSize = 64
	r := newRaft(c)
	r.becomeCandidate()
	r.becomeLeader()
	// Commit and apply the initial no-op entry (index 1).
	r.raftLog.commitTo(r.raftLog.lastIndex())
	r.appliedTo(r.raftLog.committed, 0)
	r.reduceUncommittedSize(r.uncommittedSize)

	// Append a normal entry of 40 bytes (uncommittedSize becomes 40).
	err := r.Step(&pb.Message{
		From:    new(uint64(1)),
		To:      new(uint64(1)),
		Type:    pb.MsgProp.Enum(),
		Entries: []*pb.Entry{{Data: make([]byte, 40)}},
	})
	require.NoError(t, err)
	lastIdxBeforeCC := r.raftLog.lastIndex()
	require.Equal(t, uint64(0), r.pendingConfIndex)

	// Propose a ConfChange whose payload exceeds remaining uncommitted quota (40 + >30 > 64).
	cc := &pb.ConfChange{Type: pb.ConfChangeAddNode.Enum(), NodeId: new(uint64(2)), Context: make([]byte, 40)}
	ccMsg, err := confChangeToMsg(cc)
	require.NoError(t, err)
	ccMsg.From = new(uint64(1))
	ccMsg.To = new(uint64(1))

	err = r.Step(ccMsg)
	require.ErrorIs(t, err, ErrProposalDropped)
	// BUG: pendingConfIndex was mutated to lastIdxBeforeCC+1 even though nothing was appended!
	t.Logf("After ErrProposalDropped: lastIndex=%d applied=%d pendingConfIndex=%d",
		r.raftLog.lastIndex(), r.raftLog.applied, r.pendingConfIndex)
	require.Equal(t, lastIdxBeforeCC, r.raftLog.lastIndex())
	require.Greater(t, r.pendingConfIndex, r.raftLog.lastIndex(), "bug reproduced: pendingConfIndex > lastIndex")

	// Now drain all uncommitted entries completely.
	r.raftLog.commitTo(r.raftLog.lastIndex())
	r.appliedTo(r.raftLog.committed, 0)
	r.reduceUncommittedSize(r.uncommittedSize)
	require.Equal(t, entryPayloadSize(0), r.uncommittedSize)
	require.Equal(t, r.raftLog.lastIndex(), r.raftLog.applied)

	// Retry the exact same ConfChange now that uncommittedSize == 0 and no conf change is pending.
	ccMsg2, err := confChangeToMsg(cc)
	require.NoError(t, err)
	ccMsg2.From = new(uint64(1))
	ccMsg2.To = new(uint64(1))
	err = r.Step(ccMsg2)
	require.NoError(t, err)

	// Check what was actually appended!
	appended, err := r.raftLog.entries(lastIdxBeforeCC+1, noLimit)
	require.NoError(t, err)
	require.Len(t, appended, 1)
	t.Logf("Retried ConfChange appended entry type=%s dataLen=%d (expected EntryConfChange, got silently converted to EntryNormal!)",
		appended[0].GetType(), len(appended[0].GetData()))
	require.Equal(t, pb.EntryNormal, appended[0].GetType(), "bug reproduced: valid retry silently converted to EntryNormal no-op")
	require.Empty(t, appended[0].GetData())
}

func TestAuditPendingReadIndexMessagesNotClearedOnReset(t *testing.T) {
	c := newTestConfig(1, 10, 1, newTestMemoryStorage(withPeers(1, 2, 3)))
	r := newRaft(c)
	r.becomeCandidate()
	r.becomeLeader()
	// Leader in Term 1 has NOT committed its Term 1 no-op entry yet.
	require.False(t, r.committedEntryInCurrentTerm())

	// Receive MsgReadIndex from peer 2 -> queued in pendingReadIndexMessages.
	err := r.Step(&pb.Message{
		From:    new(uint64(2)),
		To:      new(uint64(1)),
		Type:    pb.MsgReadIndex.Enum(),
		Entries: []*pb.Entry{{Data: []byte("stale-term1-read")}},
	})
	require.NoError(t, err)
	require.Len(t, r.pendingReadIndexMessages, 1)

	// Leader steps down to Term 2 follower -> reset(2) runs.
	r.becomeFollower(2, 3)
	t.Logf("After stepping down to follower in Term 2: len(pendingReadIndexMessages)=%d", len(r.pendingReadIndexMessages))
	require.Len(t, r.pendingReadIndexMessages, 1, "bug reproduced: pendingReadIndexMessages not cleared on reset")

	// Later, node 1 becomes leader in Term 3 (single-voter or quorum) and commits an entry in Term 3.
	r.becomeCandidate()
	r.becomeLeader()
	// Remove peer 2 from config before committing (or just commit with peer 3).
	r.applyConfChange((&pb.ConfChange{Type: pb.ConfChangeRemoveNode.Enum(), NodeId: new(uint64(2))}).AsV2())
	r.applyConfChange((&pb.ConfChange{Type: pb.ConfChangeRemoveNode.Enum(), NodeId: new(uint64(3))}).AsV2())
	r.msgs = nil
	r.msgsAfterAppend = nil

	// Self-ack Term 3 no-op -> commits in Term 3 -> triggers releasePendingReadIndexMessages!
	err = r.Step(&pb.Message{
		From:  new(uint64(1)),
		To:    new(uint64(1)),
		Term:  new(r.Term),
		Type:  pb.MsgAppResp.Enum(),
		Index: new(r.raftLog.lastIndex()),
	})
	require.NoError(t, err)
	// Node 1 sends MsgReadIndexResp to REMOVED peer 2 for the stale Term 1 request!
	var foundStaleResp bool
	for _, m := range r.msgs {
		if m.GetType() == pb.MsgReadIndexResp && m.GetTo() == 2 {
			foundStaleResp = true
			t.Logf("Sent stale MsgReadIndexResp in Term %d to removed peer %d: ctx=%q index=%d",
				m.GetTerm(), m.GetTo(), string(m.GetEntries()[0].GetData()), m.GetIndex())
		}
	}
	require.True(t, foundStaleResp, "bug reproduced: stale Term 1 read answered in Term 3 to removed peer")
}

func TestAuditMsgTransferLeaderStarvesCheckQuorum(t *testing.T) {
	c := newTestConfig(1, 10, 1, newTestMemoryStorage(withPeers(1, 2, 3)))
	c.CheckQuorum = true
	c.ReadOnlyOption = ReadOnlyLeaseBased
	r := newRaft(c)
	r.becomeCandidate()
	r.becomeLeader()
	// Commit initial no-op (simulate quorum ack once).
	for _, peer := range []uint64{1, 2, 3} {
		require.NoError(t, r.Step(&pb.Message{
			From:  new(peer),
			To:    new(uint64(1)),
			Term:  new(r.Term),
			Type:  pb.MsgAppResp.Enum(),
			Index: new(r.raftLog.lastIndex()),
		}))
	}
	require.True(t, r.committedEntryInCurrentTerm())

	// Now node 1 is COMPLETELY PARTITIONED from peers 2 and 3 (zero incoming messages from 2 or 3).
	// Alternating MsgTransferLeader every 9 ticks (< ElectionTick=10) resets electionElapsed=0 forever!
	for round := 0; round < 10; round++ {
		for tick := 0; tick < 9; tick++ {
			r.tick()
		}
		target := uint64(2)
		if round%2 == 1 {
			target = 3
		}
		require.NoError(t, r.Step(&pb.Message{
			From: new(target),
			To:   new(uint64(1)),
			Type: pb.MsgTransferLeader.Enum(),
		}))
	}

	// After 90 ticks (9 * ElectionTick) with ZERO contact from quorum, node 1 is STILL StateLeader!
	t.Logf("After 90 ticks isolated: state=%v electionElapsed=%d", r.state, r.electionElapsed)
	require.Equal(t, StateLeader, r.state, "bug reproduced: isolated leader never stepped down under CheckQuorum")

	// And it STILL immediately serves ReadOnlyLeaseBased reads!
	r.readStates = nil
	require.NoError(t, r.Step(&pb.Message{
		From:    new(uint64(1)),
		To:      new(uint64(1)),
		Type:    pb.MsgReadIndex.Enum(),
		Entries: []*pb.Entry{{Data: []byte("stale-lease-read")}},
	}))
	require.Len(t, r.readStates, 1, "bug reproduced: isolated leader still answered ReadOnlyLeaseBased immediately")
	t.Logf("Isolated leader answered ReadOnlyLeaseBased with ReadState=%+v", r.readStates[0])
}

func TestAuditReadOnlyLeaseBasedForRemovedLeader(t *testing.T) {
	// Same scenario as #534, but with ReadOnlyLeaseBased (and CheckQuorum=true, StepDownOnRemoval=false).
	newPeer := func(id uint64) *raft {
		c := newTestConfig(id, 10, 1, newTestMemoryStorage(withPeers(1, 2)))
		c.CheckQuorum = true
		c.ReadOnlyOption = ReadOnlyLeaseBased
		c.StepDownOnRemoval = false
		return newRaft(c)
	}
	r1, r2 := newPeer(1), newPeer(2)
	nt := newNetwork(r1, r2)

	// Node 2 becomes leader in {1, 2}.
	nt.send(&pb.Message{From: new(uint64(2)), To: new(uint64(2)), Type: pb.MsgHup.Enum()})
	require.Equal(t, StateLeader, r2.state)

	// Node 2 removes itself; both apply the removal. Node 2 stays StateLeader because StepDownOnRemoval=false.
	cc := &pb.ConfChange{Type: pb.ConfChangeRemoveNode.Enum(), NodeId: new(uint64(2))}
	ccMsg, err := confChangeToMsg(cc)
	require.NoError(t, err)
	ccMsg.From = new(uint64(2))
	ccMsg.To = new(uint64(2))
	nt.send(ccMsg)

	r1.applyConfChange(cc.AsV2())
	r1.appliedTo(r1.raftLog.committed, 0)
	r2.applyConfChange(cc.AsV2())
	r2.appliedTo(r2.raftLog.committed, 0)
	require.Equal(t, StateLeader, r2.state)
	require.False(t, r2.trk.IsVoter(2))
	require.True(t, r1.trk.IsVoter(1) && r1.trk.IsSingleton())

	// Isolate node 2 so node 1's new term messages don't reach node 2.
	nt.isolate(2)

	// Node 1 (now the sole voter!) elects itself leader and commits entry "y" at index 4.
	nt.send(&pb.Message{From: new(uint64(1)), To: new(uint64(1)), Type: pb.MsgHup.Enum()})
	require.Equal(t, StateLeader, r1.state)
	nt.send(&pb.Message{
		From:    new(uint64(1)),
		To:      new(uint64(1)),
		Type:    pb.MsgProp.Enum(),
		Entries: []*pb.Entry{{Data: []byte("y")}},
	})
	require.Equal(t, uint64(4), r1.raftLog.committed)

	// Immediately (0 ticks elapsed!), send MsgReadIndex to removed leader r2.
	r2.readStates = nil
	require.NoError(t, r2.Step(&pb.Message{
		From:    new(uint64(2)),
		To:      new(uint64(2)),
		Type:    pb.MsgReadIndex.Enum(),
		Entries: []*pb.Entry{{Data: []byte("read-after-y")}},
	}))
	require.Len(t, r2.readStates, 1, "bug reproduced: removed leader answered ReadOnlyLeaseBased immediately")
	t.Logf("Removed leader r2 answered ReadOnlyLeaseBased with stale index=%d (committed on new leader r1=%d)",
		r2.readStates[0].Index, r1.raftLog.committed)
	require.Less(t, r2.readStates[0].Index, r1.raftLog.committed)
}

func TestAuditNegativeMessageTypePanics(t *testing.T) {
	rn, err := NewRawNode(newTestConfig(1, 10, 1, newTestMemoryStorage(withPeers(1))))
	require.NoError(t, err)

	negType := pb.MessageType(-1)
	defer func() {
		r := recover()
		require.NotNil(t, r, "expected panic from negative MessageType in isMsgInArray")
		t.Logf("CONFIRMED panic in RawNode.Step on negative MessageType: %v", r)
	}()
	_ = rn.Step(&pb.Message{Type: &negType})
}

func TestAuditStalePreVoteRespDisruptsLeader(t *testing.T) {
	// Node 2 starts PreVote at Term 1 (sends MsgPreVote with Term=2).
	// Peer 3 grants it (MsgPreVoteResp{From:3, Term:2, Reject:false}), delayed in network.
	// Meanwhile, Node 3 becomes leader in Term 2, commits (2,2), and its heartbeat advances Node 2 to Term 2
	// (while Node 2's log stays at Term 1).
	// Node 2 times out at Term 2 and starts PreVote for Term 3.
	// Delayed MsgPreVoteResp{From:3, Term:2, Reject:false} arrives at Node 2 (m.Term == r.Term == 2!).
	r2 := newTestRaft(2, 10, 1, newTestMemoryStorage(withPeers(1, 2, 3)))
	r2.preVote = true
	r2.becomeFollower(1, None)

	// Node 2 campaigns PreVote at Term 1 -> sends MsgPreVote(Term=2)
	if err := r2.Step(&pb.Message{From: new(uint64(2)), To: new(uint64(2)), Type: pb.MsgHup.Enum()}); err != nil {
		t.Fatal(err)
	}
	if r2.state != StatePreCandidate || r2.Term != 1 {
		t.Fatalf("expected PreCandidate at Term 1, got %v term %d", r2.state, r2.Term)
	}
	r2.readMessages()

	// Node 2 hears from new Leader 3 at Term 2
	if err := r2.Step(&pb.Message{From: new(uint64(3)), To: new(uint64(2)), Term: new(uint64(2)), Type: pb.MsgHeartbeat.Enum()}); err != nil {
		t.Fatal(err)
	}
	if r2.state != StateFollower || r2.Term != 2 {
		t.Fatalf("expected Follower at Term 2, got %v term %d", r2.state, r2.Term)
	}
	r2.readMessages()

	// Node 2 times out at Term 2 -> starts PreVote for Term 3
	if err := r2.Step(&pb.Message{From: new(uint64(2)), To: new(uint64(2)), Type: pb.MsgHup.Enum()}); err != nil {
		t.Fatal(err)
	}
	if r2.state != StatePreCandidate || r2.Term != 2 {
		t.Fatalf("expected PreCandidate at Term 2, got %v term %d", r2.state, r2.Term)
	}
	r2.readMessages()

	// Delayed MsgPreVoteResp from Term 1's pre-election (Term=2, Reject=false) arrives!
	if err := r2.Step(&pb.Message{From: new(uint64(3)), To: new(uint64(2)), Term: new(uint64(2)), Type: pb.MsgPreVoteResp.Enum(), Reject: new(false)}); err != nil {
		t.Fatal(err)
	}
	if r2.state != StateCandidate || r2.Term != 3 {
		t.Fatalf("BUG NOT REPRODUCED: expected r2 to erroneously transition to Candidate at Term 3, got state=%v term=%d", r2.state, r2.Term)
	}
	msgs := r2.readMessages()
	t.Logf("CONFIRMED BUG: stale Term-2 MsgPreVoteResp caused Node 2 (at Term 2 PreCandidate) to win PreVote for Term 3! state=%v term=%d msgs=%d (first type=%v term=%d)",
		r2.state, r2.Term, len(msgs), msgs[0].GetType(), msgs[0].GetTerm())
}
