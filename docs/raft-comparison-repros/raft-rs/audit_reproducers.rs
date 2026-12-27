use std::collections::HashMap;
use std::panic::{catch_unwind, AssertUnwindSafe};

use raft::eraftpb::{
    ConfChangeSingle, ConfChangeTransition, ConfChangeType, ConfChangeV2, ConfState, Entry,
    EntryType, HardState, Message, MessageType,
};
use raft::storage::MemStorage;
use raft::{Config, Error, RawNode, ReadOnlyOption, StateRole, Storage, StorageError, NO_LIMIT};
use raft_proto::protocompat::PbMessage;

fn logger() -> slog::Logger {
    slog::Logger::root(slog::Discard, slog::o!())
}

fn cc_single(id: u64, ty: ConfChangeType) -> ConfChangeSingle {
    let mut c = ConfChangeSingle::default();
    c.node_id = id;
    c.set_change_type(ty);
    c
}

fn cc_v2(changes: Vec<ConfChangeSingle>, transition: ConfChangeTransition) -> ConfChangeV2 {
    let mut cc = ConfChangeV2::default();
    cc.changes = changes.into();
    cc.set_transition(transition);
    cc
}

fn new_node(cfg: &Config, cs: ConfState) -> RawNode<MemStorage> {
    let store = MemStorage::new_with_conf_state(cs);
    RawNode::new(cfg, store, &logger()).unwrap()
}

fn drain_node(node: &mut RawNode<MemStorage>, apply_cc: bool) -> (Vec<Message>, Vec<Entry>) {
    let mut msgs = Vec::new();
    let mut applied = Vec::new();
    while node.has_ready() {
        let mut rd = node.ready();
        if !rd.entries().is_empty() {
            node.mut_store().wl().append(rd.entries()).unwrap();
        }
        if let Some(hs) = rd.hs() {
            node.mut_store().wl().set_hardstate(hs.clone());
        }
        msgs.extend(rd.take_messages());
        msgs.extend(rd.take_persisted_messages());
        for e in rd.take_committed_entries() {
            if apply_cc && e.get_entry_type() == EntryType::EntryConfChangeV2 {
                let mut cc = ConfChangeV2::default();
                cc.merge_from_bytes(e.get_data()).unwrap();
                node.apply_conf_change(&cc).unwrap_or_else(|err| {
                    panic!(
                        "node {} idx {} apply_cc {:?} failed: {:?}",
                        node.raft.id, e.index, cc, err
                    )
                });
            }
            applied.push(e);
        }
        let mut light = node.advance(rd);
        msgs.extend(light.take_messages());
        for e in light.take_committed_entries() {
            if apply_cc && e.get_entry_type() == EntryType::EntryConfChangeV2 {
                let mut cc = ConfChangeV2::default();
                cc.merge_from_bytes(e.get_data()).unwrap();
                node.apply_conf_change(&cc).unwrap_or_else(|err| {
                    panic!(
                        "node {} idx {} apply_cc {:?} failed: {:?}",
                        node.raft.id, e.index, cc, err
                    )
                });
            }
            applied.push(e);
        }
        node.advance_apply();
    }
    (msgs, applied)
}

fn settle(nodes: &mut HashMap<u64, RawNode<MemStorage>>, ids: &[u64]) {
    loop {
        let mut pending = Vec::new();
        for &id in ids {
            let (m, _) = drain_node(nodes.get_mut(&id).unwrap(), true);
            pending.extend(m);
        }
        if pending.is_empty() {
            return;
        }
        for m in pending {
            if ids.contains(&m.to) {
                if let Some(target) = nodes.get_mut(&m.to) {
                    let _ = target.step(m);
                }
            }
        }
    }
}

// =============================================================================
// BUG 1: ReadOnlyOption::Safe linearizability violation via is_singleton()
// when leader is removed OR demoted to learner leaving 1 other voter.
// =============================================================================
#[test]
fn repro_bug1a_removed_leader_stale_safe_read_via_is_singleton() {
    let cs = ConfState {
        voters: vec![1, 2],
        ..Default::default()
    };
    let mut nodes = HashMap::new();
    for id in [1, 2] {
        let mut cfg = Config::new(id);
        cfg.read_only_option = ReadOnlyOption::Safe;
        nodes.insert(id, new_node(&cfg, cs.clone()));
    }

    // Node 1 becomes leader in term 1.
    nodes.get_mut(&1).unwrap().campaign().unwrap();
    settle(&mut nodes, &[1, 2]);
    assert_eq!(nodes[&1].raft.state, StateRole::Leader);
    let term1 = nodes[&1].raft.term;

    // Node 1 removes itself: voters become {2}. Both apply the removal.
    let remove_1 = cc_v2(
        vec![cc_single(1, ConfChangeType::RemoveNode)],
        ConfChangeTransition::Auto,
    );
    nodes
        .get_mut(&1)
        .unwrap()
        .propose_conf_change(vec![], remove_1)
        .unwrap();
    settle(&mut nodes, &[1, 2]);

    // Node 1 stays Leader (post_conf_change returns early), voters = {2}.
    assert_eq!(nodes[&1].raft.state, StateRole::Leader);
    assert!(nodes[&1].raft.prs().is_singleton()); // BUG: true even though 1 is NOT that voter!
    let stale_commit = nodes[&1].raft.raft_log.committed;

    // Network partition: Node 2 (now the sole voter) elects itself leader in term 2 and commits write "y".
    nodes.get_mut(&2).unwrap().campaign().unwrap();
    settle(&mut nodes, &[2]);
    assert_eq!(nodes[&2].raft.state, StateRole::Leader);
    assert!(nodes[&2].raft.term > term1);
    nodes.get_mut(&2).unwrap().propose(vec![], b"y".to_vec()).unwrap();
    settle(&mut nodes, &[2]);
    let new_commit = nodes[&2].raft.raft_log.committed;
    assert!(new_commit > stale_commit);

    // Partitioned Node 1 receives ReadOnlyOption::Safe read_index("r1").
    // BUG: is_singleton() short-circuits without sending ANY heartbeat to Node 2,
    // immediately answering with stale_commit (< new_commit)!
    nodes.get_mut(&1).unwrap().read_index(b"r1".to_vec());
    let mut rd = nodes.get_mut(&1).unwrap().ready();
    assert!(rd.messages().is_empty(), "sent zero heartbeats!");
    let rs = rd.take_read_states();
    assert_eq!(rs.len(), 1);
    assert_eq!(rs[0].request_ctx, b"r1");
    assert_eq!(rs[0].index, stale_commit);
    assert!(
        rs[0].index < new_commit,
        "CONFIRMED BUG 1a: stale Safe read returned {} < committed {}",
        rs[0].index,
        new_commit
    );
}

