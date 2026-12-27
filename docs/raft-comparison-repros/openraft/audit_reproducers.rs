// Reproducer tests for databendlabs/openraft (audited commit d6fef4968a6a1be1109643f4c64d179659f3e149).
// Append each section below to the indicated file in the upstream openraft repository.

// ============================================================================
// 1. Target file: tests/tests/client_api/t11_client_reads.rs
//    Run: cargo test -p tests --test client_api repro_ -- --nocapture
//    (and with `--features rt-sim` for repro_lease_read_instant_underflow_crashes_raft_core)
// ============================================================================

#[tracing::instrument]
#[test_harness::test(harness = ut_harness)]
async fn repro_pending_reads_stranded_on_self_quorum_transition() -> Result<()> {
    let config = Config {
        election_timeout_min: 3000,
        election_timeout_max: 5000,
        heartbeat_interval: 1000,
        enable_heartbeat: false,
        enable_tick: false,
        enable_elect: false,
        ..Default::default()
    };

    let mut router = RaftRouter::new(config)?;
    router.new_cluster([0, 1], []).await?;

    let leader = router.get_raft_handle(&0)?;

    // Peer 1 becomes unreachable while node 0 still has a valid leader lease.
    router.set_network_error(1, true);

    // Enqueue two ReadIndex reads while cluster is {0, 1}:
    // one with a finite timeout (300ms) and one with Duration::MAX.
    let leader_finite = leader.clone();
    let read_finite = TypeConfig::spawn(async move {
        let opt = LinearizerOption::from(ReadPolicy::ReadIndex).with_wait_timeout(Duration::from_millis(300));
        leader_finite.get_read_linearizer(opt).await
    });

    let leader_infinite = leader.clone();
    let read_infinite = TypeConfig::spawn(async move {
        let opt = LinearizerOption::from(ReadPolicy::ReadIndex).with_wait_timeout(Duration::MAX);
        leader_infinite.get_read_linearizer(opt).await
    });

    // Give RaftCore time to enqueue both reads in `pending_reads`.
    TypeConfig::sleep(Duration::from_millis(50)).await;

    // Directly remove unreachable voter 1 ({0, 1} -> {0}, retain = false).
    // Node 0 immediately becomes a self-quorum and commits the membership change.
    leader.change_membership(openraft::ChangeMembers::RemoveVoters(btreeset! {1}), false).await?;

    // Confirm node 0 is a healthy single-node leader: both new writes and new reads succeed immediately.
    router.client_request(0, "after-shrink", 1).await?;
    let fresh_read = TypeConfig::timeout(Duration::from_millis(500), leader.get_read_linearizer(ReadPolicy::ReadIndex))
        .await
        .expect("new read after self-quorum transition succeeds immediately")?;
    assert_eq!(fresh_read.node_id(), &0);

    // BUG A: The finite-timeout read fails with self-contradictory QuorumNotEnough { cluster: "[{0}]", got: {0} }!
    let finite_res = TypeConfig::timeout(Duration::from_secs(2), read_finite)
        .await
        .expect("finite read should finish")?;
    let err = finite_res.unwrap_err();
    println!("BUG A finite_res err: {err:?}");
    let RaftError::APIError(LinearizableReadError::QuorumNotEnough(qne)) = err else {
        panic!("expected QuorumNotEnough, got {err:?}");
    };
    assert_eq!(qne.cluster, "[{0}]");
    assert_eq!(qne.got, btreeset! {0});

    // BUG B: The Duration::MAX read stays hung forever even though node 0 is self-quorum,
    // writes are committing, and new reads succeed immediately!
    let infinite_res = TypeConfig::timeout(Duration::from_millis(500), read_infinite).await;
    println!("BUG B infinite_res after 500ms: {:?}", infinite_res.is_err());
    assert!(
        infinite_res.is_err(),
        "BUG B confirmed: Duration::MAX pending read hangs indefinitely"
    );

    Ok(())
}

