/-
Crash-safe voting for raft.server, over the translated code (crash.jank):
whatever one node receives, whenever its election timer fires or a client
submits a command, and wherever
it crashes (after any prefix of a handler's I/O), the votes that leave it name
at most one candidate per term. jank2lean places this text after the
generated model, inside the check's namespace.

The argument:
- every handler of the real handle!, start-election! and submit! persists
  only its final state (PersistsOnly), which extends the disk (Extends: the
  same id and peers, and a higher term, or the same term and the same vote),
  and sends only messages from the node whose votes the disk already records
  (VoteAt), AppendEntries only as a leader, entries only from the disk's
  log, a granted vote only in answer to the RequestVote the step delivered,
  AppendEntries, their answers and RequestVotes never to the node itself,
  and entries only in the disk's own AppendEntries for the receiver
  (append_msg) (SendOk), so every prefix of its events does too (EvOk,
  evok_take). An AppendEntries counts as its sender's vote for itself: only a leader sends one, and a leader voted for itself;
- the node invariant (NodeInv) is that memory is the disk, the id is real,
  the sent votes agree and are backed by the disk (Inv), and a candidate or
  leader voted for itself, in a term past 0 (SelfVoted); events keep it (inv_events), so every
  step does (node_step_inv), crash or not;
- agreeing votes are what one-vote-per-term? checks (one_vote_of_inv).
-/
set_option linter.deprecated false

/-- A fold that only appends events, out x for each element x, while the
RaftState heap is H. -/
theorem foldl_appends {α : Type} (H : List RaftState)
    (f : Unit × JankState → α → Unit × JankState) (out : α → List WorldEvent)
    (hf : ∀ (acc : Unit × JankState) x, acc.2.heap_RaftState = H →
      (f acc x).2 = { acc.2 with raft_proof_world_events := acc.2.raft_proof_world_events ++ out x }) :
    ∀ (xs : List α) (acc : Unit × JankState), acc.2.heap_RaftState = H →
      (List.foldl f acc xs).2 =
        { acc.2 with raft_proof_world_events := acc.2.raft_proof_world_events ++ xs.flatMap out } := by
  intro xs
  induction xs with
  | nil => intro acc _; simp
  | cons x xs ih =>
    intro acc hH
    simp only [List.foldl]
    rw [ih (f acc x) (by rw [hf acc x hH]; exact hH), hf acc x hH]
    simp

def send_ev (srv : Server) (s : RaftState) (m : Message) : WorldEvent :=
  WorldEvent.mk (JankKw.mk "send") srv.id [m] s

/-- broadcast-append!: one send of append_msg per other peer, each carrying
the state it read. -/
theorem ba_eq (S : JankState) (srv : Server) :
    (broadcast_append_bang__state S srv).2 =
      { S with raft_proof_world_events := (S.raft_proof_world_events ++
          (List.getD S.heap_RaftState srv.state.addr default).peers.flatMap
            (fun p => if p ≠ srv.id then
              [send_ev srv (List.getD S.heap_RaftState srv.state.addr default)
                (append_msg (List.getD S.heap_RaftState srv.state.addr default) p)] else [])) } := by
  unfold broadcast_append_bang__state
  dsimp only
  rw [foldl_appends S.heap_RaftState]
  · intro acc p hH
    by_cases hp : p = srv.id
    · simp [hp]
    · simp [hp, send_model__state, event__state, send_ev, hH]
  · rfl

/-- broadcast-vote!: one request-vote per other peer. -/
theorem bv_eq (S : JankState) (srv : Server) :
    (broadcast_vote_bang__state S srv).2 =
      { S with raft_proof_world_events := (S.raft_proof_world_events ++
          ((List.getD S.heap_RaftState srv.state.addr default).peers.filter (fun p => !(p = srv.id))).flatMap
            (fun p => [send_ev srv (List.getD S.heap_RaftState srv.state.addr default)
                (request_vote_msg (List.getD S.heap_RaftState srv.state.addr default) p)])) } := by
  unfold broadcast_vote_bang__state
  dsimp only
  rw [foldl_appends S.heap_RaftState _
    (fun m => [send_ev srv (List.getD S.heap_RaftState srv.state.addr default) m])]
  · simp [List.flatMap_map]
  · intro acc m hH
    simp [send_model__state, event__state, send_ev, hH]
  · rfl

/-- Two cast votes agree: the same term means the same candidate. -/
theorem votes_agree_iff (a b : CastVote) :
    votes_agree_q a b = true ↔
      (a.some = true → b.some = true → a.term = b.term → a.candidate = b.candidate) := by
  unfold votes_agree_q
  cases ha : a.some <;> cases hb : b.some <;> by_cases ht : a.term = b.term <;>
    by_cases hc : a.candidate = b.candidate <;> simp [ha, hb, ht, hc]

/-- The disk d backs a vote v that left the node. -/
def Backed (d : RaftState) (v : CastVote) : Prop :=
  v.some = true → v.term ≤ d.current_term ∧
    (v.term = d.current_term → d.voted_for = v.candidate) ∧ v.candidate ≠ -1

/-- The votes a node sent agree pairwise, and its disk backs each of them. -/
def Inv (d : RaftState) (ms : List Message) : Prop :=
  (∀ a ∈ ms, ∀ b ∈ ms, votes_agree_q (vote_of a) (vote_of b) = true) ∧
  ∀ m ∈ ms, Backed d (vote_of m)

/-- A persisted state s keeps the node's id, its peers and every vote the
disk d backs: its term is higher, or the same with the same vote (or d had
none). -/
def Extends (d s : RaftState) : Prop :=
  s.id = d.id ∧ s.peers = d.peers ∧ (d.current_term < s.current_term ∨
    (d.current_term = s.current_term ∧ (d.voted_for = -1 ∨ s.voted_for = d.voted_for)))

/-- The disk d records the vote a message m casts, if any. -/
def VoteAt (d : RaftState) (m : Message) : Prop :=
  (vote_of m).some = true → (vote_of m).term = d.current_term ∧
    d.voted_for = (vote_of m).candidate ∧ (vote_of m).candidate ≠ -1

/-- The step delivers a message (it is not a timer or a client). -/
def Delivered (step : Step) : Prop :=
  step.kind ≠ JankKw.mk "elect" ∧ step.kind ≠ JankKw.mk "submit"

/-- A message one node sends another: never to itself. -/
def Wire (m : Message) : Prop :=
  m.type = JankKw.mk "append-entries" ∨ m.type = JankKw.mk "append-entries-response" ∨
    m.type = JankKw.mk "request-vote"

/-- A message m sent in a step with the disk at d: it carries only votes d
records, it is from the node, an AppendEntries leaves only a leader, its
entries are in d's log, a granted vote answers a RequestVote the step
delivered, it goes to another node or answers the node the step's message
came from, and it carries no entries or is d's AppendEntries. -/
def SendOk (step : Step) (d : RaftState) (m : Message) : Prop :=
  VoteAt d m ∧ m.from_ = d.id ∧
    (m.type = JankKw.mk "append-entries" → d.role = JankKw.mk "leader") ∧
    (∀ e ∈ m.entries, e ∈ d.log) ∧
    (m.type = JankKw.mk "request-vote-response" → m.granted = true →
      Delivered step ∧ step.msg.type = JankKw.mk "request-vote" ∧ m.to = step.msg.from_ ∧
        m.term = step.msg.term ∧ step.msg.candidate_id = step.msg.from_) ∧
    (Wire m → m.to ≠ m.from_ ∨ (Delivered step ∧ m.to = step.msg.from_ ∧
      (step.msg.type = JankKw.mk "append-entries" ∨
        step.msg.type = JankKw.mk "append-entries-response"))) ∧
    (m.entries = [] ∨ m = append_msg d m.to)

/-- Every persist extends the disk; every send is ok at the disk. -/
def EvOk (step : Step) (d : RaftState) : List WorldEvent → Prop
  | [] => True
  | e :: es => (e.kind = JankKw.mk "persist" → Extends d e.state) ∧
      (e.kind = JankKw.mk "send" → ∀ m ∈ e.msgs, SendOk step d m) ∧
      EvOk step (disk_step d e) es

/-- Every state an event list persists is s. -/
def PersistsOnly (s : RaftState) (L : List WorldEvent) : Prop :=
  ∀ e ∈ L, e.kind = JankKw.mk "persist" → e.state = s

def Campaigning (s : RaftState) : Prop :=
  s.role = JankKw.mk "candidate" ∨ s.role = JankKw.mk "leader"

/-- A candidate or leader voted for itself, in a term past 0. -/
def SelfVoted (s : RaftState) : Prop :=
  Campaigning s → s.voted_for = s.id ∧ 0 < s.current_term

theorem sv_follower (s : RaftState) (h : s.role = JankKw.mk "follower") : SelfVoted s := by
  intro hc
  rcases hc with hc | hc <;> rw [h] at hc <;> simp at hc

theorem sv_congr {s s' : RaftState} (h : SelfVoted s) (h1 : s'.role = s.role)
    (h2 : s'.voted_for = s.voted_for) (h3 : s'.id = s.id)
    (h4 : s'.current_term = s.current_term) : SelfVoted s' := by
  unfold SelfVoted Campaigning at *
  rw [h1, h2, h3, h4]
  exact h

theorem selfvoted_of_q (st : RaftState) (h : self_voted_q st = true) : SelfVoted st := by
  intro hc
  unfold self_voted_q at h
  rcases hc with hc | hc <;> simp [hc] at h <;> exact h

/-- A message that casts no vote. -/
theorem voteat_none (d : RaftState) (m : Message)
    (h1 : m.type ≠ JankKw.mk "request-vote-response") (h2 : m.type ≠ JankKw.mk "request-vote")
    (h3 : m.type ≠ JankKw.mk "append-entries") :
    VoteAt d m := by
  intro hv
  unfold vote_of at hv
  simp [h1, h2, h3] at hv

/-- AppendEntries from a leader that voted for itself, to another node or
back to the node that answered it: ok at its disk. -/
theorem ae_ok (step : Step) (s : RaftState) (p : Int32) (hl : s.role = JankKw.mk "leader")
    (hsv : SelfVoted s) (hid : s.id ≠ -1)
    (hp : p ≠ s.id ∨ (Delivered step ∧ p = step.msg.from_ ∧
      (step.msg.type = JankKw.mk "append-entries" ∨
        step.msg.type = JankKw.mk "append-entries-response"))) :
    SendOk step s (append_msg s p) := by
  refine ⟨fun _ => ?_, by simp [append_msg, append_request], fun _ => hl, ?_, ?_, ?_,
    Or.inr (by rw [show (append_msg s p).to = p by simp [append_msg, append_request]])⟩
  · have hv := (hsv (Or.inr hl)).1
    simp [vote_of, append_msg, append_request, hv, hid]
  · intro e he
    simp [append_msg, append_request] at he
    exact he.1
  · intro h; simp [append_msg, append_request] at h
  · intro _
    rcases hp with hp | hp
    · left; simpa [append_msg, append_request] using hp
    · right; simpa [append_msg, append_request] using hp

/-- Sends whose votes the disk records: allowed, and the disk stays. -/
theorem evok_sends (step : Step) (d : RaftState) (X : List WorldEvent)
    (hX : ∀ e ∈ X, e.kind = JankKw.mk "send" ∧ ∀ m ∈ e.msgs, SendOk step d m) :
    EvOk step d X ∧ List.foldl disk_step d X = d := by
  induction X with
  | nil => exact ⟨trivial, rfl⟩
  | cons e es ih =>
    obtain ⟨hk, hm⟩ := hX e (by simp)
    have hd : disk_step d e = d := by unfold disk_step; simp [hk]
    have ih' := ih (fun x hx => hX x (by simp [hx]))
    refine ⟨⟨fun hp => by rw [hk] at hp; simp at hp, fun _ => hm, ?_⟩, ?_⟩
    · rw [hd]; exact ih'.1
    · simp only [List.foldl]; rw [hd]; exact ih'.2

/-- A persist of s, then sends whose votes s records. -/
theorem evok_persist (step : Step) (d s : RaftState) (node : Int32) (X : List WorldEvent)
    (he : Extends d s)
    (hX : ∀ e ∈ X, e.kind = JankKw.mk "send" ∧ ∀ m ∈ e.msgs, SendOk step s m) :
    EvOk step d (WorldEvent.mk (JankKw.mk "persist") node [] s :: X) ∧
    List.foldl disk_step d (WorldEvent.mk (JankKw.mk "persist") node [] s :: X) = s ∧
    PersistsOnly s (WorldEvent.mk (JankKw.mk "persist") node [] s :: X) := by
  have hd : disk_step d (WorldEvent.mk (JankKw.mk "persist") node [] s) = s := by
    unfold disk_step; simp
  obtain ⟨h1, h2⟩ := evok_sends step s X hX
  refine ⟨⟨fun _ => he, fun hk => by simp at hk, ?_⟩, ?_, ?_⟩
  · rw [hd]; exact h1
  · simp only [List.foldl]; rw [hd]; exact h2
  · intro e he hk
    rcases List.mem_cons.mp he with rfl | he
    · rfl
    · rw [(hX e he).1] at hk; simp at hk

theorem start_election_spec (st : RaftState) :
    (start_election st).id = st.id ∧ (start_election st).voted_for = st.id ∧
    (start_election st).current_term = st.current_term + 1 ∧
    (start_election st).peers = st.peers := by
  unfold start_election become_candidate
  dsimp only
  split <;> simp [become_leader]

theorem grant_spec (st : RaftState) (msg : Message) (h : vote_grant_condition_q st msg = true) :
    st.current_term ≤ msg.term ∧ msg.from_ = msg.candidate_id ∧ msg.candidate_id ≠ -1 ∧
    ((vote_advance_state st msg.term).voted_for = -1 ∨
      (vote_advance_state st msg.term).voted_for = msg.candidate_id) := by
  unfold vote_grant_condition_q at h
  simp at h
  obtain ⟨h1, h2, _, h4, h5⟩ := h
  refine ⟨h1, h2, h4, ?_⟩
  split at h5
  · rename_i hc
    by_cases hv : (vote_advance_state st msg.term).voted_for = -1
    · exact Or.inl hv
    · exact Or.inr (hc hv)
  · exact h5

theorem rv_extends (st : RaftState) (msg : Message) :
    Extends st (handle_request_vote st msg).state := by
  unfold handle_request_vote request_vote_state
  dsimp only
  by_cases hg : vote_grant_condition_q st msg = true
  · obtain ⟨hle, _, _, hv⟩ := grant_spec st msg hg
    simp only [hg, if_true]
    unfold vote_advance_state vote_next_term at hv ⊢
    unfold Extends
    by_cases hlt : st.current_term < msg.term
    · simp [hlt]
    · simp [hlt] at hv ⊢
      rcases hv with hv | hv
      · exact Or.inl hv
      · exact Or.inr hv.symm
  · simp only [hg]
    unfold vote_advance_state vote_next_term Extends
    by_cases hlt : st.current_term < msg.term
    · simp [hlt]
    · simp [hlt]

theorem rv_reply (st : RaftState) (msg : Message) :
    VoteAt (handle_request_vote st msg).state (handle_request_vote st msg).reply := by
  unfold handle_request_vote
  dsimp only
  intro hv
  by_cases hg : vote_grant_condition_q st msg = true
  · obtain ⟨hle, hfrom, hne, _⟩ := grant_spec st msg hg
    simp [vote_of, reply_vote, request_vote_granted_q, hg] at hv ⊢
    simp [request_vote_state, hg, hfrom, hne]
  · simp [vote_of, reply_vote, request_vote_granted_q, hg] at hv

theorem rv_reply_grant (st : RaftState) (msg : Message)
    (h : (handle_request_vote st msg).reply.granted = true) :
    (handle_request_vote st msg).reply.to = msg.from_ ∧
    (handle_request_vote st msg).reply.term = msg.term ∧ msg.candidate_id = msg.from_ := by
  unfold handle_request_vote at h ⊢
  simp only [reply_vote, request_vote_granted_q] at h ⊢
  obtain ⟨hle, hfrom, _, _⟩ := grant_spec st msg h
  refine ⟨by first | trivial | rfl, ?_, hfrom.symm⟩
  unfold request_vote_state vote_advance_state vote_next_term
  simp only [h, if_true]
  by_cases hlt : st.current_term < msg.term <;> simp [hlt] <;> omega

theorem become_leader_keeps (s : RaftState) :
    (become_leader s).id = s.id ∧ (become_leader s).current_term = s.current_term ∧
    (become_leader s).voted_for = s.voted_for ∧ (become_leader s).peers = s.peers := by
  simp [become_leader]

theorem vr_extends (st : RaftState) (msg : Message) :
    Extends st (handle_vote_response st msg) := by
  unfold handle_vote_response Extends
  split
  · rename_i hlt
    simp [step_down, hlt]
  · unfold vote_response_state
    split
    · dsimp only
      split
      · simp [become_leader_keeps]
      · simp
    · simp

theorem aes_extends (st : RaftState) (msg : Message) :
    Extends st (append_entries_state st msg) := by
  unfold append_entries_state Extends
  dsimp only
  split
  · simp
  · rename_i hlt
    by_cases hgt : st.current_term < msg.term
    · split <;> simp [hgt]
    · have heq : msg.term = st.current_term := by omega
      split <;> simp [hgt, heq]

theorem ae_extends (st : RaftState) (msg : Message) :
    Extends st (handle_append_entries st msg).state := by
  have h := aes_extends st msg
  unfold handle_append_entries commit_clients apply_committed_clients
  unfold Extends at h ⊢
  simpa using h

theorem ae_reply (d : RaftState) (st : RaftState) (msg : Message) :
    VoteAt d (handle_append_entries st msg).reply := by
  unfold handle_append_entries append_entries_reply
  dsimp only
  apply voteat_none <;> (split <;> (try split) <;> simp [reply_append])

theorem ae_reply_shape (st : RaftState) (msg : Message) :
    (handle_append_entries st msg).reply.type = JankKw.mk "append-entries-response" ∧
    (handle_append_entries st msg).reply.from_ = st.id ∧
    (handle_append_entries st msg).reply.to = msg.from_ ∧
    (handle_append_entries st msg).reply.entries = [] := by
  unfold handle_append_entries append_entries_reply
  dsimp only
  split <;> (try split) <;> simp [reply_append]

theorem advance_commit_keeps (s : RaftState) :
    (advance_commit s).id = s.id ∧ (advance_commit s).current_term = s.current_term ∧
    (advance_commit s).voted_for = s.voted_for ∧ (advance_commit s).peers = s.peers := by
  unfold advance_commit advance_commit_to
  dsimp only
  split <;> simp [apply_committed_clients]

theorem ar_extends (st : RaftState) (msg : Message) :
    Extends st (handle_append_response st msg) := by
  unfold handle_append_response append_response_state Extends
  dsimp only
  by_cases hlt : st.current_term < msg.term
  · simp only [hlt, if_true]
    split
    · simp [hlt]
    · simp [advance_commit_keeps, hlt]
  · simp only [hlt, if_false]
    split
    · simp
    · simp [advance_commit_keeps]

/-! ### Each handler keeps a candidate's or leader's vote for itself -/

theorem sv_start_election (st : RaftState) : SelfVoted (start_election st) := by
  obtain ⟨h1, h2, h3, _⟩ := start_election_spec st
  intro _
  rw [h2, h1, h3]
  exact ⟨rfl, by omega⟩

theorem sv_rv (st : RaftState) (msg : Message) (h : SelfVoted st) :
    SelfVoted (handle_request_vote st msg).state := by
  unfold handle_request_vote request_vote_state
  dsimp only
  split
  · exact sv_follower _ (by simp)
  · unfold vote_advance_state vote_next_term
    by_cases hlt : st.current_term < msg.term
    · exact sv_follower _ (by simp [hlt])
    · apply sv_congr h <;> simp [hlt]

theorem sv_vr (st : RaftState) (msg : Message) (h : SelfVoted st) :
    SelfVoted (handle_vote_response st msg) := by
  unfold handle_vote_response
  split
  · exact sv_follower _ (by simp [step_down])
  · unfold vote_response_state
    split
    · rename_i hel
      unfold vote_response_eligible_q at hel
      simp at hel
      have hv := h (Or.inl hel.1)
      dsimp only
      split
      · intro _; simpa [become_leader] using hv
      · intro _; simpa using hv
    · exact h

theorem sv_ae (st : RaftState) (msg : Message) (h : SelfVoted st) :
    SelfVoted (handle_append_entries st msg).state := by
  unfold handle_append_entries commit_clients apply_committed_clients append_entries_state
  dsimp only
  by_cases hlt : msg.term < st.current_term
  · simp only [hlt, if_true]
    apply sv_congr h <;> simp
  · simp only [hlt, if_false]
    split <;> exact sv_follower _ (by simp)

theorem advance_commit_fields (s : RaftState) :
    (advance_commit s).role = s.role ∧ (advance_commit s).votes = s.votes := by
  unfold advance_commit advance_commit_to
  dsimp only
  split <;> simp [apply_committed_clients]

theorem sv_ar (st : RaftState) (msg : Message) (h : SelfVoted st) :
    SelfVoted (handle_append_response st msg) := by
  unfold handle_append_response append_response_state
  dsimp only
  by_cases hlt : st.current_term < msg.term
  · simp only [hlt, if_true]
    split
    · exact sv_follower _ (by simp)
    · rename_i hc
      simp at hc
  · simp only [hlt, if_false]
    split <;> (try split) <;> (try split) <;>
      first
      | exact h
      | (apply sv_congr h <;> simp [(advance_commit_fields _).1, (advance_commit_keeps _).1,
          (advance_commit_keeps _).2.1, (advance_commit_keeps _).2.2.1])
      | (apply sv_congr h <;> simp)

theorem act_ok (S : JankState) (st : RaftState) (step : Step) (hid : st.id ≠ -1)
    (hself : SelfVoted st) :
    EvOk step st (act__state S st step false).1.events ∧
    List.foldl disk_step st (act__state S st step false).1.events =
      (act__state S st step false).1.state ∧
    PersistsOnly (act__state S st step false).1.state (act__state S st step false).1.events := by
  by_cases hk : step.kind = JankKw.mk "elect"
  · obtain ⟨hsid, hsv, hst, hsp⟩ := start_election_spec st
    have hext : Extends st (start_election st) := ⟨hsid, hsp, Or.inl (by omega)⟩
    simp [act__state, model_server__state, start_election_bang__state, persist_model__state,
      event__state, hk, ba_eq, bv_eq]
    split
    · apply evok_persist _ _ _ _ _ hext
      intro e he
      simp only [List.mem_flatMap] at he
      obtain ⟨p, _, hp⟩ := he
      split at hp
      · simp at hp
      · simp [send_ev] at hp
        subst hp
        refine ⟨rfl, ?_⟩
        intro m hm
        simp at hm
        subst hm
        refine ae_ok step _ _ (by assumption) (sv_start_election st) ?_ (Or.inl ?_)
        · rw [hsid]; exact hid
        · rw [hsid]; assumption
    · apply evok_persist _ _ _ _ _ hext
      intro e he
      simp only [List.mem_flatMap] at he
      obtain ⟨p, _, hp⟩ := he
      simp [send_ev] at hp
      subst hp
      refine ⟨rfl, ?_⟩
      intro m hm
      simp at hm
      subst hm
      refine ⟨fun _ => ?_, by simp [request_vote_msg, vote_request],
        fun h => by simp [request_vote_msg, vote_request] at h,
        by simp [request_vote_msg, vote_request],
        fun h => by simp [request_vote_msg, vote_request] at h, fun _ => Or.inl ?_,
        Or.inl (by simp [request_vote_msg, vote_request])⟩
      · simp [vote_of, request_vote_msg, vote_request, hsv, hsid, hid]
      · simp only [request_vote_msg, vote_request, hsid]
        rename_i hp _
        simp at hp
        exact hp.2
  · by_cases hs : step.kind = JankKw.mk "submit"
    · have hext : Extends st (append_command st step.command) := by
        simp [Extends, append_command]
      simp [act__state, model_server__state, submit_bang__state, persist_model__state,
        event__state, hk, hs, ba_eq]
      split
      · rw [List.getElem?_concat_length, Option.getD_some]
        apply evok_persist _ _ _ _ _ hext
        intro e he
        simp only [List.mem_flatMap] at he
        obtain ⟨p, _, hp⟩ := he
        split at hp
        · simp at hp
        · simp [send_ev] at hp
          subst hp
          refine ⟨rfl, ?_⟩
          intro m hm
          simp at hm
          subst hm
          refine ae_ok step _ _ (by assumption)
            (sv_congr hself (by simp [append_command]) (by simp [append_command])
              (by simp [append_command]) (by simp [append_command])) ?_ (Or.inl ?_)
          · simpa [append_command] using hid
          · simpa [append_command] using ‹_›
      · rw [List.getElem?_concat_length, Option.getD_some]
        exact ⟨trivial, rfl, by simp [PersistsOnly]⟩
    by_cases h1 : step.msg.type = JankKw.mk "request-vote"
    · have hev : (act__state S st step false).1 =
          Handled.mk [WorldEvent.mk (JankKw.mk "persist") st.id [] (handle_request_vote st step.msg).state,
            WorldEvent.mk (JankKw.mk "send") st.id [(handle_request_vote st step.msg).reply]
              (handle_request_vote st step.msg).state] (handle_request_vote st step.msg).state := by
        simp [act__state, model_server__state, handle_bang__state, persist_model__state,
          send_model__state, event__state, reset_deadline_model__state, hk, hs, h1]
      rw [hev]
      have hx := rv_extends st step.msg
      apply evok_persist _ _ _ _ _ hx
      intro e he
      simp at he
      subst he
      refine ⟨rfl, ?_⟩
      intro m hm
      simp at hm
      subst hm
      refine ⟨rv_reply st step.msg, ?_, fun h => by simp [handle_request_vote, reply_vote] at h,
        by simp [handle_request_vote, reply_vote], fun _ hg => ?_,
        fun h => by simp [Wire, handle_request_vote, reply_vote] at h,
        Or.inl (by simp [handle_request_vote, reply_vote])⟩
      · rw [hx.1]
        simp [handle_request_vote, reply_vote]
      · obtain ⟨hto, hterm, hcand⟩ := rv_reply_grant st step.msg hg
        exact ⟨⟨hk, hs⟩, h1, hto, hterm, hcand⟩
    · by_cases h2 : step.msg.type = JankKw.mk "request-vote-response"
      · simp [act__state, model_server__state, handle_bang__state, persist_model__state,
          send_model__state, event__state, reset_deadline_model__state, hk, hs, h1, h2, ba_eq]
        have hx := vr_extends st step.msg
        split
        · apply evok_persist _ _ _ _ _ hx
          intro e he
          simp only [List.mem_flatMap] at he
          obtain ⟨p, _, hp⟩ := he
          split at hp
          · simp at hp
          · simp [send_ev] at hp
            subst hp
            refine ⟨rfl, ?_⟩
            intro m hm
            simp at hm
            subst hm
            refine ae_ok step _ _ (by assumption) (sv_vr st step.msg hself) ?_ (Or.inl ?_)
            · rw [hx.1]; exact hid
            · rw [hx.1]; assumption
        · exact evok_persist _ _ _ _ [] hx (by simp)
      · by_cases h3 : step.msg.type = JankKw.mk "append-entries"
        · have hev : (act__state S st step false).1 =
              Handled.mk [WorldEvent.mk (JankKw.mk "persist") st.id [] (handle_append_entries st step.msg).state,
                WorldEvent.mk (JankKw.mk "send") st.id [(handle_append_entries st step.msg).reply]
                  (handle_append_entries st step.msg).state] (handle_append_entries st step.msg).state := by
            simp [act__state, model_server__state, handle_bang__state, persist_model__state,
              send_model__state, event__state, reset_deadline_model__state, hk, hs, h1, h2, h3]
          rw [hev]
          have hx := ae_extends st step.msg
          apply evok_persist _ _ _ _ _ hx
          intro e he
          simp at he
          subst he
          refine ⟨rfl, ?_⟩
          intro m hm
          simp at hm
          subst hm
          obtain ⟨hty, hfr, hto, hen⟩ := ae_reply_shape st step.msg
          refine ⟨ae_reply _ st step.msg, by rw [hfr, hx.1], fun h => by rw [hty] at h; simp at h,
            by rw [hen]; simp, fun h => by rw [hty] at h; simp at h,
            fun _ => Or.inr ⟨⟨hk, hs⟩, hto, Or.inl h3⟩, Or.inl hen⟩
        · by_cases h4 : step.msg.type = JankKw.mk "append-entries-response"
          · have hx := ar_extends st step.msg
            simp [act__state, model_server__state, handle_bang__state, persist_model__state,
              send_model__state, event__state, reset_deadline_model__state, hk, hs, h1, h2, h3, h4]
            split
            · -- the leader backed off: it sends the follower AppendEntries again
              apply evok_persist _ _ _ _ _ hx
              intro e he
              simp at he
              subst he
              refine ⟨rfl, ?_⟩
              intro m hm
              simp at hm
              subst hm
              refine ae_ok step _ _ (by rename_i hc; exact hc.1) (sv_ar st step.msg hself) ?_
                (Or.inr ⟨⟨hk, hs⟩, rfl, Or.inr h4⟩)
              rw [hx.1]; exact hid
            · exact evok_persist _ _ _ _ [] hx (by simp)
          · have hev : (act__state S st step false).1 = Handled.mk [] st := by
              simp [act__state, model_server__state, handle_bang__state, persist_model__state,
                send_model__state, event__state, reset_deadline_model__state, hk, hs, h1, h2, h3, h4]
            rw [hev]
            exact ⟨trivial, rfl, by simp [PersistsOnly]⟩

theorem inv_persist {d s : RaftState} {ms : List Message} (h : Inv d ms) (he : Extends d s) :
    Inv s ms := by
  refine ⟨h.1, ?_⟩
  intro m hm hv
  obtain ⟨hle, heq, hne⟩ := h.2 m hm hv
  obtain ⟨_, _, hlt | ⟨hteq, hvf⟩⟩ := he
  · exact ⟨by omega, fun h' => by omega, hne⟩
  · refine ⟨by omega, fun h' => ?_, hne⟩
    have hd : d.voted_for = (vote_of m).candidate := heq (by omega)
    rcases hvf with hvf | hvf
    · exact absurd (hd.symm.trans hvf) hne
    · rw [hvf, hd]

theorem inv_send {d : RaftState} {ms xs : List Message} (h : Inv d ms)
    (hx : ∀ m ∈ xs, VoteAt d m) : Inv d (ms ++ xs) := by
  obtain ⟨hagree, hback⟩ := h
  refine ⟨?_, ?_⟩
  · intro a ha b hb
    rw [votes_agree_iff]
    intro hsa hsb hab
    rcases List.mem_append.mp ha with ha | ha <;> rcases List.mem_append.mp hb with hb | hb
    · exact (votes_agree_iff _ _).mp (hagree a ha b hb) hsa hsb hab
    · obtain ⟨hbt, hbv, _⟩ := hx b hb hsb
      obtain ⟨_, hav, _⟩ := hback a ha hsa
      rw [← hav (by omega), hbv]
    · obtain ⟨hat, hav, _⟩ := hx a ha hsa
      obtain ⟨_, hbv, _⟩ := hback b hb hsb
      rw [← hav, hbv (by omega)]
    · obtain ⟨_, hav, _⟩ := hx a ha hsa
      obtain ⟨_, hbv, _⟩ := hx b hb hsb
      rw [← hav, hbv]
  · intro m hm
    rcases List.mem_append.mp hm with hm | hm
    · exact hback m hm
    · intro hv
      obtain ⟨ht, hvf, hne⟩ := hx m hm hv
      exact ⟨by omega, fun _ => hvf, hne⟩

/-- Events that are ok keep the node's id and the invariant, on disk and in
what was sent. -/
theorem inv_events (step : Step) (evs : List WorldEvent) :
    ∀ (d : RaftState) (ms : List Message), Inv d ms → EvOk step d evs →
      (List.foldl disk_step d evs).id = d.id ∧
      Inv (List.foldl disk_step d evs) (List.foldl sent_step ms evs) := by
  induction evs with
  | nil => intro d ms h _; exact ⟨rfl, h⟩
  | cons e es ih =>
    intro d ms h hok
    obtain ⟨hp, hs, hrest⟩ := hok
    simp only [List.foldl]
    have step : (disk_step d e).id = d.id ∧ Inv (disk_step d e) (sent_step ms e) := by
      unfold disk_step sent_step
      by_cases hk : e.kind = JankKw.mk "persist"
      · have hns : ¬ e.kind = JankKw.mk "send" := by rw [hk]; simp
        rw [if_pos hk, if_neg hns]
        exact ⟨(hp hk).1, inv_persist h (hp hk)⟩
      · by_cases hk2 : e.kind = JankKw.mk "send"
        · rw [if_neg hk, if_pos hk2]
          exact ⟨rfl, inv_send h (fun m hm => (hs hk2 m hm).1)⟩
        · rw [if_neg hk, if_neg hk2]
          exact ⟨rfl, h⟩
    obtain ⟨ih1, ih2⟩ := ih (disk_step d e) (sent_step ms e) step.2 hrest
    exact ⟨ih1.trans step.1, ih2⟩

/-- A crash after any prefix of the events: still ok. -/
theorem evok_take (step : Step) : ∀ (evs : List WorldEvent) (d : RaftState) (k : Nat),
    EvOk step d evs → EvOk step d (evs.take k)
  | [], _, _, _ => by simp [EvOk]
  | _ :: _, _, 0, _ => by simp [EvOk]
  | e :: es, d, k + 1, ⟨h1, h2, h3⟩ => by
    simp only [List.take_succ_cons]
    exact ⟨h1, h2, evok_take step es _ k h3⟩

/-- The state a real handler leaves in memory, by action. -/
theorem act_state (S : JankState) (st : RaftState) (step : Step) :
    (act__state S st step false).1.state =
      if step.kind = JankKw.mk "elect" then start_election st
      else if step.kind = JankKw.mk "submit" then
        (if st.role = JankKw.mk "leader" then append_command st step.command else st)
      else if step.msg.type = JankKw.mk "request-vote" then (handle_request_vote st step.msg).state
      else if step.msg.type = JankKw.mk "request-vote-response" then handle_vote_response st step.msg
      else if step.msg.type = JankKw.mk "append-entries" then (handle_append_entries st step.msg).state
      else if step.msg.type = JankKw.mk "append-entries-response" then handle_append_response st step.msg
      else st := by
  by_cases hk : step.kind = JankKw.mk "elect"
  · simp [act__state, model_server__state, start_election_bang__state, persist_model__state,
      event__state, hk, ba_eq, bv_eq]
  · by_cases hs : step.kind = JankKw.mk "submit"
    · simp [act__state, model_server__state, submit_bang__state, persist_model__state,
        event__state, hk, hs, ba_eq]
      split <;> rw [List.getElem?_concat_length, Option.getD_some]
    by_cases h1 : step.msg.type = JankKw.mk "request-vote"
    · simp [act__state, model_server__state, handle_bang__state, persist_model__state,
        send_model__state, event__state, reset_deadline_model__state, hk, hs, h1]
    · by_cases h2 : step.msg.type = JankKw.mk "request-vote-response"
      · simp [act__state, model_server__state, handle_bang__state, persist_model__state,
          send_model__state, event__state, reset_deadline_model__state, hk, hs, h1, h2, ba_eq]
      · by_cases h3 : step.msg.type = JankKw.mk "append-entries"
        · simp [act__state, model_server__state, handle_bang__state, persist_model__state,
            send_model__state, event__state, reset_deadline_model__state, hk, hs, h1, h2, h3]
        · by_cases h4 : step.msg.type = JankKw.mk "append-entries-response"
          · simp [act__state, model_server__state, handle_bang__state, persist_model__state,
              send_model__state, event__state, reset_deadline_model__state, hk, hs, h1, h2, h3, h4]
          · simp [act__state, model_server__state, handle_bang__state, persist_model__state,
              send_model__state, event__state, reset_deadline_model__state, hk, hs, h1, h2, h3, h4]

theorem act_selfvoted (S : JankState) (st : RaftState) (step : Step) (h : SelfVoted st) :
    SelfVoted (act__state S st step false).1.state := by
  rw [act_state]
  by_cases hk : step.kind = JankKw.mk "elect"
  · rw [if_pos hk]; exact sv_start_election st
  rw [if_neg hk]
  by_cases hs : step.kind = JankKw.mk "submit"
  · rw [if_pos hs]
    by_cases hr : st.role = JankKw.mk "leader"
    · rw [if_pos hr]; apply sv_congr h <;> simp [append_command]
    · rw [if_neg hr]; exact h
  rw [if_neg hs]
  by_cases h1 : step.msg.type = JankKw.mk "request-vote"
  · rw [if_pos h1]; exact sv_rv st _ h
  rw [if_neg h1]
  by_cases h2 : step.msg.type = JankKw.mk "request-vote-response"
  · rw [if_pos h2]; exact sv_vr st _ h
  rw [if_neg h2]
  by_cases h3 : step.msg.type = JankKw.mk "append-entries"
  · rw [if_pos h3]; exact sv_ae st _ h
  rw [if_neg h3]
  by_cases h4 : step.msg.type = JankKw.mk "append-entries-response"
  · rw [if_pos h4]; exact sv_ar st _ h
  rw [if_neg h4]; exact h

/-- After events whose persists are all of s, the disk is the old one or s. -/
theorem disk_of_persists (s : RaftState) : ∀ (L : List WorldEvent) (d : RaftState),
    PersistsOnly s L → List.foldl disk_step d L = d ∨ List.foldl disk_step d L = s
  | [], _, _ => Or.inl rfl
  | e :: es, d, h => by
    simp only [List.foldl]
    have h' : PersistsOnly s es := fun x hx => h x (List.mem_cons_of_mem _ hx)
    unfold disk_step
    by_cases hk : e.kind = JankKw.mk "persist"
    · rw [if_pos hk, h e (List.mem_cons_self ..) hk]
      rcases disk_of_persists s es s h' with h1 | h1 <;> exact Or.inr h1
    · rw [if_neg hk]; exact disk_of_persists s es d h'

theorem persists_take (s : RaftState) (L : List WorldEvent) (k : Nat) (h : PersistsOnly s L) :
    PersistsOnly s (L.take k) :=
  fun e he => h e (List.mem_of_mem_take he)

/-- A node's memory is its disk (it persisted all of it, or just restarted),
its id is real, the votes it sent agree and are on disk, and as a candidate
or leader it voted for itself. -/
def NodeInv (n : Node) : Prop :=
  n.mem = n.disk ∧ n.disk.id ≠ -1 ∧ Inv n.disk n.sent ∧ SelfVoted n.disk

theorem node_step_inv (S : JankState) (n : Node) (step : Step) (hn : NodeInv n) :
    NodeInv (node_step__state S n step false).1 := by
  obtain ⟨hmem, hid, hinv, hsv⟩ := hn
  have hact := act_ok S n.mem step (hmem ▸ hid) (hmem ▸ hsv)
  have hsv' := act_selfvoted S n.mem step (hmem ▸ hsv)
  rw [hmem] at hact hsv'
  unfold node_step__state
  rw [hmem]
  generalize act__state S n.disk step false = r at hact hsv' ⊢
  obtain ⟨h, S'⟩ := r
  obtain ⟨hok, hlast, hpo⟩ := hact
  dsimp only at hok hlast hpo hsv' ⊢
  by_cases hc : step.crash = true
  · simp only [hc, ↓reduceIte]
    obtain ⟨hid', hinv'⟩ := inv_events _ _ n.disk n.sent hinv (evok_take _ _ _ step.cut hok)
    refine ⟨rfl, by rw [hid']; exact hid, hinv', ?_⟩
    rcases disk_of_persists h.state _ n.disk (persists_take _ _ step.cut hpo) with h1 | h1 <;>
      rw [h1] <;> assumption
  · simp only [hc, Bool.false_eq_true, ↓reduceIte]
    obtain ⟨hid', hinv'⟩ := inv_events _ _ n.disk n.sent hinv hok
    exact ⟨hlast.symm, by rw [hid']; exact hid, hinv', by rw [hlast]; exact hsv'⟩

theorem foldl_inv {α β : Type} (P : α → Prop) (f : α × JankState → β → α × JankState)
    (hf : ∀ acc x, P acc.1 → P (f acc x).1) :
    ∀ (xs : List β) (acc : α × JankState), P acc.1 → P (List.foldl f acc xs).1 := by
  intro xs
  induction xs with
  | nil => intro acc h; exact h
  | cons x xs ih => intro acc h; exact ih (f acc x) (hf acc x h)

theorem foldl_true {α : Type} (f : Bool → α → Bool) :
    ∀ (l : List α), (∀ a ∈ l, f true a = true) → List.foldl f true l = true := by
  intro l
  induction l with
  | nil => intro _; rfl
  | cons a l ih =>
    intro h
    simp only [List.foldl]
    rw [h a (by simp)]
    exact ih (fun x hx => h x (by simp [hx]))

theorem one_vote_of_inv (d : RaftState) (ms : List Message) (h : Inv d ms) :
    one_vote_per_term_q ms = true := by
  unfold one_vote_per_term_q
  apply foldl_true
  intro a ha
  dsimp only
  rw [if_pos rfl]
  apply foldl_true
  intro b hb
  exact h.1 a ha b hb

/-- Crash-safe voting for the real raft.server: from any state with a real
id, through any deliveries, election timeouts and crashes, the votes the node
sent name at most one candidate per term. -/
theorem crash_vote_safety (S : JankState) (st : RaftState) (steps : List Step)
    (hid : st.id ≠ -1) (hsv : self_voted_q st = true) :
    one_vote_per_term_q (run_node__state S st steps false).1.sent = true := by
  have h : NodeInv (run_node__state S st steps false).1 := by
    unfold run_node__state
    apply foldl_inv NodeInv
    · intro acc x hacc
      exact node_step_inv acc.2 acc.1 x hacc
    · exact ⟨rfl, hid, by simp [Inv], selfvoted_of_q st hsv⟩
  exact one_vote_of_inv _ _ h.2.2.1
