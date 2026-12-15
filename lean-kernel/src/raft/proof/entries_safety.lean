/-
One entry per term and index for raft.server, over the translated code
(servers.jank): in a cluster of distinct, real ids, through any deliveries,
election timeouts, client commands and crashes after any prefix of a
handler's I/O, two entries with the same term and index, in any node's log
or any message, are the same entry. Runs are shorter than i32max actions,
since indices are :i32 and each action makes at most one entry. It builds on
crash_safety.lean and servers_safety.lean; jank2lean places all three after
the generated model, inside the check's namespace.

The argument:
- a real handler's log is the old one, the old one merged with the entries
  of the message it got, or, for a leader's client command, the old one and
  one fresh entry at the next index (act_log_shape); merging and appending
  keep indices increasing (act_sorted);
- a leader stays leader and keeps its log while its term stays, unless it
  gets a RequestVote from itself or an AppendEntries of its own term
  (act_leader_keeps); neither reaches it in the cluster, since nothing is
  sent to its own sender (NoSelf) and only the node elected in a term sends
  AppendEntries in it;
- two nodes elected in one term are one node (elected_unique): their
  majorities meet at a voter, and a candidate's own vote is on the network
  as the RequestVote a voter granted (GrantEv), or the cluster has one node;
- every entry anywhere has a maker (Made): the node elected in its term,
  whose disk, while in that term, leads and holds the entry. A fresh entry's
  term is its leader's, so an older entry of that term was made by the same
  leader and is on its log, below the fresh index (fresh_old_of). Copies only
  move entries around, so an entry is fixed by its term and index
  (map_step_entries, cluster_unique_entries).

Raft's Leader Append-Only follows from the leader lemma (leader_keeps_of):
a node that leads a term with log L is, at every later point, past that
term, or still leads it and holds every entry of L (KeepsFrom,
run_from_keeps, cluster_leader_append_only).
-/

/-! ## Unique entries: one entry per term and index -/

theorem succ_toInt {a : Int32} (h : a.toInt < 2147483647) : (a + 1).toInt = a.toInt + 1 := by
  have h3 := Int32.le_toInt a
  rw [Int32.toInt_add]
  have : (1 : Int32).toInt = 1 := by decide
  rw [this]
  apply Int.bmod_eq_of_le <;> simp at h3 ⊢ <;> omega

/-- Indices strictly increase along a log. -/
def Sorted (L : List Entry) : Prop := L.Pairwise (fun a b => a.index.toInt < b.index.toInt)

/-! ### Where a handler's log comes from -/

theorem start_election_log (st : RaftState) : (start_election st).log = st.log := by
  unfold start_election become_candidate
  dsimp only
  split <;> simp [become_leader]

theorem rv_log (st : RaftState) (msg : Message) :
    (handle_request_vote st msg).state.log = st.log := by
  unfold handle_request_vote request_vote_state vote_advance_state
  dsimp only
  split <;> simp

theorem vr_log (st : RaftState) (msg : Message) : (handle_vote_response st msg).log = st.log := by
  unfold handle_vote_response
  split
  · simp [step_down]
  · unfold vote_response_state
    split
    · dsimp only
      split <;> simp [become_leader]
    · rfl

theorem advance_commit_log (s : RaftState) : (advance_commit s).log = s.log := by
  unfold advance_commit advance_commit_to
  dsimp only
  split <;> simp [apply_committed_clients]

theorem ar_log (st : RaftState) (msg : Message) : (handle_append_response st msg).log = st.log := by
  unfold handle_append_response append_response_state
  dsimp only
  split <;> (try split) <;> (try split) <;> (try split) <;> simp [advance_commit_log]

theorem ae_log_cases (st : RaftState) (msg : Message) :
    (handle_append_entries st msg).state.log = st.log ∨
      (handle_append_entries st msg).state.log = merge_log st.log msg.entries := by
  unfold handle_append_entries commit_clients apply_committed_clients append_entries_state
  dsimp only
  split <;> (try split) <;> (try split) <;> simp

theorem merge_entry_cases (log : List Entry) (e : Entry) :
    merge_entry log e = log ∨
      merge_entry log e = log.filter (fun x => decide (x.index < e.index)) ++ [e] := by
  unfold merge_entry
  dsimp only
  split <;> (try split) <;> first | exact Or.inl rfl | exact Or.inr rfl

