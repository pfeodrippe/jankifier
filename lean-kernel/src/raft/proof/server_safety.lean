/-
Facts behind R1 for every message type, about the translated
raft.server/broadcast-append! and the event models of raft.proof.world.
jank2lean places this text after the generated model, inside the check's
namespace.
-/

/-- A fold step that only appends :send events carrying the current state. -/
def SendsOnly (addr : Nat) (a b : JankState) : Prop :=
  b.heap_RaftState = a.heap_RaftState ∧
  ∃ X, b.raft_proof_world_events = a.raft_proof_world_events ++ X ∧
    ∀ e ∈ X, e.kind = JankKw.mk "send" ∧ e.state = List.getD a.heap_RaftState addr default

theorem sends_only_refl (addr : Nat) (a : JankState) : SendsOnly addr a a :=
  ⟨rfl, [], by simp, by simp⟩

theorem sends_only_trans {addr : Nat} {a b c : JankState}
    (h1 : SendsOnly addr a b) (h2 : SendsOnly addr b c) : SendsOnly addr a c := by
  obtain ⟨hh1, X1, he1, hx1⟩ := h1
  obtain ⟨hh2, X2, he2, hx2⟩ := h2
  refine ⟨hh2.trans hh1, X1 ++ X2, by rw [he2, he1, List.append_assoc], ?_⟩
  intro e he
  rcases List.mem_append.mp he with he | he
  · exact hx1 e he
  · obtain ⟨hk, hs⟩ := hx2 e he
    exact ⟨hk, hs.trans (by rw [hh1])⟩

theorem send_sends_only (S : JankState) (srv : Server) (to : Int32) (m : Message) :
    SendsOnly srv.state.addr S (send_model__state S srv to m).2 := by
  refine ⟨rfl, [WorldEvent.mk (JankKw.mk "send") srv.id [m]
      (List.getD S.heap_RaftState srv.state.addr default)], rfl, ?_⟩
  intro e he
  simp at he
  subst he
  exact ⟨rfl, rfl⟩

theorem fold_sends_only (addr : Nat) {α : Type} (f : Unit × JankState → α → Unit × JankState)
    (hf : ∀ a p, SendsOnly addr a.2 (f a p).2) :
    ∀ (ps : List α) (acc : Unit × JankState), SendsOnly addr acc.2 (List.foldl f acc ps).2 := by
  intro ps
  induction ps with
  | nil => intro acc; exact sends_only_refl addr acc.2
  | cons p ps ih => intro acc; exact sends_only_trans (hf acc p) (ih (f acc p))

theorem broadcast_sends_only (S : JankState) (srv : Server) :
    SendsOnly srv.state.addr S (broadcast_append_bang__state S srv).2 := by
  unfold broadcast_append_bang__state
  dsimp only
  apply fold_sends_only
  intro a p
  dsimp only
  split
  · exact send_sends_only _ _ _ _
  · exact sends_only_refl _ _

/-- Sends that carry the persisted vote state keep the durability flag. -/
theorem durable_sends (X : List WorldEvent) (acc : Durable)
    (hX : ∀ e ∈ X, e.kind = JankKw.mk "send" ∧ e.state.current_term = acc.term ∧
      e.state.voted_for = acc.voted_for) :
    (List.foldl durable_step acc X).ok = acc.ok := by
  induction X generalizing acc with
  | nil => rfl
  | cons e es ih =>
    obtain ⟨hk, ht, hv⟩ := hX e (by simp)
    simp only [List.foldl]
    have hstep : durable_step acc e = acc := by
      unfold durable_step
      have hne : ¬ (e.kind = JankKw.mk "persist") := by rw [hk]; decide
      simp [hne, ht, hv]
    rw [hstep]
    exact ih acc (fun x hx => hX x (by simp [hx]))

/-- A broadcast after the state is on disk leaves durability as it was. -/
theorem durable_broadcast (S : JankState) (srv : Server) (acc : Durable)
    (ht : (List.foldl durable_step acc S.raft_proof_world_events).term =
      (List.getD S.heap_RaftState srv.state.addr default).current_term)
    (hv : (List.foldl durable_step acc S.raft_proof_world_events).voted_for =
      (List.getD S.heap_RaftState srv.state.addr default).voted_for) :
    (List.foldl durable_step acc (broadcast_append_bang__state S srv).2.raft_proof_world_events).ok =
      (List.foldl durable_step acc S.raft_proof_world_events).ok := by
  obtain ⟨_, X, hev, hX⟩ := broadcast_sends_only S srv
  rw [hev, List.foldl_append]
  apply durable_sends
  intro e he
  obtain ⟨hk, hs⟩ := hX e he
  exact ⟨hk, by rw [hs, ht], by rw [hs, hv]⟩