#[tracing::instrument]
#[test_harness::test(harness = ut_harness)]
async fn repro_lease_read_instant_underflow_crashes_raft_core() -> Result<()> {
    // Validated by Config::validate()! election_timeout_max = 86_400_001 ms (1 day + 1 ms),
    // which exceeds openraft-rt-sim's EPOCH_NANOS (86_400 s) and triggers Instant underflow
    // at openraft/src/core/raft_core.rs:541 (`now - max_quorum_ack_age`).
    let config = Config {
        election_timeout_min: 43_200_001,
        election_timeout_max: 86_400_001,
        heartbeat_interval: 1000,
        enable_heartbeat: false,
        enable_tick: false,
        enable_elect: false,
        ..Default::default()
    }
    .validate()?;

    let mut router = RaftRouter::new(config)?;
    router.new_raft_node(0).await?;
    router.new_raft_node(1).await?;

    // Block AppendEntries (Vote still succeeds), so the newly elected leader has last_quorum_acked_at == None.
    router
        .set_rpc_pre_hook(RpcKind::AppendEntries, |_call| async {
            Err(RPCError::Network(NetworkError::new(&std::io::Error::other("blocked"))))
        })
        .await;

    let n0 = router.get_raft_handle(&0)?;
    let n1 = router.get_raft_handle(&1)?;
    n0.initialize(btreeset! {0, 1}).await?;
    n1.initialize(btreeset! {0, 1}).await?;

    n0.trigger().elect(false).await?;
    router
        .wait_with_timeout(&0, Duration::from_secs(2))
        .state(ServerState::Leader, "node 0 elected leader")
        .await?;

    // Node 0 is Leader in {0, 1} with last_quorum_acked_at == None.
    // LeaseRead hits `now - max_quorum_ack_age` at raft_core.rs:541 -> panics RaftCore!
    let res = n0.get_read_linearizer(ReadPolicy::LeaseRead).await;
    println!("BUG 2a LeaseRead underflow result: {res:?}");
    assert!(
        matches!(res, Err(RaftError::Fatal(openraft::errors::Fatal::Panicked))),
        "expected Fatal::Panicked from Instant underflow in RaftCore, got {res:?}"
    );

    Ok(())
}

#[test]
#[should_panic(expected = "overflow when adding duration to instant")]
fn repro_wait_metrics_duration_max_panics() {
    TypeConfig::run(async {
        let config = Config::default().validate().unwrap();
        let mut router = RaftRouter::new(config).unwrap();
        router.new_cluster([0], []).await.unwrap();
        let n0 = router.get_raft_handle(&0).unwrap();

        let _ = n0.wait(Some(Duration::MAX)).applied_index(Some(999), "wait forever").await;
    });
}

// ============================================================================
// 2. Target file: openraft/src/core/raft_core/command_test.rs
//    Run: cargo test -p openraft --lib repro_
// ============================================================================

#[test]
#[should_panic(expected = "overflow when adding duration to instant")]
fn repro_lease_read_state_instant_overflow_panics() {
    use crate::raft::linearizable_read::LinearizerOption;
    use crate::raft::linearizable_read::lease_read_state::LeaseReadState;
    use crate::vote::raft_vote::RaftVoteExt;

    let now = C::now();
    let cfg = Config {
        election_timeout_min: u64::MAX / 2,
        election_timeout_max: u64::MAX,
        ..Default::default()
    }
    .validate()
    .unwrap();
    let state = LeaseReadState::<C> {
        leader_vote: crate::Vote::new_committed(1, 0).to_committed().unwrap(),
        noop_log_id: log_id(1, 0, 1),
        committed: Some(log_id(1, 0, 1)),
        quorum_acked_at: Some(now),
        leader_lease: Duration::from_millis(cfg.election_timeout_max),
        self_quorum: false,
    };
    let _ = state.try_linearizer(0, &LinearizerOption::from(crate::ReadPolicy::LeaseRead), now);
}