#[test]
fn repro_bug1b_demoted_learner_leader_stale_safe_read_via_is_singleton() {
    let cs = ConfState {
        voters: vec![1, 2],
        ..Default::default()
    };
    let mut nodes = HashMap::new();
    for id in [1, 2] {
        let mut cfg = Config::new(id);
        cfg.read_only_option = ReadOnlyOption::Safe;
        nodes.insert(id, new_node(&cfg, cs.clone()));
    }

    nodes.get_mut(&1).unwrap().campaign().unwrap();
    settle(&mut nodes, &[1, 2]);
    assert_eq!(nodes[&1].raft.state, StateRole::Leader);

    // Node 1 demotes itself to learner: voters = {2}, learners = {1}.
    // Note: Even under #611's proposed fix (stepping down only when progress is gone),
    // a demoted leader stays in office!
    let demote_1 = cc_v2(
        vec![cc_single(1, ConfChangeType::AddLearnerNode)],
        ConfChangeTransition::Auto,
    );
    nodes
        .get_mut(&1)
        .unwrap()
        .propose_conf_change(vec![], demote_1)
        .unwrap();
    settle(&mut nodes, &[1, 2]);

    assert_eq!(nodes[&1].raft.state, StateRole::Leader);
    assert!(nodes[&1].raft.prs().conf().learners().contains(&1));
    assert!(nodes[&1].raft.prs().is_singleton());
    let stale_commit = nodes[&1].raft.raft_log.committed;

    // Partitioned Node 2 becomes leader and commits "y".
    nodes.get_mut(&2).unwrap().campaign().unwrap();
    settle(&mut nodes, &[2]);
    nodes.get_mut(&2).unwrap().propose(vec![], b"y".to_vec()).unwrap();
    settle(&mut nodes, &[2]);
    let new_commit = nodes[&2].raft.raft_log.committed;
    assert!(new_commit > stale_commit);

    // Partitioned demoted-learner Leader 1 answers ReadOnlyOption::Safe immediately with stale_commit!
    nodes.get_mut(&1).unwrap().read_index(b"r2".to_vec());
    let mut rd = nodes.get_mut(&1).unwrap().ready();
    assert!(rd.messages().is_empty());
    let rs = rd.take_read_states();
    assert_eq!(rs.len(), 1);
    assert_eq!(rs[0].index, stale_commit);
    assert!(rs[0].index < new_commit);
}

