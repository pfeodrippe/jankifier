/-
Election Safety for raft.server, over the translated code (servers.jank): in
a cluster of distinct, real ids, through any deliveries of any message ever
sent (so loss, duplication and reordering), election timeouts and crashes
after any prefix of a handler's I/O, two leaders of one term are one node.
It builds on crash_safety.lean (one vote per term at each node). jank2lean
places both after the generated model, inside the check's namespace.

The argument:
- each node is crash-safe (NodeInv), its peers are the cluster's ids, what it
  sent is from it, and its state is Good: a candidate or leader voted for
  itself, a leader has a majority of votes, and each vote it counts is its
  own or a granted vote on the network (NodeOk);
- each real handler keeps Good (act_good): a vote response is counted only
  when it is on the network and addressed to the node; after a crash the
  disk is the old one or the handler's final state (disk_of_persists);
- a cluster step maps the step over the nodes (map_step_inv), and the
  network only grows, so ClusterInv holds after any actions;
- a node only moves forward (NodeLater): its disk extends (Extends is a
  preorder), what it sent grows, and each vote it sends later is for a term
  no older than its disk's, and in its disk's term only for the candidate
  its disk voted for (VoteLater, events_later). A later cluster is node by
  node later (Later);
- a leader of a term in a cluster and one of that term in the same or any
  later cluster each hold a majority of the ids, so some node is in both
  (quorum_meet). It voted for both in that term: through two granted
  messages, which its later self both sent and which agree by its NodeInv;
  as the earlier leader itself, whose later votes in that term go to it
  (VoteLater); or as the later leader, whose disk backs the vote it sent
  before (leaders_across). The same cluster twice is the classic statement
  (cluster_election_safety); a cluster and a later one is the statement
  across time (cluster_election_safety_history);
- every AppendEntries on the network is from a node elected in its term
  (ElectedIn: a majority of the ids each granted it a vote on the network, or
  is it), since only a Good leader sends one (node_step_sends, map_step_ae).
  Two such majorities meet at a voter whose sent votes agree, an
  AppendEntries counting as its sender's vote for itself
  (ae_senders_unique): one sender of AppendEntries per term
  (cluster_one_sender).
-/
/-! ### Lists, distinct votes and quorums -/