theorem merge_log_sub : ∀ (es log : List Entry), ∀ x ∈ merge_log log es, x ∈ log ∨ x ∈ es
  | [], log => fun x hx => Or.inl hx
  | e :: es, log => by
    intro x hx
    unfold merge_log at hx
    simp only [List.foldl] at hx
    rcases merge_log_sub es (merge_entry log e) x hx with h | h
    · rcases merge_entry_cases log e with h' | h' <;> rw [h'] at h
      · exact Or.inl h
      · simp at h
        rcases h with h | h
        · exact Or.inl h.1
        · exact Or.inr (by rw [h]; simp)
    · exact Or.inr (List.mem_cons_of_mem _ h)

theorem merge_entry_sorted (log : List Entry) (e : Entry) (h : Sorted log) :
    Sorted (merge_entry log e) := by
  rcases merge_entry_cases log e with h' | h' <;> rw [h']
  · exact h
  · unfold Sorted
    rw [List.pairwise_append]
    refine ⟨List.Pairwise.sublist List.filter_sublist h, by simp, ?_⟩
    intro a ha b hb
    simp at ha hb
    rw [hb]
    exact Int32.lt_iff_toInt_lt.mp ha.2

theorem merge_log_sorted : ∀ (es log : List Entry), Sorted log → Sorted (merge_log log es)
  | [], _, h => h
  | e :: es, log, h => by
    unfold merge_log
    simp only [List.foldl]
    exact merge_log_sorted es _ (merge_entry_sorted log e h)

/-- A log's last entry is the start value or one of its entries. -/
theorem last_mem : ∀ (L : List Entry) (a : Entry),
    List.foldl (fun (_ : Entry) (e : Entry) => e) a L = a ∨
      List.foldl (fun (_ : Entry) (e : Entry) => e) a L ∈ L
  | [], _ => Or.inl rfl
  | y :: ys, _ => by
    simp only [List.foldl]
    rcases last_mem ys y with h | h
    · rw [h]; exact Or.inr (by simp)
    · exact Or.inr (List.mem_cons_of_mem _ h)

theorem sorted_le_last : ∀ (L : List Entry) (a : Entry), Sorted L →
    ∀ x ∈ L, x.index.toInt ≤ (List.foldl (fun (_ : Entry) (e : Entry) => e) a L).index.toInt
  | [], _, _ => by simp
  | y :: ys, _, h => by
    intro x hx
    simp only [List.foldl]
    unfold Sorted at h
    rw [List.pairwise_cons] at h
    rcases List.mem_cons.mp hx with rfl | hx
    · rcases last_mem ys x with h1 | h1
      · rw [h1]; exact Int.le_refl _
      · exact Int.le_of_lt (h.1 _ h1)
    · exact sorted_le_last ys y h.2 x hx

/-- The log after a real handler: the old one, the old one merged with the
delivered message's entries, or, for a leader's client command, one entry
appended. -/
theorem act_log_shape (S : JankState) (st : RaftState) (step : Step) :
    (act__state S st step false).1.state.log = st.log ∨
    (Delivered step ∧
      (act__state S st step false).1.state.log = merge_log st.log step.msg.entries) ∨
    (step.kind = JankKw.mk "submit" ∧ st.role = JankKw.mk "leader" ∧
      (act__state S st step false).1.state = append_command st step.command) := by
  rw [act_state]
  by_cases hk : step.kind = JankKw.mk "elect"
  · rw [if_pos hk]; exact Or.inl (start_election_log st)
  rw [if_neg hk]
  by_cases hs : step.kind = JankKw.mk "submit"
  · rw [if_pos hs]
    by_cases hr : st.role = JankKw.mk "leader"
    · rw [if_pos hr]; exact Or.inr (Or.inr ⟨hs, hr, rfl⟩)
    · rw [if_neg hr]; exact Or.inl rfl
  rw [if_neg hs]
  by_cases h1 : step.msg.type = JankKw.mk "request-vote"
  · rw [if_pos h1]; exact Or.inl (rv_log st _)
  rw [if_neg h1]
  by_cases h2 : step.msg.type = JankKw.mk "request-vote-response"
  · rw [if_pos h2]; exact Or.inl (vr_log st _)
  rw [if_neg h2]
  by_cases h3 : step.msg.type = JankKw.mk "append-entries"
  · rw [if_pos h3]
    rcases ae_log_cases st step.msg with h | h
    · exact Or.inl h
    · exact Or.inr (Or.inl ⟨⟨hk, hs⟩, h⟩)
  rw [if_neg h3]
  by_cases h4 : step.msg.type = JankKw.mk "append-entries-response"
  · rw [if_pos h4]; exact Or.inl (ar_log st _)
  rw [if_neg h4]; exact Or.inl rfl

theorem append_command_log (st : RaftState) (c : Nat) :
    (append_command st c).log =
      st.log ++ [entry st.current_term (last_index st.log + 1) c] := by
  simp [append_command]

theorem append_sorted (L : List Entry) (h : Sorted L)
    (hb : (last_index L).toInt < 2147483647) (t : Nat) (c : Nat) :
    Sorted (L ++ [entry t (last_index L + 1) c]) := by
  unfold Sorted
  rw [List.pairwise_append]
  refine ⟨h, by simp, ?_⟩
  intro a ha b hb'
  simp at hb'
  rw [hb']
  simp only [entry]
  rw [succ_toInt hb]
  have := sorted_le_last L missing_entry h a ha
  unfold last_index last_entry at hb
  unfold last_index last_entry
  omega

theorem act_sorted (S : JankState) (st : RaftState) (step : Step) (h : Sorted st.log)
    (hb : (last_index st.log).toInt < 2147483647) :
    Sorted (act__state S st step false).1.state.log := by
  rcases act_log_shape S st step with h1 | ⟨_, h1⟩ | ⟨_, _, h1⟩
  · rw [h1]; exact h
  · rw [h1]; exact merge_log_sorted _ _ h
  · rw [h1, append_command_log]; exact append_sorted _ h hb _ _

/-! ### A leader stays leader through its term, and keeps its log -/

theorem rv_keeps (st : RaftState) (msg : Message) (hl : st.role = JankKw.mk "leader")
    (hsv : SelfVoted st) (hid : st.id ≠ -1) (hrv : msg.from_ ≠ st.id)
    (ht : (handle_request_vote st msg).state.current_term = st.current_term) :
    (handle_request_vote st msg).state.role = JankKw.mk "leader" := by
  have hv := (hsv (Or.inr hl)).1
  unfold handle_request_vote request_vote_state at ht ⊢
  dsimp only at ht ⊢
  by_cases hlt : st.current_term < msg.term
  · exfalso
    split at ht <;> simp [vote_advance_state, vote_next_term, hlt] at ht <;> omega
  · by_cases hg : vote_grant_condition_q st msg = true
    · exfalso
      obtain ⟨_, hfrom, _, hvf⟩ := grant_spec st msg hg
      simp [vote_advance_state, hlt, hv] at hvf
      rcases hvf with hvf | hvf
      · exact hid hvf
      · exact hrv (hfrom.trans hvf.symm)
    · simp only [hg, Bool.false_eq_true, if_false]
      simp [vote_advance_state, hlt, hl]

theorem vr_keeps (st : RaftState) (msg : Message) (hl : st.role = JankKw.mk "leader")
    (ht : (handle_vote_response st msg).current_term = st.current_term) :
    (handle_vote_response st msg).role = JankKw.mk "leader" := by
  unfold handle_vote_response at ht ⊢
  split at ht
  · rename_i hlt
    simp [step_down] at ht
    omega
  · rw [if_neg (by assumption)]
    unfold vote_response_state vote_response_eligible_q
    simp [hl]

theorem ae_keeps (st : RaftState) (msg : Message) (hl : st.role = JankKw.mk "leader")
    (hae : msg.term ≠ st.current_term)
    (ht : (handle_append_entries st msg).state.current_term = st.current_term) :
    (handle_append_entries st msg).state.role = JankKw.mk "leader" ∧
      (handle_append_entries st msg).state.log = st.log := by
  unfold handle_append_entries commit_clients apply_committed_clients append_entries_state at ht ⊢
  dsimp only at ht ⊢
  by_cases hlt : msg.term < st.current_term
  · simp [hlt, hl]
  · exfalso
    simp only [hlt, if_false] at ht
    split at ht <;> simp at ht <;> exact hae ht

theorem ar_keeps (st : RaftState) (msg : Message) (hl : st.role = JankKw.mk "leader")
    (ht : (handle_append_response st msg).current_term = st.current_term) :
    (handle_append_response st msg).role = JankKw.mk "leader" := by
  unfold handle_append_response append_response_state at ht ⊢
  dsimp only at ht ⊢
  by_cases hlt : st.current_term < msg.term
  · exfalso
    simp only [hlt, if_true] at ht
    split at ht <;> (try split at ht) <;>
      simp [advance_commit_keeps, hlt] at ht <;> omega
  · simp only [hlt, if_false]
    split <;> (try split) <;> (try split) <;> simp [(advance_commit_fields _).1, hl]

theorem act_leader_keeps (S : JankState) (st : RaftState) (step : Step)
    (hl : st.role = JankKw.mk "leader") (hsv : SelfVoted st) (hid : st.id ≠ -1)
    (hae : Delivered step → step.msg.type = JankKw.mk "append-entries" →
      step.msg.term ≠ st.current_term)
    (hrv : Delivered step → step.msg.type = JankKw.mk "request-vote" → step.msg.from_ ≠ st.id)
    (ht : (act__state S st step false).1.state.current_term = st.current_term) :
    (act__state S st step false).1.state.role = JankKw.mk "leader" ∧
      ∀ e ∈ st.log, e ∈ (act__state S st step false).1.state.log := by
  rw [act_state] at ht ⊢
  by_cases hk : step.kind = JankKw.mk "elect"
  · exfalso
    rw [if_pos hk, (start_election_spec st).2.2.1] at ht
    omega
  rw [if_neg hk] at ht ⊢
  by_cases hs : step.kind = JankKw.mk "submit"
  · rw [if_pos hs, if_pos hl] at ht ⊢
    refine ⟨by simp [append_command, hl], fun e he => ?_⟩
    rw [append_command_log]; exact List.mem_append_left _ he
  rw [if_neg hs] at ht ⊢
  by_cases h1 : step.msg.type = JankKw.mk "request-vote"
  · rw [if_pos h1] at ht ⊢
    exact ⟨rv_keeps st _ hl hsv hid (hrv ⟨hk, hs⟩ h1) ht, fun e he => by rw [rv_log]; exact he⟩
  rw [if_neg h1] at ht ⊢
  by_cases h2 : step.msg.type = JankKw.mk "request-vote-response"
  · rw [if_pos h2] at ht ⊢
    exact ⟨vr_keeps st _ hl ht, fun e he => by rw [vr_log]; exact he⟩
  rw [if_neg h2] at ht ⊢
  by_cases h3 : step.msg.type = JankKw.mk "append-entries"
  · rw [if_pos h3] at ht ⊢
    obtain ⟨hr, hlg⟩ := ae_keeps st _ hl (hae ⟨hk, hs⟩ h3) ht
    exact ⟨hr, fun e he => by rw [hlg]; exact he⟩
  rw [if_neg h3] at ht ⊢
  by_cases h4 : step.msg.type = JankKw.mk "append-entries-response"
  · rw [if_pos h4] at ht ⊢
    exact ⟨ar_keeps st _ hl ht, fun e he => by rw [ar_log]; exact he⟩
  rw [if_neg h4] at ht ⊢
  exact ⟨hl, fun e he => he⟩

/-! ### The cluster: every entry has a maker -/

/-- An entry some node has on disk, or some message carries. -/
def Anywhere (nodes : List Node) (e : Entry) : Prop :=
  (∃ n ∈ nodes, e ∈ n.disk.log) ∨ ∃ m ∈ network nodes, e ∈ m.entries

/-- A granted vote answers a RequestVote of its candidate, on the network. -/
def GrantEv (net : List Message) : Prop :=
  ∀ g ∈ net, g.type = JankKw.mk "request-vote-response" → g.granted = true →
    ∃ r ∈ net, r.type = JankKw.mk "request-vote" ∧ r.from_ = g.to ∧ r.candidate_id = g.to ∧
      r.term = g.term

/-- AppendEntries, their answers and RequestVotes never go to their sender. -/
def NoSelf (net : List Message) : Prop := ∀ m ∈ net, Wire m → m.to ≠ m.from_

/-- e was made by c, elected in e's term; while c's disk is in that term, c
leads and holds e. An entry of term 0 is every log's first entry. -/
def Made (ids : List Int32) (nodes : List Node) (e : Entry) : Prop :=
  (e.term = 0 → e = entry 0 0 0) ∧
  (0 < e.term → ∃ c ∈ ids, ElectedIn (network nodes) ids c e.term ∧
    ∀ n ∈ nodes, n.disk.id = c → e.term ≤ n.disk.current_term ∧
      (n.disk.current_term = e.term → n.disk.role = JankKw.mk "leader" ∧ e ∈ n.disk.log))

/-- The entry invariant after k actions: indices are in [0, k], every entry
has a maker, logs are sorted, and an entry is fixed by its term and index. -/
def EntryInv (ids : List Int32) (k : Nat) (nodes : List Node) : Prop :=
  GrantEv (network nodes) ∧ NoSelf (network nodes) ∧
  (∀ n ∈ nodes, Sorted n.disk.log) ∧
  (∀ e, Anywhere nodes e → 0 ≤ e.index.toInt ∧ e.index.toInt ≤ k ∧ Made ids nodes e) ∧
  (∀ e1 e2, Anywhere nodes e1 → Anywhere nodes e2 → e1.term = e2.term →
    e1.index = e2.index → e1 = e2)

theorem vote_of_rv {m : Message} (h : m.type = JankKw.mk "request-vote") :
    (vote_of m).some = true ∧ (vote_of m).term = m.term ∧
      (vote_of m).candidate = m.candidate_id := by
  simp [vote_of, h]

theorem other_of_two : ∀ (V : List Int32) (c : Int32), V.Nodup → 2 ≤ V.length → ∃ w ∈ V, w ≠ c
  | [], _, _, h2 => by simp at h2
  | [_], _, _, h2 => by simp at h2
  | a :: b :: _, c, hnd, _ => by
    have hab : a ≠ b := by
      intro h; rw [List.nodup_cons] at hnd; exact hnd.1 (h ▸ by simp)
    by_cases ha : a = c
    · exact ⟨b, by simp, fun hb => hab (ha.trans hb.symm)⟩
    · exact ⟨a, by simp, ha⟩

theorem eq_of_short : ∀ {ids : List Int32}, ids.length ≤ 1 → ∀ {x y : Int32}, x ∈ ids → y ∈ ids → x = y
  | [], _, _, _, hx, _ => by simp at hx
  | [_], _, _, _, hx, hy => by simp at hx hy; rw [hx, hy]
  | _ :: _ :: _, h, _, _, _, _ => by simp at h

/-- c's own vote in t is on the network (its RequestVote, which a voter
granted), or the cluster has one node. -/
theorem self_ev (ids : List Int32) (net : List Message) (hg : GrantEv net) (c : Int32) (t : Nat)
    (h : ElectedIn net ids c t) :
    ids.length ≤ 1 ∨ ∃ r ∈ net, r.from_ = c ∧ (vote_of r).some = true ∧ (vote_of r).term = t ∧
      (vote_of r).candidate = c := by
  obtain ⟨V, hnd, _, hq, hv⟩ := h
  by_cases h2 : 2 ≤ V.length
  · right
    obtain ⟨w, hw, hwc⟩ := other_of_two V c hnd h2
    rcases hv w hw with h1 | ⟨g, hg', hgr⟩
    · exact absurd h1 hwc
    · obtain ⟨r, hr, hrt, hrf, hrc, hrterm⟩ := hg g hg' hgr.1 hgr.2.1
      obtain ⟨hs, htm, hcd⟩ := vote_of_rv hrt
      exact ⟨r, hr, by rw [hrf, hgr.2.2.2.1], hs, by rw [htm, hrterm, hgr.2.2.1],
        by rw [hcd, hrc, hgr.2.2.2.1]⟩
  · left
    unfold quorum at hq
    omega

/-- Two nodes elected in one term are one node. -/
theorem elected_unique (ids : List Int32) (nodes : List Node) (hnd : ids.Nodup)
    (h : ClusterInv ids nodes) (hg : GrantEv (network nodes)) {x y : Int32} {t : Nat}
    (hx : x ∈ ids) (hy : y ∈ ids)
    (ex : ElectedIn (network nodes) ids x t) (ey : ElectedIn (network nodes) ids y t) : x = y := by
  have hinj : ∀ a ∈ nodes, ∀ b ∈ nodes, a.mem.id = b.mem.id → a = b := by
    intro a ha b hb hab
    exact node_inj (f := fun n => n.mem.id) (by rw [h.1]; exact hnd) ha hb hab
  have agree : ∀ a b, a ∈ network nodes → b ∈ network nodes → a.from_ = b.from_ →
      votes_agree_q (vote_of a) (vote_of b) = true := by
    intro a b ha' hb' hab
    obtain ⟨c1, hc1, hac, hcid1⟩ := sender_of ha' h.2
    obtain ⟨c2, hc2, hbc, hcid2⟩ := sender_of hb' h.2
    have hc : c1 = c2 := hinj c1 hc1 c2 hc2 (by rw [hcid1, hcid2, hab])
    rw [hc] at hac
    exact (h.2 c2 hc2).1.2.2.1.1 a hac b hbc
  rcases self_ev ids _ hg x t ex with hs | ⟨rx, hrx, hfx, sx, tx, cx⟩
  · exact eq_of_short hs hx hy
  rcases self_ev ids _ hg y t ey with hs | ⟨ry, hry, hfy, sy, ty, cy⟩
  · exact eq_of_short hs hx hy
  obtain ⟨V1, n1, s1, q1, e1⟩ := ex
  obtain ⟨V2, n2, s2, q2, e2⟩ := ey
  obtain ⟨v, hv1, hv2⟩ := quorum_meet ids V1 V2 hnd n1 n2 s1 s2 q1 q2
  rcases e1 v hv1 with hv1' | ⟨g1, hg1, hgr1⟩ <;> rcases e2 v hv2 with hv2' | ⟨g2, hg2, hgr2⟩
  · rw [← hv1', hv2']
  · obtain ⟨sg, tg, cg⟩ := vote_of_granted hgr2
    have := (votes_agree_iff _ _).mp (agree rx g2 hrx hg2 (by rw [hfx, hgr2.2.2.2.2, hv1']))
      sx sg (by rw [tx, tg])
    rw [cx, cg] at this
    exact this
  · obtain ⟨sg, tg, cg⟩ := vote_of_granted hgr1
    have := (votes_agree_iff _ _).mp (agree g1 ry hg1 hry (by rw [hfy, hgr1.2.2.2.2, hv2']))
      sg sy (by rw [tg, ty])
    rw [cg, cy] at this
    exact this
  · obtain ⟨sg1, tg1, cg1⟩ := vote_of_granted hgr1
    obtain ⟨sg2, tg2, cg2⟩ := vote_of_granted hgr2
    have := (votes_agree_iff _ _).mp
      (agree g1 g2 hg1 hg2 (by rw [hgr1.2.2.2.2, hgr2.2.2.2.2])) sg1 sg2 (by rw [tg1, tg2])
    rw [cg1, cg2] at this
    exact this

/-- After a real node step the disk is the old one or the state the handler
left in memory. -/
theorem node_step_disk (S : JankState) (n : Node) (step : Step) (hn : NodeInv n) :
    (node_step__state S n step false).1.disk = n.disk ∨
      (node_step__state S n step false).1.disk = (act__state S n.disk step false).1.state := by
  obtain ⟨hmem, hid, _, hsv⟩ := hn
  have hact := act_ok S n.mem step (hmem ▸ hid) (hmem ▸ hsv)
  rw [hmem] at hact
  unfold node_step__state
  rw [hmem]
  generalize act__state S n.disk step false = r at hact ⊢
  obtain ⟨h, S'⟩ := r
  obtain ⟨_, hlast, hpo⟩ := hact
  dsimp only at hlast hpo ⊢
  by_cases hc : step.crash = true
  · simp only [hc, ↓reduceIte]
    exact disk_of_persists h.state _ n.disk (persists_take _ _ step.cut hpo)
  · simp only [hc, Bool.false_eq_true, ↓reduceIte]
    exact Or.inr hlast

/-- The fresh entry a leader appends for a client command. -/
def fresh (d : RaftState) (c : Nat) : Entry := entry d.current_term (last_index d.log + 1) c

/-- An entry of a node's new disk: on its old disk, carried by the delivered
message, or the fresh entry of a leader's client command. -/
theorem node_disk_entries (S : JankState) (n : Node) (step : Step) (hn : NodeInv n) :
    ∀ e ∈ (node_step__state S n step false).1.disk.log, e ∈ n.disk.log ∨
      (Delivered step ∧ e ∈ step.msg.entries) ∨
      (step.kind = JankKw.mk "submit" ∧ n.disk.role = JankKw.mk "leader" ∧
        (node_step__state S n step false).1.disk = append_command n.disk step.command ∧
        e = fresh n.disk step.command) := by
  intro e he
  rcases node_step_disk S n step hn with h | h <;> rw [h] at he
  · exact Or.inl he
  · rcases act_log_shape S n.disk step with h1 | ⟨hd, h1⟩ | ⟨hs, hl, h1⟩
    · rw [h1] at he; exact Or.inl he
    · rw [h1] at he
      rcases merge_log_sub _ _ e he with h2 | h2
      · exact Or.inl h2
      · exact Or.inr (Or.inl ⟨hd, h2⟩)
    · rw [h1, append_command_log] at he
      rcases List.mem_append.mp he with h2 | h2
      · exact Or.inl h2
      · simp at h2
        exact Or.inr (Or.inr ⟨hs, hl, h.trans h1, h2⟩)

/-- The messages on the network after a cluster step: old ones, or ones the
stepped node sent, ok at its old or its new disk. -/
theorem steps_new_msgs (ids : List Int32) (nodes ys : List Node) (target : Int32) (step : Step)
    (h : ClusterInv ids nodes) (hsteps : Steps (TargetStep target step) nodes ys) :
    ∀ m ∈ network ys, m ∈ network nodes ∨ ∃ x ∈ nodes, x.mem.id = target ∧ ∃ S',
      (node_step__state S' x step false).1 ∈ ys ∧
      (SendOk step x.disk m ∨ SendOk step (node_step__state S' x step false).1.disk m) := by
    intro m hm
    obtain ⟨y, hy, hmy⟩ := (mem_network ys m).mp hm
    obtain ⟨x, hx, hr⟩ := steps_image hsteps y hy
    rcases hr with hy' | ⟨ht, S', hy'⟩
    · rw [hy'] at hmy; exact Or.inl ((mem_network nodes m).mpr ⟨x, hx, hmy⟩)
    · rw [hy'] at hmy hy
      rcases node_step_sends S' x step (h.2 x hx).1 m hmy with h1 | h1 | h1
      · exact Or.inl ((mem_network nodes m).mpr ⟨x, hx, h1⟩)
      · exact Or.inr ⟨x, hx, ht, S', hy, Or.inl h1⟩
      · exact Or.inr ⟨x, hx, ht, S', hy, Or.inr h1⟩

/-- A log's last index is in [-1, k]. -/
theorem last_bound (ids : List Int32) (k : Nat) (nodes : List Node) (he : EntryInv ids k nodes) :
    ∀ x ∈ nodes,
      -1 ≤ (last_index x.disk.log).toInt ∧ (last_index x.disk.log).toInt ≤ k := by
    intro x hx
    unfold last_index last_entry
    rcases last_mem x.disk.log missing_entry with h1 | h1
    · rw [h1]
      have : missing_entry.index.toInt = -1 := by decide
      omega
    · have := he.2.2.2.1 _ (Or.inl ⟨x, hx, h1⟩)
      omega

/-- An entry anywhere, of the term of the fresh entry a leader would append,
has another index: it sits on the leader's log, below it. -/
theorem fresh_old_of (ids : List Int32) (k : Nat) (nodes : List Node) (hnd : ids.Nodup)
    (h : ClusterInv ids nodes) (he : EntryInv ids k nodes) (hk : k < 2147483647) (c : Nat) :
    ∀ x ∈ nodes, x.disk.role = JankKw.mk "leader" →
      ∀ e, Anywhere nodes e → e.term = (fresh x.disk c).term →
      e.index ≠ (fresh x.disk c).index := by
  obtain ⟨hgrant, hself, hsorted, hent, huniq⟩ := he
  have hidsx : ∀ x ∈ nodes, x.mem.id ∈ ids := fun x hx => h.1 ▸ List.mem_map_of_mem hx
  have hdiskid : ∀ x ∈ nodes, x.disk.id = x.mem.id := fun x hx => by rw [(h.2 x hx).1.1]
  have hlast := last_bound ids k nodes ⟨hgrant, hself, hsorted, hent, huniq⟩
  have hfresh_idx : ∀ x ∈ nodes, (fresh x.disk c).index.toInt =
      (last_index x.disk.log).toInt + 1 := by
    intro x hx
    simp only [fresh, entry]
    exact succ_toInt (by have := hlast x hx; omega)
  have hleader_el : ∀ x ∈ nodes, x.disk.role = JankKw.mk "leader" →
      ElectedIn (network nodes) ids x.disk.id x.disk.current_term := fun x hx hl =>
    elected_of_leader ids nodes h x.disk (h.2 x hx).2.2.2 hl (h.2 x hx).2.1
      (by rw [hdiskid x hx]; exact hidsx x hx)
  intro x hx hl e hany het heq
  obtain ⟨_, _, _, hsv⟩ := (h.2 x hx).1
  have hpos : 0 < x.disk.current_term := (hsv (Or.inr hl)).2
  have het' : e.term = x.disk.current_term := by simpa [fresh, entry] using het
  obtain ⟨_, _, hmade⟩ := hent e hany
  obtain ⟨c, hc, hel, hcl⟩ := hmade.2 (by omega)
  rw [het'] at hel
  have hcx : c = x.disk.id := elected_unique ids nodes hnd h hgrant hc
    (by rw [hdiskid x hx]; exact hidsx x hx) hel (hleader_el x hx hl)
  obtain ⟨_, hcur⟩ := hcl x hx hcx.symm
  obtain ⟨_, hex⟩ := hcur het'.symm
  have hle := sorted_le_last x.disk.log missing_entry (hsorted x hx) e hex
  have hfi := hfresh_idx x hx
  rw [← heq] at hfi
  unfold last_index last_entry at hfi
  omega

/-- A leader the step reaches keeps leading, and keeps its log, while its
term stays: nothing reaches it that could change them. -/
theorem leader_keeps_of (ids : List Int32) (nodes : List Node) (target : Int32) (step : Step)
    (hnd : ids.Nodup) (h : ClusterInv ids nodes) (ha : AEInv ids nodes)
    (hgrant : GrantEv (network nodes)) (hself : NoSelf (network nodes))
    (hd : step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
      step.msg ∈ network nodes ∧ step.msg.to = target) :
    ∀ x ∈ nodes, x.mem.id = target → ∀ S', x.disk.role = JankKw.mk "leader" →
      (node_step__state S' x step false).1.disk.current_term = x.disk.current_term →
      (node_step__state S' x step false).1.disk.role = JankKw.mk "leader" ∧
        ∀ e ∈ x.disk.log, e ∈ (node_step__state S' x step false).1.disk.log := by
  have hd' : ∀ x ∈ nodes, x.mem.id = target →
      (step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
        step.msg ∈ network nodes ∧ step.msg.to = x.mem.id) :=
    fun x _ ht hk hs => ⟨(hd hk hs).1, (hd hk hs).2.trans ht.symm⟩
  have hidsx : ∀ x ∈ nodes, x.mem.id ∈ ids := fun x hx => h.1 ▸ List.mem_map_of_mem hx
  have hdiskid : ∀ x ∈ nodes, x.disk.id = x.mem.id := fun x hx => by rw [(h.2 x hx).1.1]
  have hleader_el : ∀ x ∈ nodes, x.disk.role = JankKw.mk "leader" →
      ElectedIn (network nodes) ids x.disk.id x.disk.current_term := fun x hx hl =>
    elected_of_leader ids nodes h x.disk (h.2 x hx).2.2.2 hl (h.2 x hx).2.1
      (by rw [hdiskid x hx]; exact hidsx x hx)
  intro x hx ht S' hl hterm
  rcases node_step_disk S' x step (h.2 x hx).1 with h1 | h1 <;> rw [h1] at hterm ⊢
  · exact ⟨hl, fun e he => he⟩
  · obtain ⟨_, hid, _, hsv⟩ := (h.2 x hx).1
    refine act_leader_keeps S' x.disk step hl hsv hid ?_ ?_ hterm
    · -- an AppendEntries of x's own term is x's: it never reaches x
      intro hdel hae hterm'
      obtain ⟨hmn, hto⟩ := hd' x hx ht hdel.1 hdel.2
      have e1 := ha step.msg hmn hae
      rw [hterm'] at e1
      obtain ⟨c, hc, _, hcid⟩ := sender_of hmn h.2
      have := elected_unique ids nodes hnd h hgrant (by rw [← hcid]; exact hidsx c hc)
        (by rw [hdiskid x hx]; exact hidsx x hx) e1 (hleader_el x hx hl)
      exact hself step.msg hmn (Or.inl hae) (by rw [hto, ← hdiskid x hx, this])
    · intro hdel hrv hf
      obtain ⟨hmn, hto⟩ := hd' x hx ht hdel.1 hdel.2
      exact hself step.msg hmn (Or.inr (Or.inr hrv)) (by rw [hto, ← hdiskid x hx, hf])

theorem map_step_entries (S : JankState) (ids : List Int32) (k : Nat) (nodes : List Node)
    (target : Int32) (step : Step) (g : List Node × JankState → Node → List Node × JankState)
    (hg : ∀ acc x, (g acc x).1 = acc.1 ++ [(step_node__state acc.2 x target step false).1])
    (hnd : ids.Nodup) (h : ClusterInv ids nodes) (ha : AEInv ids nodes)
    (he : EntryInv ids k nodes) (hk : k < 2147483647)
    (hd : step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
      step.msg ∈ network nodes ∧ step.msg.to = target) :
    EntryInv ids (k + 1) (List.foldl g ([], S) nodes).1 := by
  have hys := map_step_inv S ids nodes target step g hg h hd
  have hsteps : Steps (TargetStep target step) nodes (List.foldl g ([], S) nodes).1 := by
    have := fold_steps (TargetStep target step) g (fun acc x => ⟨_, hg acc x, by
      unfold step_node__state
      split
      · rename_i ht; exact Or.inr ⟨ht, acc.2, rfl⟩
      · exact Or.inl rfl⟩) nodes [] ([], S) .nil
    simpa using this
  generalize (List.foldl g ([], S) nodes).1 = ys at hsteps hys ⊢
  obtain ⟨hgrant, hself, hsorted, hent, huniq⟩ := he
  have hd' : ∀ x ∈ nodes, x.mem.id = target →
      (step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
        step.msg ∈ network nodes ∧ step.msg.to = x.mem.id) :=
    fun x _ ht hk hs => ⟨(hd hk hs).1, (hd hk hs).2.trans ht.symm⟩
  have hnet : ∀ m ∈ network nodes, m ∈ network ys := by
    intro m hm
    obtain ⟨x, hx, hmx⟩ := (mem_network nodes m).mp hm
    obtain ⟨y, hy, hr⟩ := steps_preimage hsteps x hx
    refine (mem_network ys m).mpr ⟨y, hy, ?_⟩
    rcases hr with hy' | ⟨ht, S', hy'⟩ <;> rw [hy']
    · exact hmx
    · exact (node_step_ok S' x step ids (network nodes) (h.2 x hx) (hd' x hx ht)).2.2 m hmx
  have hinjx : ∀ a ∈ nodes, ∀ b ∈ nodes, a.mem.id = b.mem.id → a = b := fun a ha b hb hab =>
    node_inj (f := fun n => n.mem.id) (by rw [h.1]; exact hnd) ha hb hab
  have hinjy : ∀ a ∈ ys, ∀ b ∈ ys, a.mem.id = b.mem.id → a = b := fun a ha b hb hab =>
    node_inj (f := fun n => n.mem.id) (by rw [hys.1]; exact hnd) ha hb hab
  have hidsx : ∀ x ∈ nodes, x.mem.id ∈ ids := fun x hx => h.1 ▸ List.mem_map_of_mem hx
  have hdiskid : ∀ x ∈ nodes, x.disk.id = x.mem.id := fun x hx => by rw [(h.2 x hx).1.1]
  have hstep_id : ∀ x ∈ nodes, ∀ S',
      (node_step__state S' x step false).1.disk.id = x.disk.id :=
    fun x hx S' => (node_step_later S' x step (h.2 x hx).1).2.1.1
  have hstep_term : ∀ x ∈ nodes, ∀ S',
      x.disk.current_term ≤ (node_step__state S' x step false).1.disk.current_term := by
    intro x hx S'
    rcases (node_step_later S' x step (h.2 x hx).1).2.1.2.2 with h1 | ⟨h1, _⟩ <;> omega
  have hlast := last_bound ids k nodes ⟨hgrant, hself, hsorted, hent, huniq⟩
  have hfresh_idx : ∀ x ∈ nodes, (fresh x.disk step.command).index.toInt =
      (last_index x.disk.log).toInt + 1 := by
    intro x hx
    simp only [fresh, entry]
    exact succ_toInt (by have := hlast x hx; omega)
  have hleader_el : ∀ x ∈ nodes, x.disk.role = JankKw.mk "leader" →
      ElectedIn (network nodes) ids x.disk.id x.disk.current_term := fun x hx hl =>
    elected_of_leader ids nodes h x.disk (h.2 x hx).2.2.2 hl (h.2 x hx).2.1
      (by rw [hdiskid x hx]; exact hidsx x hx)
  -- what the network gained: messages a stepped node sent at its old or new disk
  have hnewm := steps_new_msgs ids nodes ys target step h hsteps
  -- a leader of the step keeps leading, and its log, while its term stays
  have hkeeps := leader_keeps_of ids nodes target step hnd h ha hgrant hself hd
  -- what is anywhere now was anywhere, or is a leader's fresh entry
  have hnewe : ∀ e, Anywhere ys e → Anywhere nodes e ∨ ∃ x ∈ nodes, x.mem.id = target ∧
      step.kind = JankKw.mk "submit" ∧ x.disk.role = JankKw.mk "leader" ∧
      (∃ S', (node_step__state S' x step false).1 ∈ ys ∧
        (node_step__state S' x step false).1.disk = append_command x.disk step.command) ∧
      e = fresh x.disk step.command := by
    have hdisk : ∀ x ∈ nodes, x.mem.id = target → ∀ S', (node_step__state S' x step false).1 ∈ ys →
        ∀ e ∈ (node_step__state S' x step false).1.disk.log, Anywhere nodes e ∨
          ∃ x ∈ nodes, x.mem.id = target ∧
          step.kind = JankKw.mk "submit" ∧ x.disk.role = JankKw.mk "leader" ∧
          (∃ S', (node_step__state S' x step false).1 ∈ ys ∧
            (node_step__state S' x step false).1.disk = append_command x.disk step.command) ∧
          e = fresh x.disk step.command := by
      intro x hx ht S' hy e hey
      rcases node_disk_entries S' x step (h.2 x hx).1 e hey with h1 | ⟨hdel, h1⟩ | ⟨hs, hl, hdk, hf⟩
      · exact Or.inl (Or.inl ⟨x, hx, h1⟩)
      · exact Or.inl (Or.inr ⟨step.msg, (hd' x hx ht hdel.1 hdel.2).1, h1⟩)
      · exact Or.inr ⟨x, hx, ht, hs, hl, ⟨S', hy, hdk⟩, hf⟩
    intro e hany
    rcases hany with ⟨y, hy, hey⟩ | ⟨m, hm, hem⟩
    · obtain ⟨x, hx, hr⟩ := steps_image hsteps y hy
      rcases hr with hy' | ⟨ht, S', hy'⟩
      · rw [hy'] at hey; exact Or.inl (Or.inl ⟨x, hx, hey⟩)
      · rw [hy'] at hey hy; exact hdisk x hx ht S' hy e hey
    · rcases hnewm m hm with h1 | ⟨x, hx, ht, S', hy, h1 | h1⟩
      · exact Or.inl (Or.inr ⟨m, h1, hem⟩)
      · exact Or.inl (Or.inl ⟨x, hx, h1.2.2.2.1 e hem⟩)
      · exact hdisk x hx ht S' hy e (h1.2.2.2.1 e hem)
  -- an old entry of a fresh entry's term sits on its leader's log, below it
  have fresh_old := fresh_old_of ids k nodes hnd h ⟨hgrant, hself, hsorted, hent, huniq⟩ hk
    step.command
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · -- granted votes still answer RequestVotes on the network
    intro g hgm hty hgr
    rcases hnewm g hgm with h1 | ⟨x, hx, ht, S', _, hok⟩
    · obtain ⟨r, hr, h2⟩ := hgrant g h1 hty hgr
      exact ⟨r, hnet r hr, h2⟩
    · have hrv : SendOk step x.disk g ∨ SendOk step (node_step__state S' x step false).1.disk g :=
        hok
      have key : Delivered step ∧ step.msg.type = JankKw.mk "request-vote" ∧
          g.to = step.msg.from_ ∧ g.term = step.msg.term ∧
          step.msg.candidate_id = step.msg.from_ := by
        rcases hrv with h1 | h1
        · exact h1.2.2.2.2.1 hty hgr
        · exact h1.2.2.2.2.1 hty hgr
      obtain ⟨hdel, hrt, hto, hterm, hcand⟩ := key
      exact ⟨step.msg, hnet _ (hd' x hx ht hdel.1 hdel.2).1, hrt, hto.symm,
        by rw [hcand, hto], hterm.symm⟩
  · -- nothing goes to its own sender
    intro m hm hw
    rcases hnewm m hm with h1 | ⟨x, hx, ht, S', _, hok⟩
    · exact hself m h1 hw
    have hfrom : m.from_ = x.mem.id ∧ (Wire m → m.to ≠ m.from_ ∨ (Delivered step ∧
        m.to = step.msg.from_ ∧ (step.msg.type = JankKw.mk "append-entries" ∨
          step.msg.type = JankKw.mk "append-entries-response"))) := by
      rcases hok with h1 | h1
      · exact ⟨h1.2.1.trans (hdiskid x hx), h1.2.2.2.2.2.1⟩
      · exact ⟨h1.2.1.trans ((hstep_id x hx S').trans (hdiskid x hx)), h1.2.2.2.2.2.1⟩
    rcases hfrom.2 hw with h2 | ⟨hdel, hto, hty⟩
    · exact h2
    · obtain ⟨hmn, hmto⟩ := hd' x hx ht hdel.1 hdel.2
      have hne := hself step.msg hmn (by rcases hty with h3 | h3 <;> simp [Wire, h3])
      intro heq
      apply hne
      rw [hmto, ← hfrom.1, ← heq, hto]
  · -- logs stay sorted
    intro y hy
    obtain ⟨x, hx, hr⟩ := steps_image hsteps y hy
    rcases hr with hy' | ⟨ht, S', hy'⟩ <;> rw [hy']
    · exact hsorted x hx
    · rcases node_step_disk S' x step (h.2 x hx).1 with h1 | h1 <;> rw [h1]
      · exact hsorted x hx
      · exact act_sorted S' x.disk step (hsorted x hx) (by have := hlast x hx; omega)
  · -- every entry has a maker
    intro e hany
    rcases hnewe e hany with hold | ⟨x, hx, ht, hs, hl, ⟨S', hy, hdk⟩, rfl⟩
    · obtain ⟨h0, hk', hmade⟩ := hent e hold
      refine ⟨h0, by omega, hmade.1, fun hpos => ?_⟩
      obtain ⟨c, hc, hel, hcl⟩ := hmade.2 hpos
      refine ⟨c, hc, elected_mono hel hnet, fun n' hn' hid' => ?_⟩
      obtain ⟨x, hx, hr⟩ := steps_image hsteps n' hn'
      rcases hr with hy' | ⟨ht, S', hy'⟩
      · rw [hy'] at hid' ⊢; exact hcl x hx hid'
      · rw [hy'] at hid' ⊢
        have hxid : x.disk.id = c := (hstep_id x hx S').symm.trans hid'
        obtain ⟨hle, hcur⟩ := hcl x hx hxid
        have hmono := hstep_term x hx S'
        refine ⟨Nat.le_trans hle hmono, fun heq => ?_⟩
        have hxt : x.disk.current_term = e.term := by omega
        obtain ⟨hl, hex⟩ := hcur hxt
        obtain ⟨hl', hsub⟩ := hkeeps x hx ht S' hl (by omega)
        exact ⟨hl', hsub e hex⟩
    · have hb := hlast x hx
      have hidx := hfresh_idx x hx
      obtain ⟨_, _, _, hsv⟩ := (h.2 x hx).1
      have hpos : 0 < x.disk.current_term := (hsv (Or.inr hl)).2
      refine ⟨by omega, by omega, fun h0 => by simp [fresh, entry] at h0; omega, fun _ => ?_⟩
      refine ⟨x.disk.id, by rw [hdiskid x hx]; exact hidsx x hx, ?_, ?_⟩
      · simpa [fresh, entry] using elected_mono (hleader_el x hx hl) hnet
      · intro n' hn' hid'
        have hy_mem : (node_step__state S' x step false).1.mem.id = x.mem.id :=
          (node_step_later S' x step (h.2 x hx).1).1
        have hn'y : n' = (node_step__state S' x step false).1 := by
          apply hinjy n' hn' _ hy
          rw [(hys.2 n' hn').1.1, hid', hdiskid x hx, hy_mem]
        rw [hn'y, hdk]
        simp [fresh, append_command, entry, hl]
  · -- an entry is fixed by its term and index
    intro e1 e2 h1 h2 hterm hidx
    rcases hnewe e1 h1 with o1 | ⟨x1, hx1, ht1, _, hl1, _, rfl⟩ <;>
      rcases hnewe e2 h2 with o2 | ⟨x2, hx2, ht2, _, hl2, _, rfl⟩
    · exact huniq e1 e2 o1 o2 hterm hidx
    · exact absurd hidx (fresh_old x2 hx2 hl2 e1 o1 hterm)
    · exact absurd hidx.symm (fresh_old x1 hx1 hl1 e2 o2 hterm.symm)
    · have : x1 = x2 := hinjx x1 hx1 x2 hx2 (by rw [ht1, ht2])
      rw [this]

theorem entry_inv_succ {ids : List Int32} {k : Nat} {nodes : List Node}
    (h : EntryInv ids k nodes) : EntryInv ids (k + 1) nodes := by
  obtain ⟨h1, h2, h3, h4, h5⟩ := h
  refine ⟨h1, h2, h3, fun e he => ?_, h5⟩
  obtain ⟨a, b, c⟩ := h4 e he
  exact ⟨a, by omega, c⟩

theorem cluster_step_entries (S : JankState) (ids : List Int32) (k : Nat) (nodes : List Node)
    (a : Action) (hnd : ids.Nodup) (h : ClusterInv ids nodes) (ha : AEInv ids nodes)
    (he : EntryInv ids k nodes) (hk : k < 2147483647) :
    EntryInv ids (k + 1) (cluster_step__state S nodes a false).1 := by
  unfold cluster_step__state
  split
  · dsimp only
    split
    · rename_i hlt
      refine map_step_entries S ids k nodes ((network nodes).getD a.pick default).to
        (Step.mk (JankKw.mk "deliver") ((network nodes).getD a.pick default) a.crash a.cut 0) _
        (fun _ _ => rfl) hnd h ha he hk ?_
      intro _ _
      refine ⟨?_, rfl⟩
      rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hlt]
      exact List.getElem_mem hlt
    · exact entry_inv_succ he
  · refine map_step_entries S ids k nodes a.node _ _ (fun _ _ => rfl) hnd h ha he hk ?_
    intro hk hs
    by_cases hc : a.kind = JankKw.mk "submit" <;> simp [hc] at hk hs

theorem boot_no_msgs (ids : List Int32) : ∀ m, m ∉ network (boot ids) := by
  intro m hm
  obtain ⟨n, hn, hmn⟩ := (mem_network _ m).mp hm
  unfold boot at hn
  simp only [List.mem_map] at hn
  obtain ⟨id, _, rfl⟩ := hn
  simp at hmn

theorem boot_log (ids : List Int32) : ∀ n ∈ boot ids, n.disk.log = [entry 0 0 0] := by
  intro n hn
  unfold boot at hn
  simp only [List.mem_map] at hn
  obtain ⟨id, _, rfl⟩ := hn
  simp [new_state, initial_log]

theorem boot_entries (ids : List Int32) : EntryInv ids 0 (boot ids) := by
  have hany : ∀ e, Anywhere (boot ids) e → e = entry 0 0 0 := by
    intro e h
    rcases h with ⟨n, hn, he⟩ | ⟨m, hm, _⟩
    · rw [boot_log ids n hn] at he; simpa using he
    · exact absurd hm (boot_no_msgs ids m)
  refine ⟨fun g hg => absurd hg (boot_no_msgs ids g), fun m hm => absurd hm (boot_no_msgs ids m),
    fun n hn => by rw [boot_log ids n hn]; simp [Sorted], fun e he => ?_,
    fun e1 e2 h1 h2 _ _ => by rw [hany e1 h1, hany e2 h2]⟩
  rw [hany e he]
  refine ⟨by decide, by decide, fun _ => rfl, fun h => by simp [entry] at h⟩

theorem foldl_count {α β : Type} (P : Nat → α → Prop) (f : α → β → α)
    (hf : ∀ k a x, P k a → k < 2147483647 → P (k + 1) (f a x)) :
    ∀ (xs : List β) (k : Nat) (a : α), P k a → k + xs.length < 2147483648 →
      ∀ n, n = k + xs.length → P n (List.foldl f a xs)
  | [], k, a, h, _, n, hn => by simp at hn; rw [hn]; exact h
  | x :: xs, k, a, h, hb, n, hn => by
    simp only [List.foldl]
    simp only [List.length_cons] at hb hn
    exact foldl_count P f hf xs (k + 1) (f a x) (hf k a x h (by omega)) (by omega) n (by omega)

theorem mem_foldl_append {α β : Type} (f : β → List α) : ∀ (xs : List β) (acc : List α) (e : α),
    e ∈ List.foldl (fun es x => es ++ f x) acc xs ↔ e ∈ acc ∨ ∃ x ∈ xs, e ∈ f x
  | [], acc, e => by simp
  | x :: xs, acc, e => by
    simp only [List.foldl]
    rw [mem_foldl_append f xs (acc ++ f x) e]
    simp [or_assoc]

theorem unique_of_inv (ids : List Int32) (nodes : List Node) (h : ClusterInv ids nodes) {k : Nat}
    (he : EntryInv ids k nodes) : entries_unique_q (all_entries nodes) = true := by
  have hany : ∀ e ∈ all_entries nodes, Anywhere nodes e := by
    intro e hmem
    unfold all_entries at hmem
    rcases List.mem_append.mp hmem with h1 | h1
    · have := (mem_foldl_append (fun n : Node => n.mem.log) nodes [] e).mp h1
      simp at this
      obtain ⟨n, hn, hen⟩ := this
      exact Or.inl ⟨n, hn, by rw [← (h.2 n hn).1.1]; exact hen⟩
    · have := (mem_foldl_append (fun m : Message => m.entries) (network nodes) [] e).mp h1
      simp at this
      obtain ⟨m, hm, hem⟩ := this
      exact Or.inr ⟨m, hm, hem⟩
  unfold entries_unique_q
  apply foldl_true
  intro a ha
  dsimp only
  rw [if_pos rfl]
  apply foldl_true
  intro b hb
  have key := he.2.2.2.2 a b (hany a ha) (hany b hb)
  by_cases h1 : a.term = b.term <;> by_cases h2 : a.index = b.index <;> simp [h1, h2]
  rw [key h1 h2]
  simp [same_entry_q]

/-- An entry is fixed by its term and index: for the real raft.server, in a
cluster of distinct, real ids, through any deliveries, timeouts, client
commands and crashes (runs shorter than i32max actions), two entries with
the same term and index, in any logs or messages, are the same entry. -/
theorem cluster_unique_entries (S : JankState) (ids : List Int32) (actions : List Action)
    (hok : ids_ok_q ids = true) (hlen : actions.length < 2147483647) :
    entries_unique_q (all_entries (run_cluster__state S ids actions false).1) = true := by
  obtain ⟨hnd, hneg⟩ := ids_ok_spec ids hok
  have h : ClusterInv ids (run_cluster__state S ids actions false).1 ∧
      AEInv ids (run_cluster__state S ids actions false).1 ∧
      EntryInv ids actions.length (run_cluster__state S ids actions false).1 := by
    unfold run_cluster__state run_from__state
    apply foldl_count (fun k (acc : List Node × JankState) =>
        ClusterInv ids acc.1 ∧ AEInv ids acc.1 ∧ EntryInv ids k acc.1) _
      (fun k acc x hacc hk => ⟨cluster_step_inv acc.2 ids acc.1 x hacc.1,
        cluster_step_ae acc.2 ids acc.1 x hacc.1 hacc.2.1,
        cluster_step_entries acc.2 ids k acc.1 x hnd hacc.1 hacc.2.1 hacc.2.2 hk⟩)
      actions 0 (boot ids, S) ⟨boot_inv ids hneg, boot_ae ids, boot_entries ids⟩ (by omega)
    omega
  exact unique_of_inv ids _ h.1 h.2.2

/-! ### Leader Append-Only -/

/-- Node i, which led term t with log L: every node with its id is past t,
or still leads t and holds every entry of L. -/
def KeepsFrom (i : Int32) (t : Nat) (L : List Entry) (nodes : List Node) : Prop :=
  ∀ y ∈ nodes, y.disk.id = i → t < y.disk.current_term ∨
    (y.disk.current_term = t ∧ y.disk.role = JankKw.mk "leader" ∧ ∀ e ∈ L, e ∈ y.disk.log)

theorem map_step_keeps (S : JankState) (ids : List Int32) (nodes : List Node)
    (target : Int32) (step : Step) (g : List Node × JankState → Node → List Node × JankState)
    (hg : ∀ acc x, (g acc x).1 = acc.1 ++ [(step_node__state acc.2 x target step false).1])
    (hnd : ids.Nodup) (h : ClusterInv ids nodes) (ha : AEInv ids nodes)
    (hgrant : GrantEv (network nodes)) (hself : NoSelf (network nodes))
    (hd : step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
      step.msg ∈ network nodes ∧ step.msg.to = target)
    (i : Int32) (t : Nat) (L : List Entry) (hk : KeepsFrom i t L nodes) :
    KeepsFrom i t L (List.foldl g ([], S) nodes).1 := by
  have hsteps : Steps (TargetStep target step) nodes (List.foldl g ([], S) nodes).1 := by
    have := fold_steps (TargetStep target step) g (fun acc x => ⟨_, hg acc x, by
      unfold step_node__state
      split
      · rename_i ht; exact Or.inr ⟨ht, acc.2, rfl⟩
      · exact Or.inl rfl⟩) nodes [] ([], S) .nil
    simpa using this
  generalize (List.foldl g ([], S) nodes).1 = ys at hsteps ⊢
  have hkeeps := leader_keeps_of ids nodes target step hnd h ha hgrant hself hd
  intro y hy hid
  obtain ⟨x, hx, hr⟩ := steps_image hsteps y hy
  rcases hr with hy' | ⟨ht, S', hy'⟩
  · rw [hy'] at hid ⊢; exact hk x hx hid
  · rw [hy'] at hid ⊢
    have hxid : x.disk.id = i :=
      ((node_step_later S' x step (h.2 x hx).1).2.1.1).symm.trans hid
    have hmono : x.disk.current_term ≤ (node_step__state S' x step false).1.disk.current_term := by
      rcases (node_step_later S' x step (h.2 x hx).1).2.1.2.2 with h1 | ⟨h1, _⟩ <;> omega
    rcases hk x hx hxid with h1 | ⟨h1, hl, hsub⟩
    · exact Or.inl (by omega)
    · by_cases hlt : t < (node_step__state S' x step false).1.disk.current_term
      · exact Or.inl hlt
      · have hterm : (node_step__state S' x step false).1.disk.current_term =
            x.disk.current_term := by omega
        obtain ⟨hl', hsub'⟩ := hkeeps x hx ht S' hl hterm
        exact Or.inr ⟨by omega, hl', fun e he => hsub' e (hsub e he)⟩

theorem cluster_step_keeps (S : JankState) (ids : List Int32) (nodes : List Node) (a : Action)
    (hnd : ids.Nodup) (h : ClusterInv ids nodes) (ha : AEInv ids nodes)
    (hgrant : GrantEv (network nodes)) (hself : NoSelf (network nodes))
    (i : Int32) (t : Nat) (L : List Entry) (hk : KeepsFrom i t L nodes) :
    KeepsFrom i t L (cluster_step__state S nodes a false).1 := by
  unfold cluster_step__state
  split
  · dsimp only
    split
    · rename_i hlt
      refine map_step_keeps S ids nodes ((network nodes).getD a.pick default).to
        (Step.mk (JankKw.mk "deliver") ((network nodes).getD a.pick default) a.crash a.cut 0) _
        (fun _ _ => rfl) hnd h ha hgrant hself ?_ i t L hk
      intro _ _
      refine ⟨?_, rfl⟩
      rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hlt]
      exact List.getElem_mem hlt
    · exact hk
  · refine map_step_keeps S ids nodes a.node _ _ (fun _ _ => rfl) hnd h ha hgrant hself ?_ i t L hk
    intro hk hs
    by_cases hc : a.kind = JankKw.mk "submit" <;> simp [hc] at hk hs

/-- From any reachable cluster, through any more actions (runs shorter than
i32max actions in all), a leader of term t with log L is past t, or still
leads t and holds L. -/
theorem run_from_keeps (S : JankState) (ids : List Int32) (nodes : List Node) (more : List Action)
    (k : Nat) (hnd : ids.Nodup) (h : ClusterInv ids nodes) (ha : AEInv ids nodes)
    (he : EntryInv ids k nodes) (hb : k + more.length < 2147483647)
    (i : Int32) (t : Nat) (L : List Entry) (hk : KeepsFrom i t L nodes) :
    KeepsFrom i t L (run_from__state S nodes more false).1 := by
  unfold run_from__state
  have := foldl_count (fun k (acc : List Node × JankState) =>
      ClusterInv ids acc.1 ∧ AEInv ids acc.1 ∧ EntryInv ids k acc.1 ∧ KeepsFrom i t L acc.1) _
    (fun k acc x hacc hk => ⟨cluster_step_inv acc.2 ids acc.1 x hacc.1,
      cluster_step_ae acc.2 ids acc.1 x hacc.1 hacc.2.1,
      cluster_step_entries acc.2 ids k acc.1 x hnd hacc.1 hacc.2.1 hacc.2.2.1 hk,
      cluster_step_keeps acc.2 ids acc.1 x hnd hacc.1 hacc.2.1 hacc.2.2.1.1 hacc.2.2.1.2.1 i t L
        hacc.2.2.2⟩)
    more k (nodes, S) ⟨h, ha, he, hk⟩ (by omega) (k + more.length) rfl
  exact this.2.2.2

/-- A leader of the cluster now: every node is past its term or keeps it. -/
theorem keeps_now (ids : List Int32) (nodes : List Node) (hnd : ids.Nodup)
    (h : ClusterInv ids nodes) (x : Node) (hx : x ∈ nodes) (hl : x.disk.role = JankKw.mk "leader") :
    KeepsFrom x.disk.id x.disk.current_term x.disk.log nodes := by
  intro y hy hid
  have hinj : y = x := node_inj (f := fun n => n.mem.id) (by rw [h.1]; exact hnd) hy hx
    (by show y.mem.id = x.mem.id; rw [(h.2 y hy).1.1, (h.2 x hx).1.1]; exact hid)
  subst hinj
  exact Or.inr ⟨rfl, hl, fun e he => he⟩

theorem foldl_or_true {α : Type} (f : Bool → α → Bool) (hf : ∀ a, f true a = true) :
    ∀ (l : List α) (b : Bool), (b = true ∨ ∃ a ∈ l, f false a = true) → List.foldl f b l = true
  | [], b, h => by simpa using h
  | a :: l, b, h => by
    simp only [List.foldl]
    apply foldl_or_true f hf l
    cases b
    · by_cases hfa : f false a = true
      · exact Or.inl hfa
      · rcases h with h | ⟨y, hy, hfy⟩
        · simp at h
        · rcases List.mem_cons.mp hy with rfl | hy'
          · exact absurd hfy hfa
          · exact Or.inr ⟨y, hy', hfy⟩
    · exact Or.inl (hf a)

theorem keep_logs_of (ids : List Int32) (X Y : List Node) (hX : ClusterInv ids X)
    (hY : ClusterInv ids Y)
    (hk : ∀ x ∈ X, x.disk.role = JankKw.mk "leader" →
      KeepsFrom x.disk.id x.disk.current_term x.disk.log Y) :
    leaders_keep_logs_q X Y = true := by
  unfold leaders_keep_logs_q
  apply foldl_true
  intro x hx
  dsimp only
  rw [if_pos rfl]
  apply foldl_true
  intro y hy
  have hxm := (hX.2 x hx).1.1
  have hym := (hY.2 y hy).1.1
  simp only [leader_q] at *
  by_cases h1 : x.mem.role = JankKw.mk "leader" <;> by_cases h2 : y.mem.role = JankKw.mk "leader" <;>
    by_cases h3 : x.mem.id = y.mem.id <;>
    by_cases h4 : x.mem.current_term = y.mem.current_term <;> simp [h1, h2, h3, h4]
  rw [hxm, hym] at *
  rcases hk x hx h1 y hy h3.symm with h5 | ⟨_, _, hsub⟩
  · omega
  · unfold log_within_q
    apply foldl_true
    intro e he
    dsimp only
    rw [if_pos rfl]
    unfold has_entry_q
    exact foldl_or_true _ (fun _ => by simp) _ false
      (Or.inr ⟨e, hsub e he, by simp [same_entry_q]⟩)

/-- Raft's Leader Append-Only, for the real raft.server: in a cluster of
distinct, real ids, after any actions and any more actions (runs shorter
than i32max actions in all), a node that leads one term at both points
still holds every entry of its log from the first. -/
theorem cluster_leader_append_only (S : JankState) (ids : List Int32) (actions more : List Action)
    (hok : ids_ok_q ids = true) (hlen : actions.length + more.length < 2147483647) :
    (leaders_append_only_q__state S ids actions more false).1 = true := by
  obtain ⟨hnd, hneg⟩ := ids_ok_spec ids hok
  have hnow : ClusterInv ids (run_cluster__state S ids actions false).1 ∧
      AEInv ids (run_cluster__state S ids actions false).1 ∧
      EntryInv ids actions.length (run_cluster__state S ids actions false).1 := by
    unfold run_cluster__state run_from__state
    apply foldl_count (fun k (acc : List Node × JankState) =>
        ClusterInv ids acc.1 ∧ AEInv ids acc.1 ∧ EntryInv ids k acc.1) _
      (fun k acc x hacc hk => ⟨cluster_step_inv acc.2 ids acc.1 x hacc.1,
        cluster_step_ae acc.2 ids acc.1 x hacc.1 hacc.2.1,
        cluster_step_entries acc.2 ids k acc.1 x hnd hacc.1 hacc.2.1 hacc.2.2 hk⟩)
      actions 0 (boot ids, S) ⟨boot_inv ids hneg, boot_ae ids, boot_entries ids⟩ (by omega)
    omega
  unfold leaders_append_only_q__state
  generalize run_cluster__state S ids actions false = r at hnow ⊢
  obtain ⟨now, S1⟩ := r
  dsimp only at hnow ⊢
  have hlater := (run_from_later S1 ids now more hnow.1).1
  have hkeep : ∀ x ∈ now, x.disk.role = JankKw.mk "leader" →
      KeepsFrom x.disk.id x.disk.current_term x.disk.log (run_from__state S1 now more false).1 :=
    fun x hx hl => run_from_keeps S1 ids now more actions.length hnd hnow.1 hnow.2.1 hnow.2.2
      (by omega) _ _ _ (keeps_now ids now hnd hnow.1 x hx hl)
  generalize run_from__state S1 now more false = r2 at hlater hkeep ⊢
  obtain ⟨later, S2⟩ := r2
  dsimp only at hlater hkeep ⊢
  exact keep_logs_of ids now later hnow.1 hlater hkeep