// =============================================================================
// BUG 2: Joint consensus follower crash between persisting entries and
// HardState.commit causes split-brain / State-Machine Safety violation
// (etcd-io/raft#558, unfiled on tikv/raft-rs).
// =============================================================================
#[test]
fn repro_bug2_joint_consensus_crash_split_brain() {
    let cs_old = ConfState {
        voters: vec![1, 2, 3],
        ..Default::default()
    };
    let mut nodes: HashMap<u64, RawNode<MemStorage>> = HashMap::new();
    for id in [1, 2, 3, 4, 5] {
        let mut cfg = Config::new(id);
        cfg.max_size_per_msg = NO_LIMIT;
        nodes.insert(id, new_node(&cfg, cs_old.clone()));
    }

    // 1. Node 1 wins election in term 1 under C_old = {1, 2, 3}.
    nodes.get_mut(&1).unwrap().campaign().unwrap();
    settle(&mut nodes, &[1, 2, 3]);
    assert_eq!(nodes[&1].raft.state, StateRole::Leader);
    let initial_commit = nodes[&1].raft.raft_log.committed; // index 1 (noop)

    // 2. Leader 1 proposes joint ConfChangeV2: C_old={1,2,3} -> C_new={1,4,5} with auto_leave (Auto).
    let enter_joint = cc_v2(
        vec![
            cc_single(2, ConfChangeType::RemoveNode),
            cc_single(3, ConfChangeType::RemoveNode),
            cc_single(4, ConfChangeType::AddNode),
            cc_single(5, ConfChangeType::AddNode),
        ],
        ConfChangeTransition::Auto,
    );
    nodes
        .get_mut(&1)
        .unwrap()
        .propose_conf_change(vec![], enter_joint)
        .unwrap();

    // Deliver enter_joint ONLY to {1, 2} (quorum of C_old!) so Leader 1 commits & applies enter_joint,
    // which auto-appends leave_joint at index 3, WITHOUT delivering commit=2 to Node 2 yet!
    let (m1, _) = drain_node(nodes.get_mut(&1).unwrap(), true);
    let mut msg_to_2_enter = None;
    for m in m1 {
        if m.to == 2 {
            msg_to_2_enter = Some(m);
        }
    }
    // Node 2 appends enter_joint (index 2, commit=1), persists it, replies MsgAppendResp(index=2).
    nodes.get_mut(&2).unwrap().step(msg_to_2_enter.unwrap()).unwrap();
    let (m2, _) = drain_node(nodes.get_mut(&2).unwrap(), true);
    assert_eq!(nodes[&2].raft.raft_log.committed, initial_commit);

    // Leader 1 gets Node 2's ack -> commits index 2 (enter_joint), applies enter_joint (now joint {1,4,5}&&{1,2,3}),
    // and commit_apply_internal auto-appends leave_joint at index 3!
    for m in m2 {
        nodes.get_mut(&1).unwrap().step(m).unwrap();
    }
    let (m1_after_enter, _) = drain_node(nodes.get_mut(&1).unwrap(), true);
    // Note: drain_node applied enter_joint and auto-appended leave_joint (index 3) in advance_apply!
    // Leader 1 proposes a normal entry (index 4) which triggers bcast_append() via pure RawNode API,
    // sending [entry 3 (leave_joint), entry 4 ("FROM_C_NEW")] with commit=2 to Node 2!
    nodes
        .get_mut(&1)
        .unwrap()
        .propose(vec![], b"FROM_C_NEW".to_vec())
        .unwrap();
    let (m1_leave, _) = drain_node(nodes.get_mut(&1).unwrap(), true);
    let all_from_1: Vec<Message> = m1_after_enter.into_iter().chain(m1_leave).collect();

    // Find the MsgAppend carrying entry 3 (leave_joint) to Node 2.
    let msg_leave_to_2 = all_from_1
        .iter()
        .find(|m| {
            m.to == 2
                && m.get_msg_type() == MessageType::MsgAppend
                && m.entries.iter().any(|e| e.index == 3)
        })
        .expect("leader should send leave_joint to node 2")
        .clone();
    assert_eq!(msg_leave_to_2.commit, 2);

    // 3. Node 2 receives MsgAppend with [3(leave_joint), 4("FROM_C_NEW")] and commit=2.
    // Following lib.rs step 4 (persist entries) BEFORE step 5 (persist HardState):
    // Node 2 persists entries to storage, then CRASHES before persisting HardState.commit=2!
    nodes.get_mut(&2).unwrap().step(msg_leave_to_2).unwrap();
    {
        let n2 = nodes.get_mut(&2).unwrap();
        let rd = n2.ready();
        assert!(!rd.entries().is_empty());
        n2.mut_store().wl().append(rd.entries()).unwrap();
        // CRASH HERE before set_hardstate(rd.hs())!
    }
    let crashed_store_2 = nodes[&2].store().clone();
    assert_eq!(crashed_store_2.rl().hard_state().commit, 1);
    assert!(crashed_store_2.last_index().unwrap() >= 3);

    // 4. Node 2 restarts from crashed_store_2:
    // Its log has [1(noop), 2(enter_joint), 3(leave_joint), 4(...)], committed=1, conf = C_old = {1,2,3}!
    let restarted_2 = RawNode::new(&Config::new(2), crashed_store_2, &logger()).unwrap();
    nodes.insert(2, restarted_2);

    // 5a. Meanwhile, Leader 1 finishes transitioning to C_new = {1, 4, 5} and commits entry 4 ("FROM_C_NEW")
    // and entry 5 ("COMMITTED_IN_C_NEW")!
    for m in all_from_1 {
        if m.to == 3 || m.to == 4 || m.to == 5 {
            let _ = nodes.get_mut(&m.to).unwrap().step(m);
        }
    }
    // Settle {1, 3, 4, 5} so Leader 1 commits and applies leave_joint (index 3), leaving joint to C_new={1,4,5}.
    settle(&mut nodes, &[1, 3, 4, 5]);
    assert_eq!(nodes[&1].raft.state, StateRole::Leader);
    assert!(
        !nodes[&1].raft.prs().conf().voters().contains(2)
            && !nodes[&1].raft.prs().conf().voters().contains(3),
        "Leader 1 has finished transitioning to C_new = {{1, 4, 5}}"
    );

    // 5b. Leader 1 (using C_new = {1, 4, 5}) proposes and commits "COMMITTED_IN_C_NEW" at index 5!
    nodes
        .get_mut(&1)
        .unwrap()
        .propose(vec![], b"COMMITTED_IN_C_NEW".to_vec())
        .unwrap();
    settle(&mut nodes, &[1, 4, 5]);
    let entry_on_1 = nodes[&1]
        .raft
        .raft_log
        .entries(5, NO_LIMIT, raft::GetEntriesContext::empty(false))
        .unwrap();
    assert_eq!(nodes[&1].raft.raft_log.committed, 5);
    assert_eq!(entry_on_1[0].data.as_ref(), b"COMMITTED_IN_C_NEW");

    // 5c. Now partitioned {2, 3}: Restarted Node 2 has C_old={1,2,3}, committed=1, last_index=4 (with
    // BOTH enter_joint@2 and leave_joint@3 in its log!).
    // BUG: Node 2's hup() only scans [applied+1, committed+1) = [2, 2) -> finds NO unapplied conf changes!
    // Node 2 campaigns in term 2 using C_old={1,2,3}, gets Node 3's vote (Node 2's log (4,1) is up-to-date!),
    // becomes Leader in term 2, and commits a DIFFERENT entry (term 2 noop!) at index 5!
    nodes.get_mut(&2).unwrap().campaign().unwrap();
    settle(&mut nodes, &[2, 3]);
    assert_eq!(
        nodes[&2].raft.state,
        StateRole::Leader,
        "Restarted Node 2 illegally won election in C_old despite having enter_joint & leave_joint in log!"
    );
    assert!(nodes[&2].raft.raft_log.committed >= 5);
    let entry_on_2 = nodes[&2]
        .raft
        .raft_log
        .entries(5, NO_LIMIT, raft::GetEntriesContext::empty(false))
        .unwrap();

    // STATE MACHINE SAFETY VIOLATION: Two different entries committed at index 5!
    assert_ne!(
        (entry_on_1[0].term, entry_on_1[0].data.as_ref()),
        (entry_on_2[0].term, entry_on_2[0].data.as_ref()),
        "CONFIRMED BUG 2: split-brain committed divergent entries at index 5!"
    );
}