#[test]
#[should_panic(expected = "overflow when adding duration to instant")]
fn repro_leader_is_lease_valid_instant_overflow_panics() {
    use std::collections::BTreeSet;
    use crate::Membership;
    use crate::base::shared_id_generator::SharedIdGenerator;
    use crate::proposer::Leader;
    use crate::proposer::SendStamp;
    use crate::vote::raft_vote::RaftVoteExt;

    let cfg = Config {
        election_timeout_min: u64::MAX / 2,
        election_timeout_max: u64::MAX,
        ..Default::default()
    }
    .validate()
    .unwrap();
    let m = Membership::<u64, ()>::new_with_defaults(vec![BTreeSet::from([0, 1])], []);
    let mut leader = Leader::<C, _>::new(
        crate::Vote::new_committed(1, 0).to_committed().unwrap(),
        m,
        None,
        SharedIdGenerator::new(),
    );
    leader.update_clock(&1, SendStamp::new(C::now(), 0));
    let _ = leader.is_lease_valid(Duration::from_millis(cfg.election_timeout_max));
}

// ============================================================================
// 3. Target file: examples/log-fjall/src/test.rs
//    Run: cargo test --manifest-path examples/log-fjall/Cargo.toml --release repro_
// ============================================================================

#[test]
fn repro_truncate_after_u64_max_overflow_or_wipes_log() {
    TypeConfig::run(async {
        let temp_dir = TempDir::new().unwrap();
        let mut store = FjallLogStore::<TypeConfig>::open(temp_dir.path()).unwrap();

        let (tx, rx) = TypeConfig::oneshot();
        let entries = (1..=3).map(|i| blank_ent::<TypeConfig>(1, 1, i));
        store.append(entries, IOFlushed::signal(tx)).await.unwrap();
        rx.await.unwrap().unwrap();

        // Calling truncate_after(Some(index = u64::MAX)) must be a no-op (no index follows u64::MAX).
        // In debug builds this panics on `u64::MAX + 1`; in release builds `start` wraps to 0 and
        // DELETES THE ENTIRE LOG!
        store.truncate_after(Some(log_id::<TypeConfig>(1, 1, u64::MAX))).await.unwrap();

        let remaining = store.try_get_log_entries(..).await.unwrap();
        println!(
            "REPRO remaining entries after truncate_after(u64::MAX): {:?}",
            remaining.iter().map(|e| e.index()).collect::<Vec<_>>()
        );
        assert_eq!(remaining.len(), 3, "BUG: release build wrapped u64::MAX + 1 to 0 and wiped the entire log!");
    });
}

#[test]
fn repro_purge_u64_max_and_backwards_overwrite() {
    TypeConfig::run(async {
        let temp_dir = TempDir::new().unwrap();
        let mut store = FjallLogStore::<TypeConfig>::open(temp_dir.path()).unwrap();

        store.purge(log_id::<TypeConfig>(1, 1, 5)).await.unwrap();
        assert_eq!(Some(log_id::<TypeConfig>(1, 1, 5)), store.get_log_state().await.unwrap().last_purged_log_id);

        // Overwriting LastPurged backwards:
        store.purge(log_id::<TypeConfig>(1, 1, 2)).await.unwrap();
        let state = store.get_log_state().await.unwrap();
        println!("REPRO last_purged after purge(2): {:?}", state.last_purged_log_id);
        assert_eq!(Some(log_id::<TypeConfig>(1, 1, 2)), state.last_purged_log_id);

        // Second purge after u64::MAX:
        store.purge(log_id::<TypeConfig>(1, 1, u64::MAX)).await.unwrap();
        store.purge(log_id::<TypeConfig>(1, 1, u64::MAX)).await.unwrap();
    });
}

// ============================================================================
// 4. Target file: legacy/src/network_v1/receiver/chunked_snapshot_receiver/file_receiver_test.rs
//    Run: cargo test -p openraft-legacy repro_stale_vote_offset_zero_destroys_active_snapshot_transfer
// ============================================================================