theorem node_inj {f : Node → Int32} :
    ∀ {L : List Node}, (L.map f).Nodup → ∀ {x y : Node}, x ∈ L → y ∈ L → f x = f y → x = y
  | [], _, _, _, hx, _, _ => by simp at hx
  | z :: zs, hnd, x, y, hx, hy, hf => by
    rw [List.map_cons, List.nodup_cons] at hnd
    obtain ⟨hz, hnd'⟩ := hnd
    rcases List.mem_cons.mp hx with hxz | hx' <;> rcases List.mem_cons.mp hy with hyz | hy'
    · rw [hxz, hyz]
    · subst hxz; exact absurd (hf ▸ List.mem_map_of_mem hy') hz
    · subst hyz; exact absurd (hf.symm ▸ List.mem_map_of_mem hx') hz
    · exact node_inj hnd' hx' hy' hf

theorem member_iff (xs : List Int32) (x : Int32) : member_q xs x = true ↔ x ∈ xs := by
  unfold member_q
  simp [List.length_pos_iff_exists_mem]

theorem dv_fold_mem (x : Int32) :
    ∀ (l acc : List Int32), x ∈ List.foldl add_vote_acc acc l ↔ x ∈ acc ∨ x ∈ l := by
  intro l
  induction l with
  | nil => intro acc; simp
  | cons y ys ih =>
    intro acc
    simp only [List.foldl]
    rw [ih]
    unfold add_vote_acc add_vote
    split
    · rename_i h
      have := (member_iff acc y).mp h
      constructor
      · rintro (h1 | h1)
        · exact Or.inl h1
        · exact Or.inr (List.mem_cons_of_mem _ h1)
      · rintro (h1 | h1)
        · exact Or.inl h1
        · rcases List.mem_cons.mp h1 with rfl | h1
          · exact Or.inl this
          · exact Or.inr h1
    · simp [or_assoc]

theorem dv_fold_nodup :
    ∀ (l acc : List Int32), acc.Nodup → (List.foldl add_vote_acc acc l).Nodup := by
  intro l
  induction l with
  | nil => intro acc h; exact h
  | cons y ys ih =>
    intro acc h
    simp only [List.foldl]
    apply ih
    unfold add_vote_acc add_vote
    split
    · exact h
    · rename_i hm
      have hy : y ∉ acc := fun hy => hm ((member_iff acc y).mpr hy)
      rw [List.nodup_append]
      refine ⟨h, (by simp), ?_⟩
      intro a ha b hb hab
      simp at hb
      subst hb; subst hab
      exact hy ha

theorem dv_fold_length :
    ∀ (l acc : List Int32), (List.foldl add_vote_acc acc l).length ≤ acc.length + l.length := by
  intro l
  induction l with
  | nil => intro acc; simp
  | cons y ys ih =>
    intro acc
    simp only [List.foldl, List.length_cons]
    have h := ih (add_vote_acc acc y)
    have : (add_vote_acc acc y).length ≤ acc.length + 1 := by
      unfold add_vote_acc add_vote; split <;> simp
    omega

theorem dv_fold_full :
    ∀ (l acc : List Int32), acc.Nodup →
      (List.foldl add_vote_acc acc l).length = acc.length + l.length → (acc ++ l).Nodup := by
  intro l
  induction l with
  | nil => intro acc h _; simpa using h
  | cons y ys ih =>
    intro acc hacc hlen
    simp only [List.foldl, List.length_cons] at hlen
    by_cases hm : member_q acc y = true
    · have hav : add_vote_acc acc y = acc := by simp [add_vote_acc, add_vote, hm]
      rw [hav] at hlen
      have := dv_fold_length ys acc
      omega
    · have hav : add_vote_acc acc y = acc ++ [y] := by simp [add_vote_acc, add_vote, hm]
      rw [hav] at hlen
      have hy : y ∉ acc := fun hy => hm ((member_iff acc y).mpr hy)
      have hacc' : (acc ++ [y]).Nodup := by
        rw [List.nodup_append]
        refine ⟨hacc, (by simp), ?_⟩
        intro a ha b hb hab
        simp at hb
        subst hb; subst hab
        exact hy ha
      have h := ih (acc ++ [y]) hacc' (by simp at hlen ⊢; omega)
      simpa using h

theorem dv_mem (l : List Int32) (x : Int32) : x ∈ distinct_votes l ↔ x ∈ l := by
  unfold distinct_votes; rw [dv_fold_mem]; simp

theorem dv_nodup (l : List Int32) : (distinct_votes l).Nodup := by
  unfold distinct_votes; exact dv_fold_nodup l [] List.nodup_nil

theorem ids_ok_spec (ids : List Int32) (h : ids_ok_q ids = true) : ids.Nodup ∧ (-1 : Int32) ∉ ids := by
  unfold ids_ok_q at h
  simp at h
  obtain ⟨h1, h2⟩ := h
  refine ⟨?_, fun hm => by rw [← member_iff] at hm; simp_all⟩
  have := dv_fold_full ids [] List.nodup_nil (by simpa [distinct_votes] using h1)
  simpa using this

/-- Two majorities of the same duplicate-free ids share a member. -/
theorem quorum_meet (ids a b : List Int32) (hids : ids.Nodup) (ha : a.Nodup) (hb : b.Nodup)
    (hsa : ∀ x ∈ a, x ∈ ids) (hsb : ∀ x ∈ b, x ∈ ids)
    (hqa : quorum ids ≤ a.length) (hqb : quorum ids ≤ b.length) : ∃ x ∈ a, x ∈ b := by
  apply Classical.byContradiction
  intro hno
  have hd : (a ++ b).Nodup := by
    rw [List.nodup_append]
    refine ⟨ha, hb, ?_⟩
    intro x hx y hy hxy
    subst hxy
    exact hno ⟨x, hx, hy⟩
  have hsub : (a ++ b) ⊆ ids := by
    intro x hx
    rcases List.mem_append.mp hx with hx | hx
    · exact hsa x hx
    · exact hsb x hx
  have hle := List.Nodup.length_le_of_subset hd hsub
  simp [quorum] at hqa hqb
  simp at hle
  omega

/-! ### The network and the cluster step -/

theorem network_fold (nodes : List Node) :
    ∀ acc : List Message, List.foldl (fun ms n => ms ++ n.sent) acc nodes =
      acc ++ nodes.flatMap (fun n => n.sent) := by
  induction nodes with
  | nil => intro acc; simp
  | cons n ns ih => intro acc; simp only [List.foldl]; rw [ih]; simp

theorem mem_network (nodes : List Node) (m : Message) :
    m ∈ network nodes ↔ ∃ n ∈ nodes, m ∈ n.sent := by
  unfold network
  rw [network_fold]
  simp

/-- ys is xs with each element related by R to its image. -/
inductive Steps (R : Node → Node → Prop) : List Node → List Node → Prop
  | nil : Steps R [] []
  | cons {x y : Node} {xs ys : List Node} : R x y → Steps R xs ys → Steps R (x :: xs) (y :: ys)

theorem steps_append {R : Node → Node → Prop} :
    ∀ {xs ys : List Node} {x y : Node}, Steps R xs ys → R x y → Steps R (xs ++ [x]) (ys ++ [y])
  | _, _, _, _, .nil, h => .cons h .nil
  | _, _, _, _, .cons h1 h2, h => .cons h1 (steps_append h2 h)

theorem steps_image {R : Node → Node → Prop} :
    ∀ {xs ys : List Node}, Steps R xs ys → ∀ y ∈ ys, ∃ x ∈ xs, R x y
  | _, _, .nil => by simp
  | _, _, .cons h1 h2 => by
    intro y hy
    rcases List.mem_cons.mp hy with rfl | hy
    · exact ⟨_, List.mem_cons_self .., h1⟩
    · obtain ⟨x, hx, hr⟩ := steps_image h2 y hy
      exact ⟨x, List.mem_cons_of_mem _ hx, hr⟩

theorem steps_preimage {R : Node → Node → Prop} :
    ∀ {xs ys : List Node}, Steps R xs ys → ∀ x ∈ xs, ∃ y ∈ ys, R x y
  | _, _, .nil => by simp
  | _, _, .cons h1 h2 => by
    intro x hx
    rcases List.mem_cons.mp hx with rfl | hx
    · exact ⟨_, List.mem_cons_self .., h1⟩
    · obtain ⟨y, hy, hr⟩ := steps_preimage h2 x hx
      exact ⟨y, List.mem_cons_of_mem _ hy, hr⟩

theorem steps_map {R : Node → Node → Prop} (f : Node → Int32) (hf : ∀ x y, R x y → f y = f x) :
    ∀ {xs ys : List Node}, Steps R xs ys → ys.map f = xs.map f
  | _, _, .nil => rfl
  | _, _, .cons h1 h2 => by simp [hf _ _ h1, steps_map f hf h2]

/-- A mapv over nodes whose step relates each node to its image. -/
theorem fold_steps (R : Node → Node → Prop) (g : List Node × JankState → Node → List Node × JankState)
    (hg : ∀ acc x, ∃ y, (g acc x).1 = acc.1 ++ [y] ∧ R x y) :
    ∀ (xs pre : List Node) (acc : List Node × JankState), Steps R pre acc.1 →
      Steps R (pre ++ xs) (List.foldl g acc xs).1 := by
  intro xs
  induction xs with
  | nil => intro pre acc h; simpa using h
  | cons x xs ih =>
    intro pre acc h
    obtain ⟨y, hy, hr⟩ := hg acc x
    have h' : Steps R (pre ++ [x]) (g acc x).1 := by rw [hy]; exact steps_append h hr
    have := ih (pre ++ [x]) (g acc x) h'
    simpa using this

/-! ### What a candidate's or leader's state says -/

/-- m is a vote that voter granted to cand for term t. -/
def Granted (m : Message) (t : Nat) (cand voter : Int32) : Prop :=
  m.type = JankKw.mk "request-vote-response" ∧ m.granted = true ∧ m.term = t ∧
    m.to = cand ∧ m.from_ = voter

/-- A candidate or leader voted for itself, a leader has a majority of votes,
and every vote it counts is its own or a granted vote on the network. -/
def Good (net : List Message) (s : RaftState) : Prop :=
  (Campaigning s → s.voted_for = s.id) ∧
  (s.role = JankKw.mk "leader" → majority_q s.peers s.votes = true) ∧
  (Campaigning s → ∀ v ∈ s.votes, v = s.id ∨ ∃ m ∈ net, Granted m s.current_term s.id v)

theorem good_mono {net net' : List Message} {s : RaftState} (h : Good net s)
    (hsub : ∀ m ∈ net, m ∈ net') : Good net' s := by
  refine ⟨h.1, h.2.1, ?_⟩
  intro hc v hv
  rcases h.2.2 hc v hv with h' | ⟨m, hm, hg⟩
  · exact Or.inl h'
  · exact Or.inr ⟨m, hsub m hm, hg⟩

theorem good_follower (net : List Message) (s : RaftState)
    (h : s.role = JankKw.mk "follower") : Good net s := by
  have hc : ¬ Campaigning s := by unfold Campaigning; rw [h]; simp
  have hl : ¬ s.role = JankKw.mk "leader" := by rw [h]; simp
  exact ⟨fun c => absurd c hc, fun c => absurd c hl, fun c => absurd c hc⟩

theorem good_congr {net : List Message} {s s' : RaftState} (h : Good net s)
    (h1 : s'.role = s.role) (h2 : s'.voted_for = s.voted_for) (h3 : s'.id = s.id)
    (h4 : s'.peers = s.peers) (h5 : s'.votes = s.votes) (h6 : s'.current_term = s.current_term) :
    Good net s' := by
  unfold Good Campaigning at *
  rw [h1, h2, h3, h4, h5, h6]
  exact h

/-! ### Each handler keeps Good -/

theorem good_start_election (net : List Message) (st : RaftState) :
    Good net (start_election st) := by
  unfold start_election become_candidate
  dsimp only
  split
  · rename_i hmaj
    refine ⟨fun _ => by simp [become_leader], fun _ => by simpa [become_leader] using hmaj, ?_⟩
    intro _ v hv
    left
    simpa [become_leader] using hv
  · refine ⟨fun _ => by simp, fun hl => by simp at hl, fun _ v hv => Or.inl (by simpa using hv)⟩

theorem good_rv (net : List Message) (st : RaftState) (msg : Message) (h : Good net st) :
    Good net (handle_request_vote st msg).state := by
  unfold handle_request_vote request_vote_state
  dsimp only
  split
  · exact good_follower _ _ (by simp)
  · unfold vote_advance_state vote_next_term
    by_cases hlt : st.current_term < msg.term
    · exact good_follower _ _ (by simp [hlt])
    · apply good_congr h <;> simp [hlt]

theorem good_vr (net : List Message) (st : RaftState) (msg : Message) (h : Good net st)
    (hm : msg ∈ net) (hto : msg.to = st.id)
    (ht : msg.type = JankKw.mk "request-vote-response") :
    Good net (handle_vote_response st msg) := by
  unfold handle_vote_response
  split
  · exact good_follower _ _ (by simp [step_down])
  · unfold vote_response_state
    split
    · rename_i hel
      unfold vote_response_eligible_q at hel
      simp at hel
      obtain ⟨hcand, hgr, hterm⟩ := hel
      have hv : st.voted_for = st.id := h.1 (Or.inl hcand)
      have hev : ∀ v ∈ add_vote st.votes msg.from_,
          v = st.id ∨ ∃ m ∈ net, Granted m st.current_term st.id v := by
        intro v hv'
        unfold add_vote at hv'
        split at hv'
        · exact h.2.2 (Or.inl hcand) v hv'
        · rcases List.mem_append.mp hv' with hv' | hv'
          · exact h.2.2 (Or.inl hcand) v hv'
          · simp at hv'
            subst hv'
            exact Or.inr ⟨msg, hm, ht, hgr, hterm, hto, rfl⟩
      dsimp only
      split
      · rename_i hmaj
        refine ⟨fun _ => by simp [become_leader, hv], fun _ => by simpa [become_leader] using hmaj, ?_⟩
        intro _ v hv'
        simp [become_leader] at hv' ⊢
        exact hev v hv'
      · refine ⟨fun _ => by simpa using hv, fun hl => by simp [hcand] at hl, ?_⟩
        intro _ v hv'
        simpa using hev v hv'
    · exact h

theorem good_ae (net : List Message) (st : RaftState) (msg : Message) (h : Good net st) :
    Good net (handle_append_entries st msg).state := by
  unfold handle_append_entries commit_clients apply_committed_clients append_entries_state
  dsimp only
  by_cases hlt : msg.term < st.current_term
  · simp only [hlt, if_true]
    apply good_congr h <;> simp
  · simp only [hlt, if_false]
    split <;> exact good_follower _ _ (by simp)

theorem good_advance (net : List Message) (st X : RaftState) (h : Good net st)
    (h1 : X.role = st.role) (h2 : X.voted_for = st.voted_for) (h3 : X.id = st.id)
    (h4 : X.peers = st.peers) (h5 : X.votes = st.votes) (h6 : X.current_term = st.current_term) :
    Good net (advance_commit X) := by
  obtain ⟨k1, k2, k3, k4⟩ := advance_commit_keeps X
  obtain ⟨k5, k6⟩ := advance_commit_fields X
  exact good_congr h (k5.trans h1) (k3.trans h2) (k1.trans h3) (k4.trans h4) (k6.trans h5)
    (k2.trans h6)

theorem good_ar (net : List Message) (st : RaftState) (msg : Message) (h : Good net st) :
    Good net (handle_append_response st msg) := by
  unfold handle_append_response append_response_state
  dsimp only
  by_cases hlt : st.current_term < msg.term
  · simp only [hlt, if_true]
    split
    · exact good_follower _ _ (by simp)
    · rename_i hc
      simp at hc
  · simp only [hlt, if_false]
    split <;> (try split) <;> (try split) <;>
      first
      | exact h
      | (apply good_advance net st _ h <;> simp)
      | (apply good_congr h <;> simp)

/-- A real handler keeps Good, given that a delivered message is on the
network and addressed to the node. -/
theorem act_good (S : JankState) (st : RaftState) (step : Step) (net : List Message)
    (h : Good net st)
    (hd : step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
      step.msg ∈ net ∧ step.msg.to = st.id) :
    Good net (act__state S st step false).1.state := by
  rw [act_state]
  by_cases hk : step.kind = JankKw.mk "elect"
  · simp only [hk, if_true]; exact good_start_election net st
  by_cases hs : step.kind = JankKw.mk "submit"
  · rw [if_neg hk, if_pos hs]
    by_cases hr : st.role = JankKw.mk "leader"
    · rw [if_pos hr]; apply good_congr h <;> simp [append_command]
    · rw [if_neg hr]; exact h
  · obtain ⟨hm, hto⟩ := hd hk hs
    simp only [hk, hs, if_false]
    by_cases h1 : step.msg.type = JankKw.mk "request-vote"
    · simp only [h1, if_true]; exact good_rv net st _ h
    · simp only [h1, if_false]
      by_cases h2 : step.msg.type = JankKw.mk "request-vote-response"
      · simp only [h2, if_true]; exact good_vr net st _ h hm hto h2
      · simp only [h2, if_false]
        by_cases h3 : step.msg.type = JankKw.mk "append-entries"
        · simp only [h3, if_true]; exact good_ae net st _ h
        · simp only [h3, if_false]
          by_cases h4 : step.msg.type = JankKw.mk "append-entries-response"
          · simp only [h4, if_true]; exact good_ar net st _ h
          · simp only [h4, if_false]; exact h

/-! ### One node's step inside the cluster -/

/-- Events that are ok keep the peers and the id; what they send is from the node. -/
theorem events_frame : ∀ (evs : List WorldEvent) (d : RaftState) (ms : List Message), EvOk d evs →
    (List.foldl disk_step d evs).peers = d.peers ∧ (List.foldl disk_step d evs).id = d.id ∧
    (∀ m ∈ List.foldl sent_step ms evs, m ∈ ms ∨ m.from_ = d.id)
  | [], _, _, _ => ⟨rfl, rfl, fun _ hm => Or.inl hm⟩
  | e :: es, d, ms, ⟨hp, hs, hrest⟩ => by
    simp only [List.foldl]
    obtain ⟨ih1, ih2, ih3⟩ := events_frame es (disk_step d e) (sent_step ms e) hrest
    have hstep : (disk_step d e).peers = d.peers ∧ (disk_step d e).id = d.id ∧
        ∀ m ∈ sent_step ms e, m ∈ ms ∨ m.from_ = d.id := by
      unfold disk_step sent_step
      by_cases hk : e.kind = JankKw.mk "persist"
      · have hns : ¬ e.kind = JankKw.mk "send" := by rw [hk]; simp
        rw [if_pos hk, if_neg hns]
        exact ⟨(hp hk).2.1, (hp hk).1, fun _ hm => Or.inl hm⟩
      · by_cases hk2 : e.kind = JankKw.mk "send"
        · rw [if_neg hk, if_pos hk2]
          refine ⟨rfl, rfl, fun m hm => ?_⟩
          rcases List.mem_append.mp hm with hm | hm
          · exact Or.inl hm
          · exact Or.inr (hs hk2 m hm).2.1
        · rw [if_neg hk, if_neg hk2]; exact ⟨rfl, rfl, fun _ hm => Or.inl hm⟩
    refine ⟨ih1.trans hstep.1, ih2.trans hstep.2.1, fun m hm => ?_⟩
    rcases ih3 m hm with h1 | h1
    · exact hstep.2.2 m h1
    · exact Or.inr (h1.trans hstep.2.1)

theorem sent_grows : ∀ (evs : List WorldEvent) (ms : List Message),
    ∀ m ∈ ms, m ∈ List.foldl sent_step ms evs
  | [], _, _, h => h
  | e :: es, ms, m, h => by
    simp only [List.foldl]
    apply sent_grows es
    unfold sent_step
    split
    · exact List.mem_append_left _ h
    · exact h

/-- A node in the cluster: crash-safe, its peers are the cluster's ids, what
it sent is from it, and its state is Good against the network. -/
def NodeOk (ids : List Int32) (net : List Message) (n : Node) : Prop :=
  NodeInv n ∧ n.disk.peers = ids ∧ (∀ m ∈ n.sent, m.from_ = n.disk.id) ∧ Good net n.disk

theorem node_ok_mono {ids : List Int32} {net net' : List Message} {n : Node}
    (h : NodeOk ids net n) (hsub : ∀ m ∈ net, m ∈ net') : NodeOk ids net' n :=
  ⟨h.1, h.2.1, h.2.2.1, good_mono h.2.2.2 hsub⟩

theorem node_step_ok (S : JankState) (n : Node) (step : Step) (ids : List Int32)
    (net : List Message) (hn : NodeOk ids net n)
    (hd : step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
      step.msg ∈ net ∧ step.msg.to = n.mem.id) :
    NodeOk ids net (node_step__state S n step false).1 ∧
    (node_step__state S n step false).1.mem.id = n.mem.id ∧
    (∀ m ∈ n.sent, m ∈ (node_step__state S n step false).1.sent) := by
  obtain ⟨hinv, hpeers, hfrom, hgood⟩ := hn
  have hy := node_step_inv S n step hinv
  obtain ⟨hmem, hid, _, hsv⟩ := hinv
  have hact := act_ok S n.mem step (hmem ▸ hid) (hmem ▸ hsv)
  have hg := act_good S n.mem step net (by rw [hmem]; exact hgood) hd
  unfold node_step__state at hy ⊢
  generalize act__state S n.mem step false = r at hact hg hy ⊢
  obtain ⟨h, S'⟩ := r
  obtain ⟨hok, hlast, hpo⟩ := hact
  dsimp only at hok hlast hpo hg hy ⊢
  rw [hmem] at hok hlast
  by_cases hc : step.crash = true
  · simp only [hc, ↓reduceIte] at hy ⊢
    obtain ⟨fp, fi, fs⟩ := events_frame _ n.disk n.sent (evok_take _ _ step.cut hok)
    refine ⟨⟨hy, by rw [fp, hpeers], ?_, ?_⟩, by rw [fi, hmem], sent_grows _ _⟩
    · intro m hm
      rw [fi]
      rcases fs m hm with h1 | h1
      · exact hfrom m h1
      · exact h1
    · rcases disk_of_persists h.state _ n.disk (persists_take _ _ step.cut hpo) with h1 | h1
      · rw [h1]; exact hgood
      · rw [h1]; exact hg
  · simp only [hc, Bool.false_eq_true, ↓reduceIte] at hy ⊢
    obtain ⟨fp, fi, fs⟩ := events_frame _ n.disk n.sent hok
    refine ⟨⟨hy, by rw [fp, hpeers], ?_, by rw [hlast]; exact hg⟩, ?_, sent_grows _ _⟩
    · intro m hm
      rw [fi]
      rcases fs m hm with h1 | h1
      · exact hfrom m h1
      · exact h1
    · rw [← hlast, fi, hmem]

/-! ### The cluster -/

/-- The nodes are the ids, in order, and each is ok against the network. -/
def ClusterInv (ids : List Int32) (nodes : List Node) : Prop :=
  nodes.map (fun n => n.mem.id) = ids ∧ ∀ n ∈ nodes, NodeOk ids (network nodes) n

/-- In a cluster step a node stays, or it is the target and takes the step. -/
def TargetStep (target : Int32) (step : Step) (x y : Node) : Prop :=
  y = x ∨ (x.mem.id = target ∧ ∃ S, y = (node_step__state S x step false).1)

theorem steps_map_mem {R : Node → Node → Prop} (f : Node → Int32) :
    ∀ {xs ys : List Node}, Steps R xs ys → (∀ x ∈ xs, ∀ y, R x y → f y = f x) →
      ys.map f = xs.map f
  | _, _, .nil, _ => rfl
  | _, _, .cons h1 h2, hf => by
    simp only [List.map_cons]
    rw [hf _ (List.mem_cons_self ..) _ h1,
      steps_map_mem f h2 (fun x hx y hr => hf x (List.mem_cons_of_mem _ hx) y hr)]

theorem map_step_inv (S : JankState) (ids : List Int32) (nodes : List Node) (target : Int32)
    (step : Step) (g : List Node × JankState → Node → List Node × JankState)
    (hg : ∀ acc x, (g acc x).1 = acc.1 ++ [(step_node__state acc.2 x target step false).1])
    (h : ClusterInv ids nodes)
    (hd : step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
      step.msg ∈ network nodes ∧ step.msg.to = target) :
    ClusterInv ids (List.foldl g ([], S) nodes).1 := by
  obtain ⟨hids, hok⟩ := h
  have hsteps : Steps (TargetStep target step) nodes (List.foldl g ([], S) nodes).1 := by
    have := fold_steps (TargetStep target step) g (fun acc x => ⟨_, hg acc x, by
      unfold step_node__state
      split
      · rename_i ht; exact Or.inr ⟨ht, acc.2, rfl⟩
      · exact Or.inl rfl⟩) nodes [] ([], S) .nil
    simpa using this
  generalize (List.foldl g ([], S) nodes).1 = ys at hsteps ⊢
  have hR : ∀ x ∈ nodes, ∀ y, TargetStep target step x y →
      NodeOk ids (network nodes) y ∧ y.mem.id = x.mem.id ∧ ∀ m ∈ x.sent, m ∈ y.sent := by
    intro x hx y hr
    rcases hr with rfl | ⟨ht, S', rfl⟩
    · exact ⟨hok _ hx, rfl, fun _ hm => hm⟩
    · exact node_step_ok S' x step ids (network nodes) (hok x hx)
        (fun hk hs => ⟨(hd hk hs).1, (hd hk hs).2.trans ht.symm⟩)
  have hnet : ∀ m ∈ network nodes, m ∈ network ys := by
    intro m hm
    obtain ⟨x, hx, hmx⟩ := (mem_network nodes m).mp hm
    obtain ⟨y, hy, hr⟩ := steps_preimage hsteps x hx
    exact (mem_network ys m).mpr ⟨y, hy, (hR x hx y hr).2.2 m hmx⟩
  refine ⟨?_, ?_⟩
  · rw [steps_map_mem _ hsteps (fun x hx y hr => (hR x hx y hr).2.1)]; exact hids
  · intro y hy
    obtain ⟨x, hx, hr⟩ := steps_image hsteps y hy
    exact node_ok_mono (hR x hx y hr).1 hnet

theorem cluster_step_inv (S : JankState) (ids : List Int32) (nodes : List Node) (a : Action)
    (h : ClusterInv ids nodes) : ClusterInv ids (cluster_step__state S nodes a false).1 := by
  unfold cluster_step__state
  split
  · dsimp only
    split
    · rename_i hlt
      refine map_step_inv S ids nodes ((network nodes).getD a.pick default).to
        (Step.mk (JankKw.mk "deliver") ((network nodes).getD a.pick default) a.crash a.cut 0) _
        (fun _ _ => rfl) h ?_
      intro _ _
      refine ⟨?_, rfl⟩
      rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hlt]
      exact List.getElem_mem hlt
    · exact h
  · -- a timer or a client: the step is :elect or :submit, never a delivery
    refine map_step_inv S ids nodes a.node _ _ (fun _ _ => rfl) h ?_
    intro hk hs
    by_cases hc : a.kind = JankKw.mk "submit" <;> simp [hc] at hk hs

theorem boot_inv (ids : List Int32) (hneg : (-1 : Int32) ∉ ids) : ClusterInv ids (boot ids) := by
  unfold boot
  refine ⟨by simp [new_state, Function.comp_def], ?_⟩
  intro n hn
  simp only [List.mem_map] at hn
  obtain ⟨id, hid, rfl⟩ := hn
  refine ⟨⟨rfl, ?_, by simp [Inv], sv_follower _ (by simp [new_state])⟩, by simp [new_state], by simp,
    good_follower _ _ (by simp [new_state])⟩
  simp only [new_state]
  intro h
  exact hneg (h ▸ hid)

theorem vote_of_granted {m : Message} {t : Nat} {c v : Int32} (h : Granted m t c v) :
    (vote_of m).some = true ∧ (vote_of m).term = t ∧ (vote_of m).candidate = c := by
  obtain ⟨h1, h2, h3, h4, _⟩ := h
  simp [vote_of, h1, h2, h3, h4]

theorem sender_of {ids : List Int32} {nodes : List Node} {m : Message} (hm : m ∈ network nodes)
    (hok : ∀ n ∈ nodes, NodeOk ids (network nodes) n) :
    ∃ c ∈ nodes, m ∈ c.sent ∧ c.mem.id = m.from_ := by
  obtain ⟨c, hc, hmc⟩ := (mem_network nodes m).mp hm
  exact ⟨c, hc, hmc, by rw [(hok c hc).1.1, (hok c hc).2.2.1 m hmc]⟩

/-! ### Across time: a node only moves forward -/

theorem extends_refl (d : RaftState) : Extends d d :=
  ⟨rfl, rfl, Or.inr ⟨rfl, Or.inr rfl⟩⟩

theorem extends_trans {d s u : RaftState} (h1 : Extends d s) (h2 : Extends s u) : Extends d u := by
  obtain ⟨i1, p1, t1⟩ := h1
  obtain ⟨i2, p2, t2⟩ := h2
  refine ⟨i2.trans i1, p2.trans p1, ?_⟩
  rcases t1 with t1 | ⟨t1, v1⟩ <;> rcases t2 with t2 | ⟨t2, v2⟩
  · exact Or.inl (by omega)
  · exact Or.inl (by omega)
  · exact Or.inl (by omega)
  · refine Or.inr ⟨t1.trans t2, ?_⟩
    rcases v1 with v1 | v1
    · exact Or.inl v1
    · rcases v2 with v2 | v2
      · exact Or.inl (v1.symm.trans v2)
      · exact Or.inr (v2.trans v1)

/-- A vote m cast at a disk that extends d: not for an older term than d's,
and in d's term only for d's candidate (if d had voted). -/
def VoteLater (d : RaftState) (m : Message) : Prop :=
  (vote_of m).some = true → d.current_term ≤ (vote_of m).term ∧
    ((vote_of m).term = d.current_term → d.voted_for = -1 ∨ (vote_of m).candidate = d.voted_for)

theorem votelater_of_voteat {d d' : RaftState} {m : Message} (he : Extends d d')
    (h : VoteAt d' m) : VoteLater d m := by
  intro hs
  obtain ⟨ht, hv, _⟩ := h hs
  obtain ⟨_, _, hlt | ⟨heq, hvf⟩⟩ := he
  · exact ⟨by omega, fun h' => by omega⟩
  · refine ⟨by omega, fun _ => ?_⟩
    rcases hvf with hvf | hvf
    · exact Or.inl hvf
    · exact Or.inr (hv.symm.trans hvf)

theorem votelater_trans {d d' : RaftState} {m : Message} (he : Extends d d')
    (h : VoteLater d' m) : VoteLater d m := by
  intro hs
  obtain ⟨hle, hv⟩ := h hs
  obtain ⟨_, _, hlt | ⟨heq, hvf⟩⟩ := he
  · exact ⟨by omega, fun h' => by omega⟩
  · refine ⟨by omega, fun h' => ?_⟩
    rcases hvf with hvf | hvf
    · exact Or.inl hvf
    · rcases hv (by omega) with h1 | h1
      · by_cases hd : d.voted_for = -1
        · exact Or.inl hd
        · exact absurd (hvf ▸ h1) hd
      · exact Or.inr (h1.trans hvf)

/-- Events that are ok: the disk only extends, and every new message's vote
is later than the disk's. -/
theorem events_later : ∀ (evs : List WorldEvent) (d : RaftState) (ms : List Message), EvOk d evs →
    Extends d (List.foldl disk_step d evs) ∧
    ∀ m ∈ List.foldl sent_step ms evs, m ∈ ms ∨ VoteLater d m
  | [], d, _, _ => ⟨extends_refl d, fun _ hm => Or.inl hm⟩
  | e :: es, d, ms, ⟨hp, hs, hrest⟩ => by
    simp only [List.foldl]
    obtain ⟨ih1, ih2⟩ := events_later es (disk_step d e) (sent_step ms e) hrest
    have hstep : Extends d (disk_step d e) ∧
        ∀ m ∈ sent_step ms e, m ∈ ms ∨ VoteLater d m := by
      unfold disk_step sent_step
      by_cases hk : e.kind = JankKw.mk "persist"
      · have hns : ¬ e.kind = JankKw.mk "send" := by rw [hk]; simp
        rw [if_pos hk, if_neg hns]
        exact ⟨hp hk, fun _ hm => Or.inl hm⟩
      · by_cases hk2 : e.kind = JankKw.mk "send"
        · rw [if_neg hk, if_pos hk2]
          refine ⟨extends_refl d, fun m hm => ?_⟩
          rcases List.mem_append.mp hm with hm | hm
          · exact Or.inl hm
          · exact Or.inr (votelater_of_voteat (extends_refl d) (hs hk2 m hm).1)
        · rw [if_neg hk, if_neg hk2]; exact ⟨extends_refl d, fun _ hm => Or.inl hm⟩
    refine ⟨extends_trans hstep.1 ih1, fun m hm => ?_⟩
    rcases ih2 m hm with h1 | h1
    · exact hstep.2 m h1
    · exact Or.inr (votelater_trans hstep.1 h1)

/-- y is x later: the same node, its disk extended, what it sent grown, and
every vote it sent since is later than x's disk. -/
def NodeLater (x y : Node) : Prop :=
  y.mem.id = x.mem.id ∧ Extends x.disk y.disk ∧ (∀ m ∈ x.sent, m ∈ y.sent) ∧
    ∀ m ∈ y.sent, m ∈ x.sent ∨ VoteLater x.disk m

theorem node_later_refl (x : Node) : NodeLater x x :=
  ⟨rfl, extends_refl _, fun _ h => h, fun _ h => Or.inl h⟩

theorem node_later_trans {x y z : Node} (h1 : NodeLater x y) (h2 : NodeLater y z) :
    NodeLater x z := by
  refine ⟨h2.1.trans h1.1, extends_trans h1.2.1 h2.2.1, fun m hm => h2.2.2.1 m (h1.2.2.1 m hm), ?_⟩
  intro m hm
  rcases h2.2.2.2 m hm with h | h
  · exact h1.2.2.2 m h
  · exact Or.inr (votelater_trans h1.2.1 h)

theorem node_step_later (S : JankState) (n : Node) (step : Step) (hn : NodeInv n) :
    NodeLater n (node_step__state S n step false).1 := by
  obtain ⟨hmem, hid, _, hsv⟩ := hn
  have hact := act_ok S n.mem step (hmem ▸ hid) (hmem ▸ hsv)
  rw [hmem] at hact
  unfold node_step__state
  rw [hmem]
  generalize act__state S n.disk step false = r at hact ⊢
  obtain ⟨h, S'⟩ := r
  obtain ⟨hok, hlast, _⟩ := hact
  dsimp only at hok hlast ⊢
  by_cases hc : step.crash = true
  · simp only [hc, ↓reduceIte]
    have hok' := evok_take _ _ step.cut hok
    obtain ⟨he, hs⟩ := events_later _ n.disk n.sent hok'
    exact ⟨by rw [he.1, hmem], he, sent_grows _ _, hs⟩
  · simp only [hc, Bool.false_eq_true, ↓reduceIte]
    obtain ⟨he, hs⟩ := events_later _ n.disk n.sent hok
    exact ⟨by rw [← hlast, he.1, hmem], he, sent_grows _ _, hs⟩

/-- ys is xs later: node by node. -/
def Later (xs ys : List Node) : Prop := Steps NodeLater xs ys

theorem later_refl : ∀ (xs : List Node), Later xs xs
  | [] => .nil
  | x :: xs => .cons (node_later_refl x) (later_refl xs)

theorem later_trans : ∀ {xs ys zs : List Node}, Later xs ys → Later ys zs → Later xs zs
  | _, _, _, .nil, .nil => .nil
  | _, _, _, .cons h1 h2, .cons h3 h4 => .cons (node_later_trans h1 h3) (later_trans h2 h4)

theorem steps_weaken {R R' : Node → Node → Prop} :
    ∀ {xs ys : List Node}, Steps R xs ys → (∀ x ∈ xs, ∀ y, R x y → R' x y) → Steps R' xs ys
  | _, _, .nil, _ => .nil
  | _, _, .cons h1 h2, hf =>
    .cons (hf _ (List.mem_cons_self ..) _ h1)
      (steps_weaken h2 (fun x hx y hr => hf x (List.mem_cons_of_mem _ hx) y hr))

theorem map_step_later (S : JankState) (ids : List Int32) (nodes : List Node) (target : Int32)
    (step : Step) (g : List Node × JankState → Node → List Node × JankState)
    (hg : ∀ acc x, (g acc x).1 = acc.1 ++ [(step_node__state acc.2 x target step false).1])
    (h : ClusterInv ids nodes) : Later nodes (List.foldl g ([], S) nodes).1 := by
  have hsteps : Steps (TargetStep target step) nodes (List.foldl g ([], S) nodes).1 := by
    have := fold_steps (TargetStep target step) g (fun acc x => ⟨_, hg acc x, by
      unfold step_node__state
      split
      · rename_i ht; exact Or.inr ⟨ht, acc.2, rfl⟩
      · exact Or.inl rfl⟩) nodes [] ([], S) .nil
    simpa using this
  apply steps_weaken hsteps
  intro x hx y hr
  rcases hr with hy | ⟨_, S', hy⟩ <;> rw [hy]
  · exact node_later_refl x
  · exact node_step_later S' x step (h.2 x hx).1

theorem cluster_step_later (S : JankState) (ids : List Int32) (nodes : List Node) (a : Action)
    (h : ClusterInv ids nodes) : Later nodes (cluster_step__state S nodes a false).1 := by
  unfold cluster_step__state
  split
  · dsimp only
    split
    · exact map_step_later S ids nodes _ _ _ (fun _ _ => rfl) h
    · exact later_refl nodes
  · exact map_step_later S ids nodes a.node _ _ (fun _ _ => rfl) h

/-- A cluster after any actions from a reachable one: reachable, and later. -/
theorem fold_later (ids : List Int32) (f : List Node × JankState → Action → List Node × JankState)
    (hf : ∀ acc a, ClusterInv ids acc.1 → ClusterInv ids (f acc a).1 ∧ Later acc.1 (f acc a).1) :
    ∀ (xs : List Action) (acc : List Node × JankState), ClusterInv ids acc.1 →
      ClusterInv ids (List.foldl f acc xs).1 ∧ Later acc.1 (List.foldl f acc xs).1
  | [], acc, h => ⟨h, later_refl _⟩
  | x :: xs, acc, h => by
    obtain ⟨h1, l1⟩ := hf acc x h
    obtain ⟨h2, l2⟩ := fold_later ids f hf xs (f acc x) h1
    exact ⟨h2, later_trans l1 l2⟩


/-- Election Safety across time: a leader of a term in a reachable cluster
and a leader of that term in any later cluster are one node. -/
theorem leaders_across (ids : List Int32) (X Y : List Node) (hnd : ids.Nodup)
    (hX : ClusterInv ids X) (hY : ClusterInv ids Y) (hXY : Later X Y) (a b : Node)
    (ha : a ∈ X) (hb : b ∈ Y)
    (hla : a.mem.role = JankKw.mk "leader") (hlb : b.mem.role = JankKw.mk "leader")
    (ht : a.mem.current_term = b.mem.current_term) : a.mem.id = b.mem.id := by
  have hinjY : ∀ x ∈ Y, ∀ y ∈ Y, x.mem.id = y.mem.id → x = y := by
    intro x hx y hy hxy
    exact node_inj (f := fun n => n.mem.id) (by rw [hY.1]; exact hnd) hx hy hxy
  have hmemids : ∀ Z, ClusterInv ids Z → ∀ x ∈ Z, x.mem.id ∈ ids :=
    fun Z hZ x hx => hZ.1 ▸ List.mem_map_of_mem hx
  have hvotes : ∀ Z, ClusterInv ids Z → ∀ x ∈ Z, Campaigning x.disk →
      ∀ v ∈ x.disk.votes, v ∈ ids := by
    intro Z hZ x hx hc v hv
    rcases (hZ.2 x hx).2.2.2.2.2 hc v hv with h1 | ⟨m, hm, hgr⟩
    · rw [h1, ← (hZ.2 x hx).1.1]; exact hmemids Z hZ x hx
    · obtain ⟨c, hc', _, hcid⟩ := sender_of hm hZ.2
      rw [← hgr.2.2.2.2, ← hcid]; exact hmemids Z hZ c hc'
  -- the later self of a node of X that sent m
  have hlater : ∀ c ∈ X, ∃ c' ∈ Y, NodeLater c c' := fun c hc => by
    obtain ⟨c', hc', hr⟩ := steps_preimage hXY c hc
    exact ⟨c', hc', hr⟩
  obtain ⟨⟨hma, hida, hinva, _⟩, hpa, _, hga⟩ := hX.2 a ha
  obtain ⟨⟨hmb, _, hinvb, _⟩, hpb, _, hgb⟩ := hY.2 b hb
  rw [hma] at hla ht ⊢
  rw [hmb] at hlb ht ⊢
  have hca : Campaigning a.disk := Or.inr hla
  have hcb : Campaigning b.disk := Or.inr hlb
  have hqa := hga.2.1 hla
  have hqb := hgb.2.1 hlb
  rw [hpa] at hqa
  rw [hpb] at hqb
  unfold majority_q at hqa hqb
  simp only [decide_eq_true_eq] at hqa hqb
  obtain ⟨v, hva, hvb⟩ := quorum_meet ids _ _ hnd (dv_nodup _) (dv_nodup _)
    (fun x hx => hvotes X hX a ha hca x ((dv_mem _ _).mp hx))
    (fun x hx => hvotes Y hY b hb hcb x ((dv_mem _ _).mp hx)) hqa hqb
  rw [dv_mem] at hva hvb
  rcases hga.2.2 hca v hva with hva' | ⟨m1, hm1, hg1⟩ <;>
    rcases hgb.2.2 hcb v hvb with hvb' | ⟨m2, hm2, hg2⟩
  · rw [← hva', hvb']
  · -- a granted b its vote in a's term: before (a's disk backs it) or since
    -- (later than a's disk, which voted for a)
    obtain ⟨a', ha', hr⟩ := hlater a ha
    obtain ⟨c, hc, hmc, hcid⟩ := sender_of hm2 hY.2
    have hca' : c = a' := hinjY c hc a' ha'
      (by rw [hcid, hg2.2.2.2.2, hva', hr.1, hma])
    rw [hca'] at hmc
    obtain ⟨hs, htm, hcd⟩ := vote_of_granted hg2
    rcases hr.2.2.2 m2 hmc with hmc | hmc
    · have hvf := (hinva.2 m2 hmc hs).2.1 (by rw [htm, ht])
      rw [hcd] at hvf
      rw [← hvf, hga.1 hca]
    · rcases (hmc hs).2 (by rw [htm, ht]) with h1 | h1
      · rw [hga.1 hca] at h1; exact absurd h1 hida
      · rw [hcd, hga.1 hca] at h1; exact h1.symm
  · -- b granted a its vote, before; b's disk backs it
    obtain ⟨c, hc, hmc, hcid⟩ := sender_of hm1 hX.2
    obtain ⟨c', hc', hr⟩ := hlater c hc
    have hcb' : c' = b := hinjY c' hc' b hb
      (by rw [hr.1, hcid, hg1.2.2.2.2, hvb', hmb])
    have hmb' : m1 ∈ b.sent := hcb' ▸ hr.2.2.1 m1 hmc
    obtain ⟨hs, htm, hcd⟩ := vote_of_granted hg1
    have hvf := (hinvb.2 m1 hmb' hs).2.1 (by rw [htm, ht])
    rw [hcd] at hvf
    rw [← hvf, hgb.1 hcb]
  · -- v granted both: its later self sent both, and they agree
    obtain ⟨c1, hc1, hmc1, hcid1⟩ := sender_of hm1 hX.2
    obtain ⟨c1', hc1', hr⟩ := hlater c1 hc1
    obtain ⟨c2, hc2, hmc2, hcid2⟩ := sender_of hm2 hY.2
    have hc12 : c1' = c2 := hinjY c1' hc1' c2 hc2
      (by rw [hr.1, hcid1, hcid2, hg1.2.2.2.2, hg2.2.2.2.2])
    have hmc1' : m1 ∈ c2.sent := hc12 ▸ hr.2.2.1 m1 hmc1
    have hag := (hY.2 c2 hc2).1.2.2.1.1 m1 hmc1' m2 hmc2
    rw [votes_agree_iff] at hag
    obtain ⟨hs1, ht1, hd1⟩ := vote_of_granted hg1
    obtain ⟨hs2, ht2, hd2⟩ := vote_of_granted hg2
    have := hag hs1 hs2 (by rw [ht1, ht2, ht])
    rw [hd1, hd2] at this
    exact this

theorem leaders_agree_across_of (ids : List Int32) (X Y : List Node) (hnd : ids.Nodup)
    (hX : ClusterInv ids X) (hY : ClusterInv ids Y) (hXY : Later X Y) :
    leaders_agree_across_q X Y = true := by
  unfold leaders_agree_across_q
  apply foldl_true
  intro a ha
  dsimp only
  rw [if_pos rfl]
  apply foldl_true
  intro b hb
  have key := leaders_across ids X Y hnd hX hY hXY a b ha hb
  simp only [leader_q] at *
  by_cases h1 : a.mem.role = JankKw.mk "leader" <;> by_cases h2 : b.mem.role = JankKw.mk "leader" <;>
    by_cases h3 : a.mem.current_term = b.mem.current_term <;> simp [h1, h2, h3]
  exact key h1 h2 h3

theorem run_from_later (S : JankState) (ids : List Int32) (nodes : List Node) (more : List Action)
    (h : ClusterInv ids nodes) :
    ClusterInv ids (run_from__state S nodes more false).1 ∧
    Later nodes (run_from__state S nodes more false).1 := by
  unfold run_from__state
  exact fold_later ids _ (fun acc a h =>
    ⟨cluster_step_inv acc.2 ids acc.1 a h, cluster_step_later acc.2 ids acc.1 a h⟩) more _ h

theorem run_cluster_inv (S : JankState) (ids : List Int32) (actions : List Action)
    (hneg : (-1 : Int32) ∉ ids) : ClusterInv ids (run_cluster__state S ids actions false).1 := by
  unfold run_cluster__state
  exact (run_from_later S ids (boot ids) actions (boot_inv ids hneg)).1

/-- Election Safety for the real raft.server: in a cluster of distinct, real
ids, through any deliveries (loss, duplication, reordering), election
timeouts and crashes, two leaders of one term are one node. -/
theorem cluster_election_safety (S : JankState) (ids : List Int32) (actions : List Action)
    (hok : ids_ok_q ids = true) :
    leaders_agree_q (run_cluster__state S ids actions false).1 = true := by
  obtain ⟨hnd, hneg⟩ := ids_ok_spec ids hok
  have h := run_cluster_inv S ids actions hneg
  unfold leaders_agree_q
  exact leaders_agree_across_of ids _ _ hnd h h (later_refl _)

/-- Across time: a leader of a term after any actions and a leader of that
term after any more actions are one node. -/
theorem cluster_election_safety_history (S : JankState) (ids : List Int32)
    (actions more : List Action) (hok : ids_ok_q ids = true) :
    (leaders_agree_later_q__state S ids actions more false).1 = true := by
  obtain ⟨hnd, hneg⟩ := ids_ok_spec ids hok
  have hnow := run_cluster_inv S ids actions hneg
  unfold leaders_agree_later_q__state
  generalize run_cluster__state S ids actions false = r at hnow ⊢
  obtain ⟨now, S1⟩ := r
  have hlater := run_from_later S1 ids now more hnow
  dsimp only at hnow ⊢
  generalize run_from__state S1 now more false = r2 at hlater ⊢
  obtain ⟨y, S2⟩ := r2
  exact leaders_agree_across_of ids now y hnd hnow hlater.1 hlater.2

/-! ### One sender of AppendEntries per term -/

/-- c holds a majority of the ids in term t: each voter is c, or granted c a
vote on the network. -/
def ElectedIn (net : List Message) (ids : List Int32) (c : Int32) (t : Nat) : Prop :=
  ∃ V : List Int32, V.Nodup ∧ (∀ v ∈ V, v ∈ ids) ∧ quorum ids ≤ V.length ∧
    ∀ v ∈ V, v = c ∨ ∃ m ∈ net, Granted m t c v

theorem elected_mono {net net' : List Message} {ids : List Int32} {c : Int32} {t : Nat}
    (h : ElectedIn net ids c t) (hsub : ∀ m ∈ net, m ∈ net') : ElectedIn net' ids c t := by
  obtain ⟨V, h1, h2, h3, h4⟩ := h
  refine ⟨V, h1, h2, h3, fun v hv => ?_⟩
  rcases h4 v hv with h | ⟨m, hm, hg⟩
  · exact Or.inl h
  · exact Or.inr ⟨m, hsub m hm, hg⟩

/-- Every AppendEntries on the network is from a node elected in its term. -/
def AEInv (ids : List Int32) (nodes : List Node) : Prop :=
  ∀ m ∈ network nodes, m.type = JankKw.mk "append-entries" →
    ElectedIn (network nodes) ids m.from_ m.term

/-- A Good leader of the cluster is elected in its term. -/
theorem elected_of_leader (ids : List Int32) (nodes : List Node) (hinv : ClusterInv ids nodes)
    (d : RaftState) (hg : Good (network nodes) d) (hl : d.role = JankKw.mk "leader")
    (hp : d.peers = ids) (hid : d.id ∈ ids) :
    ElectedIn (network nodes) ids d.id d.current_term := by
  have hc : Campaigning d := Or.inr hl
  have hq := hg.2.1 hl
  rw [hp] at hq
  unfold majority_q at hq
  simp only [decide_eq_true_eq] at hq
  refine ⟨distinct_votes d.votes, dv_nodup _, ?_, hq, ?_⟩
  · intro v hv
    rw [dv_mem] at hv
    rcases hg.2.2 hc v hv with h1 | ⟨m, hm, hgr⟩
    · rw [h1]; exact hid
    · obtain ⟨c, hc', _, hcid⟩ := sender_of hm hinv.2
      rw [← hgr.2.2.2.2, ← hcid]
      exact hinv.1 ▸ List.mem_map_of_mem hc'
  · intro v hv
    rw [dv_mem] at hv
    exact hg.2.2 hc v hv

/-- What events send is old, or ok at the disk before them or at the one
state they persist. -/
theorem events_sendok (s : RaftState) : ∀ (evs : List WorldEvent) (d : RaftState)
    (ms : List Message), EvOk d evs → PersistsOnly s evs →
    ∀ m ∈ List.foldl sent_step ms evs, m ∈ ms ∨ SendOk d m ∨ SendOk s m
  | [], _, _, _, _ => fun _ hm => Or.inl hm
  | e :: es, d, ms, ⟨hp, hs, hrest⟩, hpo => by
    intro m hm
    simp only [List.foldl] at hm
    have hpo' : PersistsOnly s es := fun x hx => hpo x (List.mem_cons_of_mem _ hx)
    by_cases hk : e.kind = JankKw.mk "persist"
    · have hd : disk_step d e = s := by
        unfold disk_step; rw [if_pos hk]; exact hpo e (List.mem_cons_self ..) hk
      have hns : ¬ e.kind = JankKw.mk "send" := by rw [hk]; simp
      have hsent : sent_step ms e = ms := by unfold sent_step; rw [if_neg hns]
      rw [hd] at hrest
      rw [hsent] at hm
      rcases events_sendok s es s ms hrest hpo' m hm with h | h | h
      · exact Or.inl h
      · exact Or.inr (Or.inr h)
      · exact Or.inr (Or.inr h)
    · have hd : disk_step d e = d := by unfold disk_step; rw [if_neg hk]
      rw [hd] at hrest
      rcases events_sendok s es d (sent_step ms e) hrest hpo' m hm with h | h | h
      · unfold sent_step at h
        split at h
        · rename_i hk2
          rcases List.mem_append.mp h with h | h
          · exact Or.inl h
          · exact Or.inr (Or.inl (hs hk2 m h))
        · exact Or.inl h
      · exact Or.inr (Or.inl h)
      · exact Or.inr (Or.inr h)

/-- What a real node step sends is old, or ok at a Good state of the node
with the cluster's peers and the node's id. -/
theorem node_step_sends (S : JankState) (n : Node) (step : Step) (ids : List Int32)
    (net : List Message) (hn : NodeOk ids net n)
    (hd : step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
      step.msg ∈ net ∧ step.msg.to = n.mem.id) :
    ∀ m ∈ (node_step__state S n step false).1.sent, m ∈ n.sent ∨
      ∃ d, Good net d ∧ d.peers = ids ∧ d.id = n.mem.id ∧ SendOk d m := by
  obtain ⟨hinv, hpeers, _, hgood⟩ := hn
  obtain ⟨hmem, hid, _, hsv⟩ := hinv
  have hact := act_ok S n.mem step (hmem ▸ hid) (hmem ▸ hsv)
  have hg := act_good S n.mem step net (by rw [hmem]; exact hgood) hd
  unfold node_step__state
  generalize act__state S n.mem step false = r at hact hg ⊢
  obtain ⟨h, S'⟩ := r
  obtain ⟨hok, hlast, hpo⟩ := hact
  dsimp only at hok hlast hpo hg ⊢
  rw [hmem] at hok hlast
  obtain ⟨fp, fi, _⟩ := events_frame _ n.disk n.sent hok
  rw [hlast] at fp fi
  have hcases : ∀ evs, EvOk n.disk evs → PersistsOnly h.state evs →
      ∀ m ∈ List.foldl sent_step n.sent evs, m ∈ n.sent ∨
        ∃ d, Good net d ∧ d.peers = ids ∧ d.id = n.mem.id ∧ SendOk d m := by
    intro evs he hp m hm
    rcases events_sendok h.state evs n.disk n.sent he hp m hm with h1 | h1 | h1
    · exact Or.inl h1
    · exact Or.inr ⟨n.disk, hgood, hpeers, by rw [hmem], h1⟩
    · exact Or.inr ⟨h.state, hg, fp.trans hpeers, fi.trans (by rw [hmem]), h1⟩
  by_cases hc : step.crash = true
  · simp only [hc, ↓reduceIte]
    exact hcases _ (evok_take _ _ step.cut hok) (persists_take _ _ step.cut hpo)
  · simp only [hc, Bool.false_eq_true, ↓reduceIte]
    exact hcases _ hok hpo

theorem vote_of_ae {m : Message} (h : m.type = JankKw.mk "append-entries") :
    (vote_of m).some = true ∧ (vote_of m).term = m.term ∧ (vote_of m).candidate = m.from_ := by
  simp [vote_of, h]

theorem map_step_ae (S : JankState) (ids : List Int32) (nodes : List Node) (target : Int32)
    (step : Step) (g : List Node × JankState → Node → List Node × JankState)
    (hg : ∀ acc x, (g acc x).1 = acc.1 ++ [(step_node__state acc.2 x target step false).1])
    (h : ClusterInv ids nodes) (ha : AEInv ids nodes)
    (hd : step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
      step.msg ∈ network nodes ∧ step.msg.to = target) :
    AEInv ids (List.foldl g ([], S) nodes).1 := by
  have hsteps : Steps (TargetStep target step) nodes (List.foldl g ([], S) nodes).1 := by
    have := fold_steps (TargetStep target step) g (fun acc x => ⟨_, hg acc x, by
      unfold step_node__state
      split
      · rename_i ht; exact Or.inr ⟨ht, acc.2, rfl⟩
      · exact Or.inl rfl⟩) nodes [] ([], S) .nil
    simpa using this
  generalize (List.foldl g ([], S) nodes).1 = ys at hsteps ⊢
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
  intro m hm hae
  obtain ⟨y, hy, hmy⟩ := (mem_network ys m).mp hm
  obtain ⟨x, hx, hr⟩ := steps_image hsteps y hy
  have hold : m ∈ x.sent → ElectedIn (network ys) ids m.from_ m.term := fun h1 =>
    elected_mono (ha m ((mem_network nodes m).mpr ⟨x, hx, h1⟩) hae) hnet
  rcases hr with hy' | ⟨ht, S', hy'⟩ <;> rw [hy'] at hmy
  · exact hold hmy
  · rcases node_step_sends S' x step ids (network nodes) (h.2 x hx) (hd' x hx ht) m hmy with
      h1 | ⟨d, hgd, hpd, hidd, hok⟩
    · exact hold h1
    · have hl := hok.2.2 hae
      obtain ⟨hs, hterm, hcand⟩ := vote_of_ae hae
      obtain ⟨ht', _, _⟩ := hok.1 hs
      rw [hok.2.1, ← hterm, ht']
      refine elected_mono (elected_of_leader ids nodes h d hgd hl hpd ?_) hnet
      rw [hidd]; exact h.1 ▸ List.mem_map_of_mem hx

theorem cluster_step_ae (S : JankState) (ids : List Int32) (nodes : List Node) (a : Action)
    (h : ClusterInv ids nodes) (ha : AEInv ids nodes) :
    AEInv ids (cluster_step__state S nodes a false).1 := by
  unfold cluster_step__state
  split
  · dsimp only
    split
    · rename_i hlt
      refine map_step_ae S ids nodes ((network nodes).getD a.pick default).to
        (Step.mk (JankKw.mk "deliver") ((network nodes).getD a.pick default) a.crash a.cut 0) _
        (fun _ _ => rfl) h ha ?_
      intro _ _
      refine ⟨?_, rfl⟩
      rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hlt]
      exact List.getElem_mem hlt
    · exact ha
  · refine map_step_ae S ids nodes a.node _ _ (fun _ _ => rfl) h ha ?_
    intro hk hs
    by_cases hc : a.kind = JankKw.mk "submit" <;> simp [hc] at hk hs

theorem boot_ae (ids : List Int32) : AEInv ids (boot ids) := by
  intro m hm
  obtain ⟨n, hn, hmn⟩ := (mem_network _ m).mp hm
  unfold boot at hn
  simp only [List.mem_map] at hn
  obtain ⟨id, _, rfl⟩ := hn
  simp at hmn

/-- Two AppendEntries of one term on the network have one sender. -/
theorem ae_senders_unique (ids : List Int32) (nodes : List Node) (hnd : ids.Nodup)
    (h : ClusterInv ids nodes) (ha : AEInv ids nodes) (m1 m2 : Message)
    (hm1 : m1 ∈ network nodes) (hm2 : m2 ∈ network nodes)
    (h1 : m1.type = JankKw.mk "append-entries") (h2 : m2.type = JankKw.mk "append-entries")
    (ht : m1.term = m2.term) : m1.from_ = m2.from_ := by
  have hinj : ∀ x ∈ nodes, ∀ y ∈ nodes, x.mem.id = y.mem.id → x = y := by
    intro x hx y hy hxy
    exact node_inj (f := fun n => n.mem.id) (by rw [h.1]; exact hnd) hx hy hxy
  -- two messages from one id were sent by one node, so their votes agree
  have agree : ∀ a b, a ∈ network nodes → b ∈ network nodes → a.from_ = b.from_ →
      votes_agree_q (vote_of a) (vote_of b) = true := by
    intro a b ha' hb' hab
    obtain ⟨c1, hc1, hac, hcid1⟩ := sender_of ha' h.2
    obtain ⟨c2, hc2, hbc, hcid2⟩ := sender_of hb' h.2
    have hc : c1 = c2 := hinj c1 hc1 c2 hc2 (by rw [hcid1, hcid2, hab])
    rw [hc] at hac
    exact (h.2 c2 hc2).1.2.2.1.1 a hac b hbc
  obtain ⟨V1, n1, s1, q1, e1⟩ := ha m1 hm1 h1
  obtain ⟨V2, n2, s2, q2, e2⟩ := ha m2 hm2 h2
  obtain ⟨v, hv1, hv2⟩ := quorum_meet ids V1 V2 hnd n1 n2 s1 s2 q1 q2
  obtain ⟨sa1, ta1, ca1⟩ := vote_of_ae h1
  obtain ⟨sa2, ta2, ca2⟩ := vote_of_ae h2
  rcases e1 v hv1 with hv1' | ⟨g1, hg1, hgr1⟩ <;> rcases e2 v hv2 with hv2' | ⟨g2, hg2, hgr2⟩
  · rw [← hv1', hv2']
  · -- m1's sender granted m2's sender a vote in the same term
    obtain ⟨sg, tg, cg⟩ := vote_of_granted hgr2
    have := (votes_agree_iff _ _).mp (agree m1 g2 hm1 hg2 (by rw [hgr2.2.2.2.2, hv1']))
      sa1 sg (by rw [ta1, tg, ht])
    rw [ca1, cg] at this
    exact this
  · obtain ⟨sg, tg, cg⟩ := vote_of_granted hgr1
    have := (votes_agree_iff _ _).mp (agree g1 m2 hg1 hm2 (by rw [hgr1.2.2.2.2, hv2']))
      sg sa2 (by rw [tg, ta2, ht])
    rw [cg, ca2] at this
    exact this
  · obtain ⟨sg1, tg1, cg1⟩ := vote_of_granted hgr1
    obtain ⟨sg2, tg2, cg2⟩ := vote_of_granted hgr2
    have := (votes_agree_iff _ _).mp
      (agree g1 g2 hg1 hg2 (by rw [hgr1.2.2.2.2, hgr2.2.2.2.2])) sg1 sg2 (by rw [tg1, tg2, ht])
    rw [cg1, cg2] at this
    exact this

theorem ae_agree_of (ids : List Int32) (nodes : List Node) (hnd : ids.Nodup)
    (h : ClusterInv ids nodes) (ha : AEInv ids nodes) :
    ae_senders_agree_q (network nodes) = true := by
  unfold ae_senders_agree_q
  apply foldl_true
  intro a hamem
  dsimp only
  rw [if_pos rfl]
  apply foldl_true
  intro b hbmem
  have key := ae_senders_unique ids nodes hnd h ha a b hamem hbmem
  by_cases h1 : a.type = JankKw.mk "append-entries" <;>
    by_cases h2 : b.type = JankKw.mk "append-entries" <;>
    by_cases h3 : a.term = b.term <;> simp [h1, h2, h3]
  exact key h1 h2 h3

/-- One leader per term, as the network sees it: for the real raft.server,
in a cluster of distinct, real ids, through any deliveries, timeouts, client
commands and crashes, every AppendEntries of a term was sent by one node. -/
theorem cluster_one_sender (S : JankState) (ids : List Int32) (actions : List Action)
    (hok : ids_ok_q ids = true) :
    ae_senders_agree_q (network (run_cluster__state S ids actions false).1) = true := by
  obtain ⟨hnd, hneg⟩ := ids_ok_spec ids hok
  have h : ClusterInv ids (run_cluster__state S ids actions false).1 ∧
      AEInv ids (run_cluster__state S ids actions false).1 := by
    unfold run_cluster__state run_from__state
    apply foldl_inv (fun ns => ClusterInv ids ns ∧ AEInv ids ns)
    · intro acc x hacc
      exact ⟨cluster_step_inv acc.2 ids acc.1 x hacc.1, cluster_step_ae acc.2 ids acc.1 x hacc.1 hacc.2⟩
    · exact ⟨boot_inv ids hneg, boot_ae ids⟩
  exact ae_agree_of ids _ hnd h.1 h.2