// =============================================================================
// BUG 3: RaftLog::maybe_persist + advance_append_async advances `persisted`
// prematurely past unpersisted truncating rd2 & re-appended rd3!
// =============================================================================
#[test]
fn repro_bug3_async_ready_maybe_persist_premature_advance() {
    let cs = ConfState {
        voters: vec![1, 2, 3],
        ..Default::default()
    };
    let mut cfg = Config::new(2);
    cfg.max_apply_unpersisted_log_limit = 0; // MUST only apply persisted entries!
    let store = MemStorage::new_with_conf_state(cs);
    // Initial durable entry: index 1, term 1, committed = 1.
    let mut e1 = Entry::default();
    e1.index = 1;
    e1.term = 1;
    store.wl().append(&[e1]).unwrap();
    store.wl().set_hardstate(HardState {
        term: 1,
        vote: 1,
        commit: 1,
        ..Default::default()
    });
    let mut rn = RawNode::new(&cfg, store, &logger()).unwrap();
    assert_eq!(rn.raft.raft_log.persisted, 1);

    let mk_ent = |index, term, data: &[u8]| {
        let mut e = Entry::default();
        e.index = index;
        e.term = term;
        e.data = data.to_vec().into();
        e
    };
    let mk_append = |from, term, prev_idx, prev_term, commit, ents: Vec<Entry>| {
        let mut m = Message::default();
        m.set_msg_type(MessageType::MsgAppend);
        m.from = from;
        m.to = 2;
        m.term = term;
        m.index = prev_idx;
        m.log_term = prev_term;
        m.commit = commit;
        m.set_entries(ents.into());
        m
    };

    // Ready #1: Leader 1 (term 1) sends [2(t1), 3(t1)], commit=1.
    rn.step(mk_append(
        1,
        1,
        1,
        1,
        1,
        vec![mk_ent(2, 1, b"a"), mk_ent(3, 1, b"b")],
    ))
    .unwrap();
    let rd1 = rn.ready();
    let n1 = rd1.number();
    rn.mut_store().wl().append(rd1.entries()).unwrap();
    rn.advance_append_async(rd1); // Async disk write #1 queued (not fsynced yet).

    // Ready #2: Leader 3 (term 2) sends conflicting [2(t2)], truncating index 2..3!
    rn.step(mk_append(3, 2, 1, 1, 1, vec![mk_ent(2, 2, b"conflict")]))
        .unwrap();
    let rd2 = rn.ready();
    rn.mut_store().wl().append(rd2.entries()).unwrap();
    rn.advance_append_async(rd2); // Async disk write #2 queued (will overwrite [2(t1),3(t1)] on disk!).

    // Ready #3: Leader 1 (term 3) re-sends [2(t1), 3(t1), 4(t3)], commit=4!
    rn.step(mk_append(
        1,
        3,
        1,
        1,
        4,
        vec![
            mk_ent(2, 1, b"a"),
            mk_ent(3, 1, b"b"),
            mk_ent(4, 3, b"noop"),
        ],
    ))
    .unwrap();
    let rd3 = rn.ready();
    rn.mut_store().wl().append(rd3.entries()).unwrap();
    rn.advance_append_async(rd3); // Async disk write #3 queued (not fsynced yet!).
    assert_eq!(rn.raft.raft_log.persisted, 1);

    // Async disk write #1 completes (ONLY rd1 persisted; rd2 is NEXT in the disk queue
    // and will overwrite [2(t1), 3(t1)] with [2(t2)] before rd3 is persisted!).
    rn.on_persist_ready(n1);

    // BUG: maybe_persist(3, 1) checked unstable.offset (5) instead of unpersisted records,
    // saw store.term(3) == 1 (from rd3's in-memory cache!), and falsely advanced persisted to 3!
    assert_eq!(
        rn.raft.raft_log.persisted, 3,
        "CONFIRMED BUG 3: persisted falsely jumped to 3 while rd2/rd3 are still unpersisted!"
    );
    // And ready() now hands out [2(t1), 3(t1)] to be applied to the state machine!
    let rd4 = rn.ready();
    assert_eq!(
        rd4.committed_entries()
            .iter()
            .map(|e| (e.index, e.term))
            .collect::<Vec<_>>(),
        vec![(2, 1), (3, 1)]
    );
}

// =============================================================================
// BUG 4: handle_transfer_leader resets election_elapsed = 0, defeating
// check_quorum and allowing a partitioned leader to serve stale LeaseBased reads
// (even indefinitely via alternating transfer_leader calls!).
// =============================================================================
#[test]
fn repro_bug4_transfer_leader_resets_election_elapsed_breaks_lease_read() {
    let cs = ConfState {
        voters: vec![1, 2, 3],
        ..Default::default()
    };
    let mut nodes = HashMap::new();
    for id in [1, 2, 3] {
        let mut cfg = Config::new(id);
        cfg.election_tick = 10;
        cfg.heartbeat_tick = 2;
        cfg.check_quorum = true;
        cfg.read_only_option = ReadOnlyOption::LeaseBased;
        nodes.insert(id, new_node(&cfg, cs.clone()));
    }

    // Node 1 becomes leader in term 1.
    nodes.get_mut(&1).unwrap().campaign().unwrap();
    settle(&mut nodes, &[1, 2, 3]);
    assert_eq!(nodes[&1].raft.state, StateRole::Leader);
    let stale_commit = nodes[&1].raft.raft_log.committed;

    // Partition Node 1 away from {2, 3} at tick 0.
    // Force Node 2's randomized election timeout to the minimum valid value (10 ticks).
    nodes.get_mut(&2).unwrap().raft.set_randomized_election_timeout(10);

    // Advance 9 ticks while partitioned (1 tick before Node 1's MsgCheckQuorum would fire!).
    for _ in 0..9 {
        for id in [1, 2, 3] {
            nodes.get_mut(&id).unwrap().tick();
        }
        // Only deliver messages inside {2, 3}, dropping everything to/from 1.
        settle(&mut nodes, &[2, 3]);
        let _ = drain_node(nodes.get_mut(&1).unwrap(), true);
    }
    assert_eq!(nodes[&1].raft.election_elapsed, 9);

    // At tick 9, transfer_leader(2) is called on partitioned Leader 1 -> resets election_elapsed to 0!
    nodes.get_mut(&1).unwrap().transfer_leader(2);
    assert_eq!(nodes[&1].raft.election_elapsed, 0);

    // Advance 5 more ticks (now tick 14): {2, 3} elect Node 2 as Leader in term 2 and commit "new_val"!
    for _ in 0..5 {
        for id in [1, 2, 3] {
            nodes.get_mut(&id).unwrap().tick();
        }
        settle(&mut nodes, &[2, 3]);
        let _ = drain_node(nodes.get_mut(&1).unwrap(), true);
    }
    assert_eq!(nodes[&2].raft.state, StateRole::Leader);
    nodes
        .get_mut(&2)
        .unwrap()
        .propose(vec![], b"new_val".to_vec())
        .unwrap();
    settle(&mut nodes, &[2, 3]);
    let new_commit = nodes[&2].raft.raft_log.committed;
    assert!(new_commit > stale_commit);

    // BUG: At tick 14 (well past election_tick=10 with ZERO quorum contact!),
    // partitioned Node 1 is STILL Leader, STILL in_lease(), and answers LeaseBased read with stale_commit!
    assert_eq!(nodes[&1].raft.state, StateRole::Leader);
    assert!(nodes[&1].raft.in_lease());
    nodes.get_mut(&1).unwrap().read_index(b"lease_read".to_vec());
    let mut rd = nodes.get_mut(&1).unwrap().ready();
    let rs = rd.take_read_states();
    assert_eq!(rs.len(), 1);
    assert_eq!(rs[0].index, stale_commit);
    assert!(rs[0].index < new_commit);
    let _ = nodes.get_mut(&1).unwrap().advance(rd);

    // Even worse: alternating transfer_leader(3) / transfer_leader(2) every 9 ticks keeps
    // partitioned Leader 1 in_lease() INDEFINITELY (100+ ticks)!
    for round in 0..10 {
        let target = if round % 2 == 0 { 3 } else { 2 };
        nodes.get_mut(&1).unwrap().transfer_leader(target);
        for _ in 0..9 {
            nodes.get_mut(&1).unwrap().tick();
            let _ = drain_node(nodes.get_mut(&1).unwrap(), true);
        }
        assert_eq!(nodes[&1].raft.state, StateRole::Leader);
        assert!(nodes[&1].raft.in_lease());
    }
}