#[test]
fn repro_stale_vote_offset_zero_destroys_active_snapshot_transfer() {
    C::run(async {
        let test = async {
            let root = tempfile::tempdir().unwrap().keep();
            let config = Config {
                enable_tick: false,
                enable_heartbeat: false,
                enable_elect: false,
                ..Config::default()
            };
            let state_machine = FileStateMachine {
                receive_dir: root.join("receiving"),
                installed: None,
            };
            let raft = Raft::new(
                2,
                Arc::new(config),
                UnusedNetwork,
                log_mem::LogStore::default(),
                state_machine,
            )
            .await
            .unwrap();

            let old_vote = VoteOf::<C>::new_committed(1, 1);
            let new_vote = VoteOf::<C>::new_committed(2, 3);

            // Follower accepts term-2 leader's vote.
            raft.append_entries(AppendEntriesRequest {
                vote: new_vote,
                prev_log_id: None,
                entries: vec![],
                leader_commit: None,
            })
            .await
            .unwrap()
            .unwrap();

            let new_meta = SnapshotMeta::new(
                SnapshotMetaOf::<C> {
                    last_log_id: Some(openraft::testing::log_id::<C>(2, 3, 10)),
                    last_membership: StoredMembershipOf::<C>::default(),
                    last_timestamp: Default::default(),
                },
                "snap-new".to_string(),
            );
            let stale_meta = SnapshotMeta::new(
                SnapshotMetaOf::<C> {
                    last_log_id: Some(openraft::testing::log_id::<C>(1, 1, 5)),
                    last_membership: StoredMembershipOf::<C>::default(),
                    last_timestamp: Default::default(),
                },
                "snap-old".to_string(),
            );

            // Current term-2 leader sends chunk 0 of snap-new.
            let resp0 = raft
                .install_snapshot(InstallSnapshotRequest {
                    vote: new_vote,
                    meta: new_meta.clone(),
                    offset: 0,
                    data: b"first-".to_vec(),
                    done: false,
                })
                .await
                .unwrap();
            assert_eq!(resp0.vote, new_vote);

            // A delayed chunk at offset 0 from deposed term-1 leader arrives!
            // BUG: install_snapshot does not check req.vote before clobbering `state.streaming`.
            let stale_resp = raft
                .install_snapshot(InstallSnapshotRequest {
                    vote: old_vote,
                    meta: stale_meta,
                    offset: 0,
                    data: b"stale!".to_vec(),
                    done: false,
                })
                .await
                .unwrap();
            assert_eq!(stale_resp.vote, new_vote);

            // Now the current term-2 leader sends chunk 1 of snap-new -> FAILS with SnapshotMismatch!
            let res1 = raft
                .install_snapshot(InstallSnapshotRequest {
                    vote: new_vote,
                    meta: new_meta,
                    offset: 6,
                    data: b"second".to_vec(),
                    done: true,
                })
                .await;
            println!("BUG 4 term-2 leader chunk 1 result after stale term-1 offset-0 chunk: {res1:?}");
            assert_eq!(
                res1,
                Err(RaftError::APIError(InstallSnapshotError::SnapshotMismatch(SnapshotMismatch {
                    expect: ("snap-new", 0).into(),
                    got: ("snap-new", 6).into(),
                })))
            );

            raft.shutdown().await.unwrap();
            drop(raft);
            std::fs::remove_dir_all(root).unwrap();
        };
        tokio::time::timeout(Duration::from_secs(10), test).await.unwrap();
    });
}

// ============================================================================
// 5. Target file: membership/src/serde_prop_test.rs (add `ron = "0.8"` dev-dep)
//    Run: cargo test -p openraft-membership repro_threshold_membership_ron_struct_names_fails
// ============================================================================

#[test]
fn repro_threshold_membership_ron_struct_names_fails() {
    let voters = BTreeSet::from([1u64, 2, 3]);
    let tm = ThresholdMembership::<u64, ()>::new(voters.clone(), 2, voters).unwrap();
    let named = ron::ser::to_string_pretty(&tm, ron::ser::PrettyConfig::new().struct_names(true)).unwrap();
    println!("RON serialized ThresholdMembership:\n{named}");
    let decoded = ron::from_str::<ThresholdMembership<u64, ()>>(&named);
    println!("RON deserialize result: {decoded:?}");
    assert!(decoded.is_err(), "BUG 5: RON with struct_names(true) fails because ThresholdMembershipFields lacks rename = \"ThresholdMembership\"");
}