// =============================================================================
// BUG 5: PreCandidate accepts stale granted MsgRequestPreVoteResponse with
// m.term == self.term (from an earlier pre-election term), fraudulently winning
// PreVote, bumping term, and disrupting a healthy leader!
// =============================================================================
#[test]
fn repro_bug5_stale_prevote_response_disrupts_cluster() {
    let cs = ConfState {
        voters: vec![1, 2, 3],
        ..Default::default()
    };
    let mut nodes = HashMap::new();
    for id in [1, 2, 3] {
        let mut cfg = Config::new(id);
        cfg.pre_vote = true;
        nodes.insert(id, new_node(&cfg, cs.clone()));
    }

    // Establish term 1 with Node 1 as leader (so all nodes start at term 1, index 1).
    nodes.get_mut(&1).unwrap().campaign().unwrap();
    settle(&mut nodes, &[1, 2, 3]);
    assert_eq!(nodes[&1].raft.term, 1);

    // Node 1 was leader at term 1. Now Node 1 is temporarily partitioned; Node 2 and Node 3 time out
    // (via public tick()/campaign()). Node 2 starts PreVote for term 2; Node 3 grants it -> delay response!
    for _ in 0..30 {
        nodes.get_mut(&2).unwrap().tick();
        nodes.get_mut(&3).unwrap().tick();
        if nodes[&2].raft.state == StateRole::PreCandidate {
            break;
        }
    }
    if nodes[&2].raft.state != StateRole::PreCandidate {
        nodes.get_mut(&2).unwrap().campaign().unwrap();
    }
    let (m2, _) = drain_node(nodes.get_mut(&2).unwrap(), true);
    let pv_to_3 = m2
        .into_iter()
        .find(|m| m.to == 3 && m.get_msg_type() == MessageType::MsgRequestPreVote)
        .unwrap();
    assert_eq!(pv_to_3.term, 2);

    // Node 3 (also timed out or follower without leader) receives PreVote(term=2) -> grants it!
    // Wait: if Node 3 hasn't timed out yet, Node 3 still has leader_id=1 at term 1, but for PreVote
    // with m.term (2) > self.term (1) and check_quorum=false, can_vote is TRUE!
    nodes.get_mut(&3).unwrap().step(pv_to_3).unwrap();
    let (m3, _) = drain_node(nodes.get_mut(&3).unwrap(), true);
    let delayed_pv_resp = m3
        .into_iter()
        .find(|m| m.to == 2 && m.get_msg_type() == MessageType::MsgRequestPreVoteResponse)
        .unwrap();
    assert!(!delayed_pv_resp.reject);
    assert_eq!(delayed_pv_resp.term, 2);

    // Meanwhile, Node 3 campaigns and wins election in term 2 with Node 1 (partitioned from Node 2),
    // and commits a new entry at index 2 (term 2) on {1, 3}.
    nodes.get_mut(&3).unwrap().campaign().unwrap();
    settle(&mut nodes, &[1, 3]);
    assert_eq!(nodes[&3].raft.state, StateRole::Leader);
    assert_eq!(nodes[&3].raft.term, 2);
    nodes
        .get_mut(&3)
        .unwrap()
        .propose(vec![], b"term2_data".to_vec())
        .unwrap();
    settle(&mut nodes, &[1, 3]);

    // Leader 3 pings Node 2 -> delivers a real MsgHeartbeat(term=2) advancing Node 2 to term 2
    // while Node 2's log stays behind at (index=1, term=1)!
    nodes.get_mut(&3).unwrap().ping();
    let (m3_ping, _) = drain_node(nodes.get_mut(&3).unwrap(), true);
    let hb_to_2 = m3_ping
        .into_iter()
        .find(|m| m.to == 2 && m.get_msg_type() == MessageType::MsgHeartbeat)
        .unwrap();
    nodes.get_mut(&2).unwrap().step(hb_to_2).unwrap();
    let _ = drain_node(nodes.get_mut(&2).unwrap(), true);
    assert_eq!(nodes[&2].raft.term, 2);
    assert_eq!(nodes[&2].raft.raft_log.last_term(), 1);

    // Now Node 2 times out at term 2 and starts a NEW PreVote for term 3.
    // Neither Node 1 nor Node 3 would grant it (they have last_term=2 > 1).
    nodes.get_mut(&2).unwrap().campaign().unwrap();
    let _ = drain_node(nodes.get_mut(&2).unwrap(), true);
    assert_eq!(nodes[&2].raft.state, StateRole::PreCandidate);
    assert_eq!(nodes[&2].raft.term, 2);

    // Deliver the STALE delayed PreVoteResponse(term=2, reject=false) from the earlier term-1 pre-election!
    nodes.get_mut(&2).unwrap().step(delayed_pv_resp).unwrap();

    // BUG: Node 2 accepted the stale term-2 grant as a grant for term 3, transitioned to Candidate
    // at term 3, and broadcasts real MsgRequestVote(term=3) disrupting healthy Leader 3!
    assert_eq!(nodes[&2].raft.state, StateRole::Candidate);
    assert_eq!(nodes[&2].raft.term, 3);
    let (disruptive_msgs, _) = drain_node(nodes.get_mut(&2).unwrap(), true);
    let vote_to_3 = disruptive_msgs
        .into_iter()
        .find(|m| m.to == 3 && m.get_msg_type() == MessageType::MsgRequestVote)
        .expect("node 2 broadcasts real MsgRequestVote(term=3)!");
    assert_eq!(vote_to_3.term, 3);

    // Healthy Leader 3 (check_quorum=false, default) steps down upon receiving term-3 MsgRequestVote!
    nodes.get_mut(&3).unwrap().step(vote_to_3).unwrap();
    assert_eq!(nodes[&3].raft.state, StateRole::Follower);
    assert_eq!(nodes[&3].raft.term, 3);
}

// =============================================================================
// BUG 6a: step_leader leaks pending_conf_index when append_entry drops proposal
// due to max_uncommitted_size, causing subsequent valid retry to be silently
// turned into an empty EntryNormal while returning Ok(())!
// =============================================================================
#[test]
fn repro_bug6a_leaked_pending_conf_index_silently_drops_retried_conf_change() {
    let cs = ConfState {
        voters: vec![1, 2],
        ..Default::default()
    };
    let mut cfg1 = Config::new(1);
    cfg1.max_uncommitted_size = 100;
    cfg1.max_size_per_msg = 100;
    let mut nodes = HashMap::new();
    nodes.insert(1, new_node(&cfg1, cs.clone()));
    nodes.insert(2, new_node(&Config::new(2), cs));

    nodes.get_mut(&1).unwrap().campaign().unwrap();
    settle(&mut nodes, &[1, 2]);
    assert_eq!(nodes[&1].raft.state, StateRole::Leader);
    assert_eq!(nodes[&1].raft.raft_log.applied, 1);

    // Propose 99 bytes of uncommitted normal data at index 2 (not yet committed/replicated).
    nodes
        .get_mut(&1)
        .unwrap()
        .propose(vec![], vec![b'x'; 99])
        .unwrap();
    assert_eq!(nodes[&1].raft.raft_log.last_index(), 2);

    // Attempt to propose a ConfChange while uncommitted_size=95: dropped due to max_uncommitted_size!
    let add_3 = cc_v2(
        vec![cc_single(3, ConfChangeType::AddNode)],
        ConfChangeTransition::Auto,
    );
    let err = nodes
        .get_mut(&1)
        .unwrap()
        .propose_conf_change(vec![], add_3.clone());
    assert_eq!(err, Err(Error::ProposalDropped));
    assert_eq!(nodes[&1].raft.raft_log.last_index(), 2);
    // BUG: pending_conf_index was leaked to 3 even though entry 3 was NEVER appended!
    assert_eq!(nodes[&1].raft.pending_conf_index, 3);

    // Now replicate, commit, and apply index 2 so uncommitted_size drops back to 0!
    settle(&mut nodes, &[1, 2]);
    assert_eq!(nodes[&1].raft.raft_log.applied, 2);
    assert_eq!(nodes[&1].raft.uncommitted_size(), 0);

    // Retry the exact same ConfChange now that backpressure is completely clear:
    // propose_conf_change returns Ok(()), yet silently converts it into an empty EntryNormal!
    nodes
        .get_mut(&1)
        .unwrap()
        .propose_conf_change(vec![], add_3)
        .unwrap();
    let e3 = nodes[&1]
        .raft
        .raft_log
        .entries(3, NO_LIMIT, raft::GetEntriesContext::empty(false))
        .unwrap();
    assert_eq!(e3.len(), 1);
    assert_eq!(
        e3[0].get_entry_type(),
        EntryType::EntryNormal,
        "CONFIRMED BUG 6a: valid retried ConfChange was silently converted to empty EntryNormal!"
    );
    assert!(e3[0].data.is_empty());
}

// =============================================================================
// BUG 6b: step_leader uses `cc.changes.is_empty()` instead of `cc.leave_joint()`,
// accepting an empty Explicit ConfChangeV2 while already joint (causing
// apply_conf_change to fail with Err("config is already joint"))!
// =============================================================================
#[test]
fn repro_bug6b_want_leave_mismatch_accepts_invalid_empty_explicit_cc_in_joint() {
    let cs = ConfState {
        voters: vec![1, 2],
        ..Default::default()
    };
    let mut nodes = HashMap::new();
    for id in [1, 2] {
        nodes.insert(id, new_node(&Config::new(id), cs.clone()));
    }
    nodes.get_mut(&1).unwrap().campaign().unwrap();
    settle(&mut nodes, &[1, 2]);

    // Enter explicit joint config: {1, 2, 3} && {1, 2}.
    let enter_joint = cc_v2(
        vec![cc_single(3, ConfChangeType::AddNode)],
        ConfChangeTransition::Explicit,
    );
    nodes
        .get_mut(&1)
        .unwrap()
        .propose_conf_change(vec![], enter_joint)
        .unwrap();
    // Node 3 is added in incoming, so let's also add node 3 to cluster or keep voters {1,2}&&{1,2}.
    settle(&mut nodes, &[1, 2]);
    assert!(!nodes[&1].raft.prs().conf().voters().ids().is_empty());
    assert!(nodes[&1].raft.prs().conf().to_conf_state().voters_outgoing.len() == 2);

    // Propose an empty ConfChangeV2 with Transition::Explicit (NOT leave_joint()!).
    // BUG: step_leader sees cc.changes.is_empty() == true, so it ACCEPTS it into the log!
    let bad_leave = cc_v2(vec![], ConfChangeTransition::Explicit);
    assert!(!bad_leave.leave_joint());
    nodes
        .get_mut(&1)
        .unwrap()
        .propose_conf_change(vec![], bad_leave)
        .unwrap();

    let last = nodes[&1].raft.raft_log.last_index();
    let ents = nodes[&1]
        .raft
        .raft_log
        .entries(last, NO_LIMIT, raft::GetEntriesContext::empty(false))
        .unwrap();
    assert_eq!(ents[0].get_entry_type(), EntryType::EntryConfChangeV2);

    // When applied via apply_conf_change, it FAILS with ConfChangeError("config is already joint")!
    let mut decoded = ConfChangeV2::default();
    decoded.merge_from_bytes(ents[0].get_data()).unwrap();
    let apply_res = nodes.get_mut(&1).unwrap().apply_conf_change(&decoded);
    assert!(
        matches!(apply_res, Err(Error::ConfChangeError(ref s)) if s.contains("already joint")),
        "CONFIRMED BUG 6b: step_leader accepted empty Explicit ConfChangeV2 in joint state, then apply_conf_change failed: {:?}",
        apply_res
    );
}

// =============================================================================
// BUG 7: RawNode::advance() / advance_apply() PANICS on the very first Ready
// after restarting with config.applied > hard_state.commit!
// =============================================================================
#[test]
fn repro_bug7_restart_with_applied_gt_committed_panics_on_first_advance() {
    let cs = ConfState {
        voters: vec![1, 2, 3],
        ..Default::default()
    };
    let store = MemStorage::new_with_conf_state(cs);
    let ents: Vec<Entry> = (1..=5)
        .map(|i| {
            let mut e = Entry::default();
            e.index = i;
            e.term = 1;
            e
        })
        .collect();
    store.wl().append(&ents).unwrap();
    store.wl().set_hardstate(HardState {
        term: 1,
        vote: 1,
        commit: 3, // HardState.commit persisted at 3
        ..Default::default()
    });

    // Restart with config.applied = 5 (> committed = 3), explicitly supported by Raft::new!
    let mut cfg = Config::new(1);
    cfg.applied = 5;
    let mut rn = RawNode::new(&cfg, store, &logger()).unwrap();
    assert_eq!(rn.raft.raft_log.applied, 5);
    assert_eq!(rn.raft.raft_log.committed, 3);

    // Trigger ANY Ready (e.g., campaign() or receiving a heartbeat with commit=4) with NO new committed entries:
    let mut hb = Message::default();
    hb.set_msg_type(MessageType::MsgHeartbeat);
    hb.from = 2;
    hb.to = 1;
    hb.term = 1;
    hb.commit = 4;
    rn.step(hb).unwrap();
    assert!(rn.has_ready());
    let rd = rn.ready();
    assert!(rd.committed_entries().is_empty());

    // BUG: Calling standard RawNode::advance(rd) PANICS in RaftLog::applied_to(5)!
    let res = catch_unwind(AssertUnwindSafe(|| {
        let _ = rn.advance(rd);
    }));
    assert!(
        res.is_err(),
        "CONFIRMED BUG 7: RawNode::advance panicked on first Ready after restart with applied > committed"
    );
}

// =============================================================================
// BUG 8: become_leader() PANICS on assert_eq!(last_index, persisted) when a
// node dynamically becomes a singleton voter and campaigns with an unpersisted
// entry (e.g. via advance_append_async + election timeout, or MsgTimeoutNow).
// =============================================================================
#[test]
fn repro_bug8_become_leader_panics_on_singleton_with_unpersisted_entry() {
    let cs = ConfState {
        voters: vec![1, 2],
        ..Default::default()
    };
    let mut nodes = HashMap::new();
    for id in [1, 2] {
        let mut cfg = Config::new(id);
        cfg.election_tick = 10;
        cfg.heartbeat_tick = 2;
        nodes.insert(id, new_node(&cfg, cs.clone()));
    }

    // Node 2 becomes leader in term 1.
    nodes.get_mut(&2).unwrap().campaign().unwrap();
    settle(&mut nodes, &[1, 2]);
    assert_eq!(nodes[&2].raft.state, StateRole::Leader);

    // Node 2 proposes RemoveNode(2) at index 2, replicates it to Node 1 and commits it,
    // AND ALSO proposes a normal entry at index 3 BEFORE Node 2 applies RemoveNode(2)!
    let remove_2 = cc_v2(
        vec![cc_single(2, ConfChangeType::RemoveNode)],
        ConfChangeTransition::Auto,
    );
    nodes
        .get_mut(&2)
        .unwrap()
        .propose_conf_change(vec![], remove_2)
        .unwrap();
    // Send index 2 to Node 1, get ack back to Node 2, do NOT apply RemoveNode(2) on Node 2 yet:
    let (m2_a, _) = drain_node(nodes.get_mut(&2).unwrap(), false);
    for m in m2_a {
        if m.to == 1 {
            nodes.get_mut(&1).unwrap().step(m).unwrap();
        }
    }
    let (m1_a, _) = drain_node(nodes.get_mut(&1).unwrap(), true);
    for m in m1_a {
        if m.to == 2 {
            nodes.get_mut(&2).unwrap().step(m).unwrap();
        }
    }
    // Leader 2 has now committed index 2, hasn't applied it yet -> sends commit=2 to Node 1!
    let (m2_commit, _) = drain_node(nodes.get_mut(&2).unwrap(), false);
    // Leader 2 proposes entry 3 before applying RemoveNode(2), producing a real MsgAppend(index 3) to Node 1!
    nodes
        .get_mut(&2)
        .unwrap()
        .propose(vec![], b"in-flight".to_vec())
        .unwrap();
    let (m2_entry3, _) = drain_node(nodes.get_mut(&2).unwrap(), false);

    // Node 1 receives commit=2 and applies RemoveNode(2) -> Node 1 is now singleton {1}!
    for m in m2_commit {
        if m.to == 1 {
            nodes.get_mut(&1).unwrap().step(m).unwrap();
        }
    }
    let _ = drain_node(nodes.get_mut(&1).unwrap(), true);
    assert!(nodes[&1].raft.prs().is_singleton());
    assert!(nodes[&1].raft.prs().conf().voters().contains(1));

    // Now Node 1 receives the real in-flight MsgAppend(entry 3) from Leader 2!
    let app_entry3 = m2_entry3
        .into_iter()
        .find(|m| m.to == 1 && m.get_msg_type() == MessageType::MsgAppend && !m.entries.is_empty())
        .expect("leader 2 should send entry 3 to node 1");

    let n1 = nodes.get_mut(&1).unwrap();
    n1.step(app_entry3).unwrap();
    assert_eq!(n1.raft.raft_log.last_index(), 3);
    assert_eq!(n1.raft.raft_log.persisted, 2);

    // Node 1 uses async ready: writes to cache, calls advance_append_async (disk persist in flight!).
    let rd = n1.ready();
    n1.mut_store().wl().append(rd.entries()).unwrap();
    n1.advance_append_async(rd);
    assert_eq!(n1.raft.raft_log.persisted, 2);

    // Node 2 shuts down (it was removed). Election timeout expires on Node 1 before disk persist completes ->
    // tick() fires MsgHup -> campaign() -> poll(1) -> VoteResult::Won -> become_leader() -> PANIC!
    let res = catch_unwind(AssertUnwindSafe(|| {
        for _ in 0..30 {
            n1.tick();
        }
    }));
    assert!(
        res.is_err(),
        "CONFIRMED BUG 8: become_leader panicked on assert_eq!(last_index, persisted)"
    );
}

// =============================================================================
// BUG 9: RaftLog::applied_index_upper_bound() overflows when
// max_apply_unpersisted_log_limit = NO_LIMIT (panics in debug, wraps to
// persisted - 1 in release and permanently stalls applying the latest entry!).
// =============================================================================
#[test]
fn repro_bug9_max_apply_unpersisted_log_limit_no_limit_overflow() {
    let cs = ConfState {
        voters: vec![1],
        ..Default::default()
    };
    let mut cfg = Config::new(1);
    cfg.max_apply_unpersisted_log_limit = NO_LIMIT;
    let mut rn = new_node(&cfg, cs);
    rn.campaign().unwrap();
    // Note: Raft::new calls become_follower which resets max_apply_unpersisted_log_limit to 0,
    // so the leader enables it via set_max_apply_unpersisted_log_limit(NO_LIMIT).
    rn.raft.set_max_apply_unpersisted_log_limit(NO_LIMIT);
    // Become leader -> noop entry 1 appended; persist it via advance_append so persisted=1, committed=1.
    // Note: in debug mode, even the first ready() -> has_next_entries_since() when persisted=0 doesn't
    // overflow yet (0 + u64::MAX = u64::MAX), then once persisted=1, applied_index_upper_bound() computes
    // 1 + u64::MAX -> OVERFLOW!
    let res = catch_unwind(AssertUnwindSafe(|| {
        // First ready has entry 1 (persisted=0 -> 0 + u64::MAX ok), advance_append persists entry 1 (persisted=1),
        // then gen_light_ready() inside advance_append computes 1 + u64::MAX!
        let rd = rn.ready();
        rn.mut_store().wl().append(rd.entries()).unwrap();
        if let Some(hs) = rd.hs() {
            rn.mut_store().wl().set_hardstate(hs.clone());
        }
        let light = rn.advance_append(rd);
        light.committed_entries().len()
    }));
    if cfg!(debug_assertions) {
        assert!(
            res.is_err(),
            "CONFIRMED BUG 9 (debug): overflow panic in applied_index_upper_bound()"
        );
    } else {
        // In release mode, 1u64.wrapping_add(u64::MAX) == 0, so committed entry 1 is NEVER returned!
        assert_eq!(
            res.unwrap(),
            0,
            "CONFIRMED BUG 9 (release): wraparound stalled committed entry 1!"
        );
        assert!(!rn.raft.raft_log.has_next_entries());
    }
}

// =============================================================================
// BUG 10: MemStorageCore::compact() corrupts first_index/last_index on
// compact(last_index + 1) and violates Storage::term(first_index - 1) contract,
// crashing Raft::campaign() / commit_info() and MemStorage::snapshot()!
// =============================================================================
#[test]
fn repro_bug10a_memstorage_compact_all_rewinds_first_and_last_index() {
    let store = MemStorage::new_with_conf_state(ConfState {
        voters: vec![1],
        ..Default::default()
    });
    let ents: Vec<Entry> = (1..=3)
        .map(|i| {
            let mut e = Entry::default();
            e.index = i;
            e.term = 1;
            e
        })
        .collect();
    store.wl().append(&ents).unwrap();
    assert_eq!(store.first_index().unwrap(), 1);
    assert_eq!(store.last_index().unwrap(), 3);

    // compact(last_index + 1) = compact(4) is explicitly allowed by MemStorageCore::compact!
    store.wl().compact(4).unwrap();

    // BUG: entries is now empty while snapshot_metadata is still (0, 0),
    // so first_index rewinds from 4 to 1 and last_index rewinds from 3 to 0!
    assert_eq!(store.first_index().unwrap(), 1);
    assert_eq!(store.last_index().unwrap(), 0);
}

#[test]
fn repro_bug10b_memstorage_compact_breaks_term_first_minus_one_and_panics_raft() {
    let store = MemStorage::new_with_conf_state(ConfState {
        voters: vec![1, 2],
        ..Default::default()
    });
    let ents: Vec<Entry> = (1..=3)
        .map(|i| {
            let mut e = Entry::default();
            e.index = i;
            e.term = 1;
            e
        })
        .collect();
    store.wl().append(&ents).unwrap();
    store.wl().set_hardstate(HardState {
        term: 1,
        vote: 1,
        commit: 2,
        ..Default::default()
    });

    // Compact entries prior to 3 (i.e. entries 1..=2, both <= commit/applied = 2).
    store.wl().compact(3).unwrap();
    assert_eq!(store.first_index().unwrap(), 3);

    // BUG 1: Storage::term trait requires [first_index() - 1, last_index()] to succeed,
    // but store.term(2) returns Err(StorageError::Compacted)!
    assert_eq!(store.term(2), Err(Error::Store(StorageError::Compacted)));

    // BUG 2: Calling Storage::snapshot() while hard_state.commit == 2 panics with underflow!
    let store_for_snap = MemStorage::new_with_conf_state(ConfState {
        voters: vec![1, 2],
        ..Default::default()
    });
    store_for_snap.wl().append(&ents).unwrap();
    store_for_snap.wl().set_hardstate(HardState {
        term: 1,
        vote: 1,
        commit: 2,
        ..Default::default()
    });
    store_for_snap.wl().compact(3).unwrap();
    let snap_res = catch_unwind(AssertUnwindSafe(|| store_for_snap.snapshot(0, 0)));
    assert!(snap_res.is_err(), "MemStorage::snapshot panicked on underflow!");

    // BUG 3: Raft::campaign() -> commit_info() -> raft_log.term(2) panics fatally!
    let mut cfg = Config::new(1);
    cfg.applied = 2;
    let mut rn = RawNode::new(&cfg, store, &logger()).unwrap();
    let camp_res = catch_unwind(AssertUnwindSafe(|| {
        let _ = rn.campaign();
    }));
    assert!(
        camp_res.is_err(),
        "CONFIRMED BUG 10b: Raft::campaign panicked in commit_info() after MemStorage::compact!"
    );
}
