/-
Raft's Log Matching for raft.server, over the translated code
(servers.jank): in a cluster of distinct, real ids, through any deliveries,
election timeouts, client commands and crashes after any prefix of a
handler's I/O, two nodes' logs that hold an entry with the same index and
term hold the same entries up to it (logs-match?). Runs are shorter than
i32max actions, as for unique entries. It builds on crash_safety.lean,
servers_safety.lean and entries_safety.lean; jank2lean places all four after
the generated model, inside the check's namespace.

The argument:
- every log is contiguous from index 0: position j holds index j
  (ContigFrom), so entry_at, the leader's filter of entries from next-index
  and the follower's cut before a conflict are positions (entry_at_contig,
  filter_ge_drop, filter_lt_take);
- a link is an index, the term there, and the term right before it, in a
  log (LogLink) or in an AppendEntries, between its entries or between its
  first entry and its prev entry (MsgLink);
- a follower merges only after its prev check passes, so the merged log is
  still contiguous and each of its links is the old log's or the message's
  (merge_links, merge_checked, by induction over the entries, through the
  conflict cut); a leader's AppendEntries is a run of its log right after
  its prev entry (am_frag) and carries only its log's links (am_links); a
  client command appends one fresh link (node_step_match);
- a fresh link's index and term are new: an entry with them would be on the
  leader's log, below the fresh index (fresh_old_of). So an index and term
  fix the term right before, everywhere (MatchInv, map_step_match);
- two logs that agree at a position agree below it, by going down the links
  (match_down), and entries with the same index and term are one entry
  (entries_safety.lean), so the logs hold the same entries up to it
  (agree_of, cluster_log_matching).
-/

/-! ## Log Matching -/

/-- A log whose entry at position j has index j, from 0. -/
def ContigFrom (o : Int) (L : List Entry) : Prop :=
  ∀ (j : Nat) (h : j < L.length), (L[j]'h).index.toInt = o + j

theorem contig_cons {o : Int} {x : Entry} {xs : List Entry} (h : ContigFrom o (x :: xs)) :
    x.index.toInt = o ∧ ContigFrom (o + 1) xs := by
  have h0 := h 0 (by simp)
  rw [List.getElem_cons_zero] at h0
  refine ⟨by simpa using h0, fun j hj => ?_⟩
  have := h (j + 1) (by simp; omega)
  simp at this
  omega

theorem filter_lt_take : ∀ (L : List Entry) (o : Int) (i : Int32), ContigFrom o L →
    L.filter (fun x => decide (x.index < i)) = L.take (i.toInt - o).toNat
  | [], _, _, _ => by simp
  | x :: xs, o, i, h => by
    obtain ⟨hx, hxs⟩ := contig_cons h
    rw [List.filter_cons, filter_lt_take xs (o + 1) i hxs]
    by_cases hlt : o < i.toInt
    · have : x.index < i := Int32.lt_iff_toInt_lt.mpr (by omega)
      simp only [this, decide_true, if_true]
      rw [show (i.toInt - o).toNat = (i.toInt - (o + 1)).toNat + 1 by omega]
      simp
    · have : ¬ x.index < i := fun h' => by have := Int32.lt_iff_toInt_lt.mp h'; omega
      simp only [this, decide_false, Bool.false_eq_true, if_false]
      rw [show (i.toInt - (o + 1)).toNat = 0 by omega, show (i.toInt - o).toNat = 0 by omega]
      simp

theorem filter_ge_drop : ∀ (L : List Entry) (o : Int) (n : Int32), ContigFrom o L →
    L.filter (fun x => decide (n ≤ x.index)) = L.drop (n.toInt - o).toNat
  | [], _, _, _ => by simp
  | x :: xs, o, n, h => by
    obtain ⟨hx, hxs⟩ := contig_cons h
    rw [List.filter_cons, filter_ge_drop xs (o + 1) n hxs]
    by_cases hle : n.toInt ≤ o
    · have : n ≤ x.index := Int32.le_iff_toInt_le.mpr (by omega)
      simp only [this, decide_true, if_true]
      rw [show (n.toInt - (o + 1)).toNat = 0 by omega, show (n.toInt - o).toNat = 0 by omega]
      simp
    · have : ¬ n ≤ x.index := fun h' => by have := Int32.le_iff_toInt_le.mp h'; omega
      simp only [this, decide_false, Bool.false_eq_true, if_false]
      rw [show (n.toInt - o).toNat = (n.toInt - (o + 1)).toNat + 1 by omega]
      simp

theorem found_none (i : Int32) : ∀ (L : List Entry) (a : Entry), (∀ x ∈ L, x.index ≠ i) →
    List.foldl (fun (found : Entry) (e : Entry) => if e.index = i then e else found) a L = a
  | [], _, _ => rfl
  | x :: xs, a, h => by
    simp only [List.foldl]
    rw [if_neg (h x (by simp))]
    exact found_none i xs a (fun y hy => h y (by simp [hy]))

theorem found_some (i : Int32) : ∀ (L : List Entry) (a y : Entry), y ∈ L → y.index = i →
    (∀ x ∈ L, x.index = i → x = y) →
    List.foldl (fun (found : Entry) (e : Entry) => if e.index = i then e else found) a L = y
  | [], _, _, hy, _, _ => by simp at hy
  | x :: xs, a, y, hy, hyi, hu => by
    simp only [List.foldl]
    by_cases hin : ∃ z ∈ xs, z.index = i
    · obtain ⟨z, hz, hzi⟩ := hin
      have hzy := hu z (by simp [hz]) hzi
      rw [hzy] at hz
      exact found_some i xs _ y hz hyi (fun w hw hwi => hu w (by simp [hw]) hwi)
    · simp only [not_exists, not_and] at hin
      rw [found_none i xs _ hin]
      rcases List.mem_cons.mp hy with rfl | hy'
      · rw [if_pos hyi]
      · exact absurd hyi (hin y hy')

theorem contig_index (L : List Entry) (h : ContigFrom 0 L) :
    ∀ x ∈ L, ∃ (j : Nat) (hj : j < L.length), L[j] = x ∧ x.index.toInt = j := by
  intro x hx
  obtain ⟨j, hj, rfl⟩ := List.getElem_of_mem hx
  exact ⟨j, hj, rfl, by simpa using h j hj⟩

theorem entry_at_contig (L : List Entry) (h : ContigFrom 0 L) (j : Nat) (hj : j < L.length)
    (i : Int32) (hi : i.toInt = j) : entry_at L i = L[j] := by
  unfold entry_at
  apply found_some i L _ _ (List.getElem_mem hj)
  · apply Int32.toInt_inj.mp; rw [hi]; simpa using h j hj
  · intro x hx hxi
    obtain ⟨j', hj', rfl, hxj⟩ := contig_index L h x hx
    have : j' = j := by rw [hxi, hi] at hxj; omega
    subst this; rfl

theorem entry_at_contig_out (L : List Entry) (h : ContigFrom 0 L) (i : Int32)
    (hi : i.toInt < 0 ∨ L.length ≤ i.toInt) : entry_at L i = missing_entry := by
  unfold entry_at
  apply found_none i L
  intro x hx hxi
  obtain ⟨j, hj, _, hxj⟩ := contig_index L h x hx
  rw [hxi] at hxj
  omega

/-- (index, term, the term before) at a position of a log. -/
def LogLink (L : List Entry) (j : Int) (t t' : Nat) : Prop :=
  ∃ (i : Nat) (h : i < L.length) (_ : 1 ≤ i), (L[i]).index.toInt = j ∧ (L[i]).term = t ∧
    (L[i - 1]'(by omega)).term = t'

/-- The links an AppendEntries carries: between its entries, and between its
first entry and its prev entry when that is right before it. -/
def MsgLink (m : Message) (j : Int) (t t' : Nat) : Prop :=
  (∃ (h : 0 < m.entries.length), 0 ≤ m.prev_log_index.toInt ∧
    (m.entries[0]).index.toInt = m.prev_log_index.toInt + 1 ∧ (m.entries[0]).index.toInt = j ∧
    (m.entries[0]).term = t ∧ m.prev_log_term = t') ∨
  (∃ (k : Nat) (h : k < m.entries.length) (_ : 1 ≤ k), (m.entries[k]).index.toInt = j ∧
    (m.entries[k]).term = t ∧ (m.entries[k - 1]'(by omega)).term = t')

theorem contig_take_append (M : List Entry) (n : Nat) (e : Entry) (hM : ContigFrom 0 M)
    (hn : n ≤ M.length) (he : e.index.toInt = n) : ContigFrom 0 (M.take n ++ [e]) := by
  intro j hj
  simp only [List.length_append, List.length_take, List.length_singleton] at hj
  by_cases hjn : j < n
  · rw [List.getElem_append_left (by simp; omega), List.getElem_take]
    exact hM j (by omega)
  · have : j = n := by omega
    subst this
    rw [List.getElem_append_right (by simp; omega)]
    simp [he]

theorem links_take_append (M : List Entry) (n : Nat) (e : Entry) (hn : n ≤ M.length)
    (j : Int) (t t' : Nat) (h : LogLink (M.take n ++ [e]) j t t') :
    LogLink M j t t' ∨ (e.index.toInt = j ∧ e.term = t ∧
      ∃ (h1 : 1 ≤ n), (M[n - 1]'(by omega)).term = t') := by
  obtain ⟨i, hi, h1, hj, ht, ht'⟩ := h
  simp only [List.length_append, List.length_take, List.length_singleton] at hi
  by_cases hin : i < n
  · left
    rw [List.getElem_append_left (by simp; omega), List.getElem_take] at hj ht
    rw [List.getElem_append_left (by simp; omega), List.getElem_take] at ht'
    exact ⟨i, by omega, h1, hj, ht, ht'⟩
  · right
    have : i = n := by omega
    subst this
    rw [List.getElem_append_right (by simp; omega)] at hj ht
    rw [List.getElem_append_left (by simp; omega), List.getElem_take] at ht'
    simp at hj ht
    exact ⟨by simpa using hj, by simpa using ht, h1, ht'⟩

theorem getElem_idx_eq {L : List Entry} {i j : Nat} (h : i = j) (hi : i < L.length)
    (hj : j < L.length) : L[i] = L[j] := by subst h; rfl

/-- merge_entry on a contiguous log, e right after or inside it: it keeps the
log when the entry at e's index has e's term, else cuts there and puts e. -/
theorem merge_entry_contig (M : List Entry) (e : Entry) (n : Nat) (hM : ContigFrom 0 M)
    (he : e.index.toInt = n) (hn : n ≤ M.length) :
    (∃ h : n < M.length, (M[n]).term = e.term ∧ merge_entry M e = M) ∨
    (merge_entry M e = M.take n ++ [e] ∧ ∀ h : n < M.length, (M[n]).term ≠ e.term) := by
  have hfilt : M.filter (fun x => decide (x.index < e.index)) = M.take n := by
    rw [filter_lt_take M 0 e.index hM]; congr 1; omega
  by_cases hlt : n < M.length
  · have hat : entry_at M e.index = M[n] := entry_at_contig M hM n hlt e.index he
    have hidx : (M[n]).index ≠ -1 := by
      intro h
      have h2 := hM n hlt
      have h1 : ((-1 : Int32)).toInt = -1 := by decide
      rw [h, h1] at h2
      omega
    by_cases ht : (M[n]).term = e.term
    · left
      refine ⟨hlt, ht, ?_⟩
      unfold merge_entry
      simp [hat, hidx, ht]
    · right
      refine ⟨?_, fun _ => ht⟩
      unfold merge_entry
      simp [hat, ht, hfilt]
  · have hat : entry_at M e.index = missing_entry :=
      entry_at_contig_out M hM e.index (Or.inr (by omega))
    right
    refine ⟨?_, fun h => absurd h hlt⟩
    unfold merge_entry
    simp [hat, missing_entry, entry, hfilt]

/-- Merging the entries of an AppendEntries, whose prev entry the log has,
into a contiguous log: still contiguous, and each of its links is the old
log's or the message's. -/
theorem merge_links (L : List Entry) (m : Message) (p : Nat) (hL : ContigFrom 0 L)
    (hE : ContigFrom (p + 1) m.entries) (hp : p < L.length)
    (hmp : m.prev_log_index.toInt = p) (hpt : (L[p]).term = m.prev_log_term) :
    ContigFrom 0 (merge_log L m.entries) ∧
      ∀ j t t', LogLink (merge_log L m.entries) j t t' → LogLink L j t t' ∨ MsgLink m j t t' := by
  -- after the first q entries the log is contiguous, reaches p + q, and its
  -- entry at p + q has the term of the message's entry there (prev for q = 0)
  have key : ∀ (B : List Entry) (q : Nat) (M : List Entry) (_ : B = m.entries.drop q)
      (_ : ContigFrom 0 M) (hlen : p + 1 + q ≤ M.length)
      (_ : ∀ (_ : q = 0), (M[p]'(by omega)).term = m.prev_log_term)
      (_ : ∀ (hq : 1 ≤ q) (hq' : q ≤ m.entries.length),
        (M[p + q]'(by omega)).term = (m.entries[q - 1]'(by omega)).term)
      (_ : q ≤ m.entries.length)
      (_ : ∀ j t t', LogLink M j t t' → LogLink L j t t' ∨ MsgLink m j t t'),
      ContigFrom 0 (List.foldl merge_entry M B) ∧
        ∀ j t t', LogLink (List.foldl merge_entry M B) j t t' → LogLink L j t t' ∨ MsgLink m j t t' := by
    intro B
    induction B with
    | nil => intro q M _ hM _ _ _ _ hl; exact ⟨hM, hl⟩
    | cons e B ih =>
      intro q M hB hM hlen h0 hq hqle hl
      have hqlt : q < m.entries.length := by
        have : (m.entries.drop q).length = B.length + 1 := by rw [← hB]; simp
        simp at this; omega
      have heq : m.entries[q] = e := by
        have : (m.entries.drop q)[0]'(by rw [← hB]; simp) = e := by simp [← hB]
        simpa using this
      have hei : e.index.toInt = p + 1 + q := by
        rw [← heq]; have := hE q hqlt; omega
      have hB' : B = m.entries.drop (q + 1) := by
        have : (m.entries.drop q).drop 1 = B := by rw [← hB]; simp
        rw [← this, List.drop_drop]
      -- the term before e's position, in M
      have hbefore : (M[p + q]'(by omega)).term =
          (if q = 0 then m.prev_log_term else (m.entries[q - 1]'(by omega)).term) := by
        by_cases hq0 : q = 0
        · subst hq0; simp only [if_true]; simpa using h0 rfl
        · rw [if_neg hq0]; exact hq (by omega) (by omega)
      -- the link e makes with what is before it is the message's
      have hlink : ∀ t', (M[p + q]'(by omega)).term = t' →
          MsgLink m (p + 1 + q) e.term t' := by
        intro t' ht'
        rw [hbefore] at ht'
        by_cases hq0 : q = 0
        · subst hq0
          rw [if_pos rfl] at ht'
          left
          refine ⟨by omega, by omega, ?_, ?_, ?_, ht'⟩
          all_goals (rw [heq] <;> first | exact hei | rfl | (rw [hei, hmp]; omega) | (rw [hei]; omega) | omega)
        · rw [if_neg hq0] at ht'
          right
          refine ⟨q, hqlt, by omega, ?_, ?_, ht'⟩
          all_goals (rw [heq] <;> first | exact hei | rfl | (rw [hei]; omega) | omega)
      simp only [List.foldl]
      rcases merge_entry_contig M e (p + 1 + q) hM (by omega) hlen with ⟨hlt, ht, hme⟩ | ⟨hme, _⟩
      · rw [hme]
        refine ih (q + 1) M hB' hM (by omega) (fun h => absurd h (by omega)) ?_ (by omega) hl
        intro _ _
        rw [getElem_idx_eq (show p + (q + 1) = p + 1 + q by omega) _ hlt, ht,
          getElem_idx_eq (show q + 1 - 1 = q by omega) _ hqlt, heq]
      · rw [hme]
        have hlen' : (M.take (p + 1 + q) ++ [e]).length = p + 1 + q + 1 := by simp; omega
        refine ih (q + 1) _ hB' (contig_take_append M _ e hM hlen (by omega)) (by omega)
          (fun h => absurd h (by omega)) ?_ (by omega) ?_
        · intro _ _
          rw [getElem_idx_eq (show q + 1 - 1 = q by omega) _ hqlt, heq,
            getElem_idx_eq (show p + (q + 1) = (M.take (p + 1 + q)).length by simp <;> omega) _
              (by simp <;> omega)]
          simp
        · intro j t t' hlk
          rcases links_take_append M _ e hlen j t t' hlk with h1 | ⟨hj, ht, h1, ht'⟩
          · exact hl j t t' h1
          · right
            rw [← hj, ← ht, hei]
            apply hlink t'
            rw [← ht']
            congr 1
            exact getElem_idx_eq (by omega) _ _
  exact key m.entries 0 L (by simp) hL (by omega) (fun _ => by simpa using hpt)
    (fun h => absurd h (by omega)) (by omega) (fun j t t' h => Or.inl h)

theorem pred_toInt {a : Int32} (h : (a - 1).toInt < 2147483647) : (a - 1).toInt = a.toInt - 1 := by
  have h3 := Int32.le_toInt a
  have h4 : a.toInt ≤ 2147483647 := by
    have := Int32.toInt_le a
    have hm : Int32.maxValue.toInt = 2147483647 := by decide
    omega
  have h1 : (1 : Int32).toInt = 1 := by decide
  rw [Int32.toInt_sub, h1] at h ⊢
  by_cases hmin : a.toInt = -2147483648
  · exfalso
    rw [hmin] at h
    have : ((-2147483648 : Int) - 1).bmod (2 ^ 32) = 2147483647 := by decide
    rw [this] at h
    omega
  · apply Int.bmod_eq_of_le <;> simp at h3 h4 ⊢ <;> omega

theorem drop_contig (L : List Entry) (n : Nat) (h : ContigFrom 0 L) : ContigFrom n (L.drop n) := by
  intro j hj
  simp only [List.getElem_drop]
  have := h (n + j) (by simp at hj; omega)
  omega

/-- An AppendEntries' entries are a contiguous run, right after its prev
entry when that is a real index. -/
def AEFrag (m : Message) : Prop :=
  (∃ o, ContigFrom o m.entries) ∧
  ∀ (h : 0 < m.entries.length), 0 ≤ m.prev_log_index.toInt →
    m.prev_log_index.toInt < 2147483647 →
    (m.entries[0]).index.toInt = m.prev_log_index.toInt + 1

theorem am_entries (d : RaftState) (p : Int32) (h : ContigFrom 0 d.log) :
    (append_msg d p).entries = d.log.drop (next_index d p).toInt.toNat := by
  simp only [append_msg, append_request]
  rw [filter_ge_drop d.log 0 _ h]
  congr 1
  omega

theorem am_prev (d : RaftState) (p : Int32) :
    (append_msg d p).prev_log_index = next_index d p - 1 ∧
    (append_msg d p).prev_log_term = (entry_at d.log (next_index d p - 1)).term := by
  simp [append_msg, append_request]

theorem am_get (d : RaftState) (p : Int32) (h : ContigFrom 0 d.log) (k : Nat)
    (hk : k < (append_msg d p).entries.length) :
    ∃ (hk' : (next_index d p).toInt.toNat + k < d.log.length),
      (append_msg d p).entries[k] = d.log[(next_index d p).toInt.toNat + k] := by
  have he := am_entries d p h
  have hk2 : k < (d.log.drop (next_index d p).toInt.toNat).length := he ▸ hk
  simp only [List.length_drop] at hk2
  refine ⟨by omega, ?_⟩
  rw [List.getElem_of_eq he hk, List.getElem_drop]

theorem am_frag (d : RaftState) (p : Int32) (h : ContigFrom 0 d.log) :
    AEFrag (append_msg d p) := by
  obtain ⟨hpi, _⟩ := am_prev d p
  refine ⟨⟨_, by rw [am_entries d p h]; exact drop_contig d.log _ h⟩, fun hne h0 hlt => ?_⟩
  obtain ⟨hk', hget⟩ := am_get d p h 0 hne
  rw [hget]
  have h1 := h _ hk'
  rw [hpi] at h0 hlt ⊢
  have hp := pred_toInt hlt
  omega

theorem am_links (d : RaftState) (p : Int32) (h : ContigFrom 0 d.log) (j : Int) (t t' : Nat)
    (hm : MsgLink (append_msg d p) j t t') : LogLink d.log j t t' := by
  obtain ⟨hpi, hpt⟩ := am_prev d p
  rcases hm with ⟨hne, h0, h1, h2, h3, h4⟩ | ⟨k, hk, hk1, h2, h3, h4⟩
  · -- the first entry, at n, and the prev entry, at n - 1
    obtain ⟨hk0, hget0⟩ := am_get d p h 0 hne
    rw [hget0] at h1 h2 h3
    rw [hpi] at h0 h1
    have hidx := h _ hk0
    refine ⟨(next_index d p).toInt.toNat + 0, hk0, by omega, h2, h3, ?_⟩
    rw [← h4, hpt, entry_at_contig d.log h ((next_index d p).toInt.toNat + 0 - 1) (by omega) _
      (by omega)]
  · obtain ⟨hka, ga⟩ := am_get d p h k hk
    obtain ⟨hkb, gb⟩ := am_get d p h (k - 1) (by omega)
    rw [ga] at h2 h3
    rw [gb] at h4
    refine ⟨(next_index d p).toInt.toNat + k, hka, by omega, h2, h3, ?_⟩
    rw [← h4]
    congr 1
    exact getElem_idx_eq (by omega) _ _

theorem last_index_contig (L : List Entry) (h : ContigFrom 0 L) :
    (last_index L).toInt = L.length - 1 := by
  unfold last_index last_entry
  rcases List.eq_nil_or_concat L with hL | ⟨L', b, hL⟩
  · subst hL; decide
  · subst hL
    rw [List.concat_eq_append] at h ⊢
    rw [List.foldl_append]
    simp only [List.foldl]
    have := h L'.length (by simp)
    simp at this
    simp
    omega

theorem append_contig (L : List Entry) (h : ContigFrom 0 L) (hb : L.length ≤ 2147483647)
    (t c : Nat) : ContigFrom 0 (L ++ [entry t (last_index L + 1) c]) := by
  have hl := last_index_contig L h
  have := contig_take_append L L.length (entry t (last_index L + 1) c) h (Nat.le_refl _)
    (by simp only [entry]; rw [succ_toInt (by omega), hl]; omega)
  simpa using this

/-- A follower merges only after the prev check passes. -/
theorem ae_log_spec (st : RaftState) (msg : Message) :
    (handle_append_entries st msg).state.log = st.log ∨
      ((entry_at st.log msg.prev_log_index).index ≠ -1 ∧
        (entry_at st.log msg.prev_log_index).term = msg.prev_log_term ∧
        (handle_append_entries st msg).state.log = merge_log st.log msg.entries) := by
  unfold handle_append_entries commit_clients apply_committed_clients append_entries_state
  dsimp only
  by_cases h1 : msg.term < st.current_term
  · left; simp [h1]
  by_cases h2 : (entry_at st.log msg.prev_log_index).index = -1
  · left; simp [h1, h2]
  by_cases h3 : (entry_at st.log msg.prev_log_index).term = msg.prev_log_term
  · right; simp [h1, h2, h3]
  · left; simp [h1, h2, h3]

/-- The log after a real handler, as act_log_shape, with the follower's
prev check when it merges. -/
theorem act_log_spec (S : JankState) (st : RaftState) (step : Step) :
    (act__state S st step false).1.state.log = st.log ∨
    (Delivered step ∧ (entry_at st.log step.msg.prev_log_index).index ≠ -1 ∧
      (entry_at st.log step.msg.prev_log_index).term = step.msg.prev_log_term ∧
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
    rcases ae_log_spec st step.msg with h | ⟨hne, ht, h⟩
    · exact Or.inl h
    · exact Or.inr (Or.inl ⟨⟨hk, hs⟩, hne, ht, h⟩)
  rw [if_neg h3]
  by_cases h4 : step.msg.type = JankKw.mk "append-entries-response"
  · rw [if_pos h4]; exact Or.inl (ar_log st _)
  rw [if_neg h4]; exact Or.inl rfl

/-- Merging after a passing prev check keeps a log contiguous, and its links
are the log's or the message's. -/
theorem merge_checked (L : List Entry) (m : Message) (hL : ContigFrom 0 L) (hf : AEFrag m)
    (hb : L.length ≤ 2147483647)
    (hne : (entry_at L m.prev_log_index).index ≠ -1)
    (ht : (entry_at L m.prev_log_index).term = m.prev_log_term) :
    ContigFrom 0 (merge_log L m.entries) ∧
      ∀ j t t', LogLink (merge_log L m.entries) j t t' → LogLink L j t t' ∨ MsgLink m j t t' := by
  have hin : 0 ≤ m.prev_log_index.toInt ∧ m.prev_log_index.toInt < L.length := by
    by_cases hc : 0 ≤ m.prev_log_index.toInt ∧ m.prev_log_index.toInt < L.length
    · exact hc
    · exfalso
      rw [entry_at_contig_out L hL m.prev_log_index (by omega)] at hne
      exact hne rfl
  have hpp : m.prev_log_index.toInt = (m.prev_log_index.toInt.toNat : Nat) := by omega
  have hat := entry_at_contig L hL _ (by omega) _ hpp
  rw [hat] at ht
  by_cases he : m.entries = []
  · rw [he]
    exact ⟨hL, fun j t t' hl => Or.inl hl⟩
  · obtain ⟨⟨o, ho⟩, h0⟩ := hf
    have hlen : 0 < m.entries.length := List.length_pos_iff.mpr he
    have h1 := h0 hlen (by omega) (by omega)
    have h2 := ho 0 hlen
    have hE : ContigFrom ((m.prev_log_index.toInt.toNat : Nat) + 1) m.entries := by
      intro j hj
      have := ho j hj
      omega
    exact merge_links L m _ hL hE (by omega) hpp ht

/-- The link a leader makes appending a client command. -/
def FreshLink (d : RaftState) (c : Nat) (j : Int) (t t' : Nat) : Prop :=
  (fresh d c).index.toInt = j ∧ (fresh d c).term = t ∧
    ∃ h : 0 < d.log.length, (d.log[d.log.length - 1]'(by omega)).term = t'

/-- A real node step keeps its log contiguous; a link of its new log is an
old one, the delivered message's, or a leader's fresh one. -/
theorem node_step_match (S : JankState) (n : Node) (step : Step) (hn : NodeInv n)
    (hL : ContigFrom 0 n.disk.log) (hb : n.disk.log.length ≤ 2147483647)
    (hf : Delivered step → AEFrag step.msg) :
    ContigFrom 0 (node_step__state S n step false).1.disk.log ∧
    ∀ j t t', LogLink (node_step__state S n step false).1.disk.log j t t' →
      LogLink n.disk.log j t t' ∨ (Delivered step ∧ MsgLink step.msg j t t') ∨
      (step.kind = JankKw.mk "submit" ∧ n.disk.role = JankKw.mk "leader" ∧
        FreshLink n.disk step.command j t t') := by
  rcases node_step_disk S n step hn with h | h <;> rw [h]
  · exact ⟨hL, fun j t t' hl => Or.inl hl⟩
  rcases act_log_spec S n.disk step with h1 | ⟨hdel, hne, ht, h1⟩ | ⟨hs, hl, h1⟩
  · rw [h1]; exact ⟨hL, fun j t t' hl => Or.inl hl⟩
  · rw [h1]
    obtain ⟨hc, hlk⟩ := merge_checked n.disk.log step.msg hL (hf hdel) hb hne ht
    exact ⟨hc, fun j t t' hl => (hlk j t t' hl).imp id (fun h2 => Or.inl ⟨hdel, h2⟩)⟩
  · rw [h1, append_command_log]
    refine ⟨append_contig _ hL hb _ _, fun j t t' hlk => ?_⟩
    have := links_take_append n.disk.log n.disk.log.length
      (entry n.disk.current_term (last_index n.disk.log + 1) step.command) (Nat.le_refl _) j t t'
      (by rwa [List.take_length])
    rcases this with h2 | ⟨hj, ht, h3, ht'⟩
    · exact Or.inl h2
    · exact Or.inr (Or.inr ⟨hs, hl, hj, ht, by omega, ht'⟩)

/-! ### Log Matching for the cluster -/

/-- A link anywhere: in a node's log, or carried by a message. -/
def Links (nodes : List Node) (j : Int) (t t' : Nat) : Prop :=
  (∃ n ∈ nodes, LogLink n.disk.log j t t') ∨ ∃ m ∈ network nodes, MsgLink m j t t'

/-- The Log Matching invariant: logs are contiguous from index 0, an
AppendEntries carries a contiguous run right after its prev entry, and an
index and term fix the term right before. -/
def MatchInv (nodes : List Node) : Prop :=
  (∀ n ∈ nodes, ContigFrom 0 n.disk.log) ∧ (∀ m ∈ network nodes, AEFrag m) ∧
  ∀ j t t1 t2, Links nodes j t t1 → Links nodes j t t2 → t1 = t2

theorem links_entry (nodes : List Node) (j : Int) (t t' : Nat) (h : Links nodes j t t') :
    ∃ e, Anywhere nodes e ∧ e.index.toInt = j ∧ e.term = t := by
  rcases h with ⟨n, hn, i, hi, _, hj, ht, _⟩ | ⟨m, hm, ⟨hne, _, _, hj, ht, _⟩ | ⟨k, hk, _, hj, ht, _⟩⟩
  · exact ⟨_, Or.inl ⟨n, hn, List.getElem_mem hi⟩, hj, ht⟩
  · exact ⟨_, Or.inr ⟨m, hm, List.getElem_mem hne⟩, hj, ht⟩
  · exact ⟨_, Or.inr ⟨m, hm, List.getElem_mem hk⟩, hj, ht⟩

theorem msglink_nil {m : Message} (h : m.entries = []) (j : Int) (t t' : Nat) :
    ¬ MsgLink m j t t' := by
  rintro (⟨hne, _⟩ | ⟨k, hk, _⟩)
  · exact absurd hne (by simp [h])
  · exact absurd hk (by simp [h])

theorem frag_nil {m : Message} (h : m.entries = []) : AEFrag m :=
  ⟨⟨0, fun j hj => absurd hj (by simp [h])⟩, fun hne => absurd hne (by simp [h])⟩

theorem map_step_match (S : JankState) (ids : List Int32) (k : Nat) (nodes : List Node)
    (target : Int32) (step : Step) (g : List Node × JankState → Node → List Node × JankState)
    (hg : ∀ acc x, (g acc x).1 = acc.1 ++ [(step_node__state acc.2 x target step false).1])
    (hnd : ids.Nodup) (h : ClusterInv ids nodes)
    (he : EntryInv ids k nodes) (hk : k < 2147483647) (hm : MatchInv nodes)
    (hd : step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
      step.msg ∈ network nodes ∧ step.msg.to = target) :
    MatchInv (List.foldl g ([], S) nodes).1 := by
  have hsteps : Steps (TargetStep target step) nodes (List.foldl g ([], S) nodes).1 := by
    have := fold_steps (TargetStep target step) g (fun acc x => ⟨_, hg acc x, by
      unfold step_node__state
      split
      · rename_i ht; exact Or.inr ⟨ht, acc.2, rfl⟩
      · exact Or.inl rfl⟩) nodes [] ([], S) .nil
    simpa using this
  generalize (List.foldl g ([], S) nodes).1 = ys at hsteps ⊢
  obtain ⟨hcontig, hfrag, huniq⟩ := hm
  have hd' : ∀ x ∈ nodes, x.mem.id = target →
      (step.kind ≠ JankKw.mk "elect" → step.kind ≠ JankKw.mk "submit" →
        step.msg ∈ network nodes ∧ step.msg.to = x.mem.id) :=
    fun x _ ht hk hs => ⟨(hd hk hs).1, (hd hk hs).2.trans ht.symm⟩
  have hinjx : ∀ a ∈ nodes, ∀ b ∈ nodes, a.mem.id = b.mem.id → a = b := fun a ha b hb hab =>
    node_inj (f := fun n => n.mem.id) (by rw [h.1]; exact hnd) ha hb hab
  have hnewm := steps_new_msgs ids nodes ys target step h hsteps
  have fresh_old := fresh_old_of ids k nodes hnd h he hk step.command
  have hlenb : ∀ x ∈ nodes, x.disk.log.length ≤ 2147483647 := by
    intro x hx
    have := last_bound ids k nodes he x hx
    rw [last_index_contig _ (hcontig x hx)] at this
    omega
  -- the stepped node's log
  have hnode : ∀ x ∈ nodes, x.mem.id = target → ∀ S',
      ContigFrom 0 (node_step__state S' x step false).1.disk.log ∧
      ∀ j t t', LogLink (node_step__state S' x step false).1.disk.log j t t' →
        Links nodes j t t' ∨ (step.kind = JankKw.mk "submit" ∧ x.disk.role = JankKw.mk "leader" ∧
          FreshLink x.disk step.command j t t') := by
    intro x hx ht S'
    obtain ⟨hc, hl⟩ := node_step_match S' x step (h.2 x hx).1 (hcontig x hx) (hlenb x hx)
      (fun hdel => hfrag _ (hd' x hx ht hdel.1 hdel.2).1)
    refine ⟨hc, fun j t t' hlk => ?_⟩
    rcases hl j t t' hlk with h1 | ⟨hdel, h1⟩ | h1
    · exact Or.inl (Or.inl ⟨x, hx, h1⟩)
    · exact Or.inl (Or.inr ⟨step.msg, (hd' x hx ht hdel.1 hdel.2).1, h1⟩)
    · exact Or.inr h1
  -- every link now is old, or a leader's fresh one
  have hnewl : ∀ j t t', Links ys j t t' → Links nodes j t t' ∨ ∃ x ∈ nodes, x.mem.id = target ∧
      step.kind = JankKw.mk "submit" ∧ x.disk.role = JankKw.mk "leader" ∧
      FreshLink x.disk step.command j t t' := by
    intro j t t' hlk
    rcases hlk with ⟨y, hy, hly⟩ | ⟨m, hm, hlm⟩
    · obtain ⟨x, hx, hr⟩ := steps_image hsteps y hy
      rcases hr with hy' | ⟨ht, S', hy'⟩
      · rw [hy'] at hly; exact Or.inl (Or.inl ⟨x, hx, hly⟩)
      · rw [hy'] at hly
        rcases (hnode x hx ht S').2 j t t' hly with h1 | ⟨hs, hl, h1⟩
        · exact Or.inl h1
        · exact Or.inr ⟨x, hx, ht, hs, hl, h1⟩
    · rcases hnewm m hm with h1 | ⟨x, hx, ht, S', _, hok | hok⟩
      · exact Or.inl (Or.inr ⟨m, h1, hlm⟩)
      · rcases hok.2.2.2.2.2.2 with he | he
        · exact absurd hlm (msglink_nil he j t t')
        · rw [he] at hlm
          exact Or.inl (Or.inl ⟨x, hx, am_links x.disk _ (hcontig x hx) j t t' hlm⟩)
      · rcases hok.2.2.2.2.2.2 with he | he
        · exact absurd hlm (msglink_nil he j t t')
        · rw [he] at hlm
          rcases (hnode x hx ht S').2 j t t' (am_links _ _ (hnode x hx ht S').1 j t t' hlm) with
            h1 | ⟨hs, hl, h1⟩
          · exact Or.inl h1
          · exact Or.inr ⟨x, hx, ht, hs, hl, h1⟩
  -- a fresh link is new: no old link has its index and term
  have fresh_new : ∀ x ∈ nodes, x.disk.role = JankKw.mk "leader" → ∀ j t t' t'',
      FreshLink x.disk step.command j t t' → ¬ Links nodes j t t'' := by
    intro x hx hl j t t' t'' hf hlk
    obtain ⟨e, hany, hj, het⟩ := links_entry nodes j t t'' hlk
    obtain ⟨hfj, hft, _⟩ := hf
    exact fresh_old x hx hl e hany (by rw [het, hft]) (Int32.toInt_inj.mp (by rw [hj, hfj]))
  refine ⟨?_, ?_, ?_⟩
  · intro y hy
    obtain ⟨x, hx, hr⟩ := steps_image hsteps y hy
    rcases hr with hy' | ⟨ht, S', hy'⟩ <;> rw [hy']
    · exact hcontig x hx
    · exact (hnode x hx ht S').1
  · intro m hm
    rcases hnewm m hm with h1 | ⟨x, hx, ht, S', _, hok | hok⟩
    · exact hfrag m h1
    · rcases hok.2.2.2.2.2.2 with he | he
      · exact frag_nil he
      · rw [he]; exact am_frag _ _ (hcontig x hx)
    · rcases hok.2.2.2.2.2.2 with he | he
      · exact frag_nil he
      · rw [he]; exact am_frag _ _ (hnode x hx ht S').1
  · intro j t t1 t2 h1 h2
    rcases hnewl j t t1 h1 with o1 | ⟨x1, hx1, ht1, _, hl1, f1⟩ <;>
      rcases hnewl j t t2 h2 with o2 | ⟨x2, hx2, ht2, _, hl2, f2⟩
    · exact huniq j t t1 t2 o1 o2
    · exact absurd o1 (fresh_new x2 hx2 hl2 j t t2 t1 f2)
    · exact absurd o2 (fresh_new x1 hx1 hl1 j t t1 t2 f1)
    · have : x1 = x2 := hinjx x1 hx1 x2 hx2 (by rw [ht1, ht2])
      subst this
      obtain ⟨_, _, _, e1⟩ := f1
      obtain ⟨_, _, _, e2⟩ := f2
      rw [← e1, ← e2]

theorem cluster_step_match (S : JankState) (ids : List Int32) (k : Nat) (nodes : List Node)
    (a : Action) (hnd : ids.Nodup) (h : ClusterInv ids nodes)
    (he : EntryInv ids k nodes) (hk : k < 2147483647) (hm : MatchInv nodes) :
    MatchInv (cluster_step__state S nodes a false).1 := by
  unfold cluster_step__state
  split
  · dsimp only
    split
    · rename_i hlt
      refine map_step_match S ids k nodes ((network nodes).getD a.pick default).to
        (Step.mk (JankKw.mk "deliver") ((network nodes).getD a.pick default) a.crash a.cut 0) _
        (fun _ _ => rfl) hnd h he hk hm ?_
      intro _ _
      refine ⟨?_, rfl⟩
      rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hlt]
      exact List.getElem_mem hlt
    · exact hm
  · refine map_step_match S ids k nodes a.node _ _ (fun _ _ => rfl) hnd h he hk hm ?_
    intro hk hs
    by_cases hc : a.kind = JankKw.mk "submit" <;> simp [hc] at hk hs

theorem boot_match (ids : List Int32) : MatchInv (boot ids) := by
  refine ⟨fun n hn => ?_, fun m hm => absurd hm (boot_no_msgs ids m), ?_⟩
  · rw [boot_log ids n hn]
    intro j hj
    simp at hj
    subst hj
    have : (entry 0 0 0).index.toInt = 0 := by decide
    simpa using this
  · intro j t t1 t2 h1 _
    rcases h1 with ⟨n, hn, i, hi, h1, _⟩ | ⟨m, hm, _⟩
    · rw [boot_log ids n hn] at hi
      simp at hi
      omega
    · exact absurd hm (boot_no_msgs ids m)

/-- Two contiguous logs with the same links agree on terms below a position
where they agree. -/
theorem match_down (as bs : List Entry) (ha : ContigFrom 0 as) (hb : ContigFrom 0 bs)
    (hl : ∀ j t t1 t2, LogLink as j t t1 → LogLink bs j t t2 → t1 = t2) :
    ∀ (i : Nat) (hi : i < as.length) (hi' : i < bs.length), (as[i]).term = (bs[i]).term →
      ∀ (i' : Nat) (h : i' ≤ i), (as[i']'(by omega)).term = (bs[i']'(by omega)).term
  | 0, hi, hi', heq, i', h => by
    have : i' = 0 := by omega
    subst this
    exact heq
  | i + 1, hi, hi', heq, i', h => by
    by_cases hii : i' = i + 1
    · subst hii; exact heq
    · have prev : (as[i]'(by omega)).term = (bs[i]'(by omega)).term := by
        have ea := ha (i + 1) hi
        have eb := hb (i + 1) hi'
        refine hl ((i + 1 : Nat) : Int) (as[i + 1]).term _ _
          ⟨i + 1, hi, by omega, by omega, rfl, ?_⟩ ⟨i + 1, hi', by omega, by omega, heq.symm, ?_⟩
        · exact congrArg Entry.term (getElem_idx_eq (by omega) _ _)
        · exact congrArg Entry.term (getElem_idx_eq (by omega) _ _)
      exact match_down as bs ha hb hl i (by omega) (by omega) prev i' (by omega)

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

theorem agree_of (as bs : List Entry) (ha : ContigFrom 0 as) (hb : ContigFrom 0 bs)
    (hl : ∀ j t t1 t2, LogLink as j t t1 → LogLink bs j t t2 → t1 = t2)
    (hu : ∀ x ∈ as, ∀ y ∈ bs, x.term = y.term → x.index = y.index → x = y) :
    logs_agree_q as bs = true := by
  unfold logs_agree_q
  apply foldl_true
  intro a hamem
  dsimp only
  rw [if_pos rfl]
  apply foldl_true
  intro b hbmem
  by_cases h1 : a.index = b.index <;> by_cases h2 : a.term = b.term <;> simp [h1, h2]
  -- every entry of as up to a's index is in bs
  obtain ⟨i, hi, rfl⟩ := List.getElem_of_mem hamem
  obtain ⟨i2, hi2, rfl⟩ := List.getElem_of_mem hbmem
  have ea := ha i hi
  have eb := hb i2 hi2
  have hii : i2 = i := by
    have := congrArg Int32.toInt h1
    omega
  subst hii
  unfold prefix_in_q
  apply foldl_true
  intro x hx
  dsimp only
  rw [if_pos rfl]
  by_cases hlt : (as[i2]).index < x.index
  · have : (bs[i2]).index < x.index := h1 ▸ hlt
    simp [this, hlt]
  · suffices key : has_entry_q bs x = true by simp [key]
    obtain ⟨ix, hix, rfl⟩ := List.getElem_of_mem hx
    have ex := ha ix hix
    have hle : ix ≤ i2 := by
      rw [Int32.lt_iff_toInt_lt] at hlt
      omega
    have hterm := match_down as bs ha hb hl i2 hi hi2 h2 ix hle
    unfold has_entry_q
    refine foldl_or_true _ (fun _ => by simp) bs false (Or.inr ⟨bs[ix]'(by omega),
      List.getElem_mem _, ?_⟩)
    have eby := hb ix (by omega)
    have hidx : (bs[ix]'(by omega)).index = (as[ix]).index :=
      Int32.toInt_inj.mp (by omega)
    have hxy := hu _ hx _ (List.getElem_mem (by omega)) hterm hidx.symm
    rw [← hxy]
    simp [same_entry_q]

theorem match_of_inv (ids : List Int32) (nodes : List Node) (h : ClusterInv ids nodes) {k : Nat}
    (he : EntryInv ids k nodes) (hm : MatchInv nodes) : logs_match_q nodes = true := by
  unfold logs_match_q
  apply foldl_true
  intro x hx
  dsimp only
  rw [if_pos rfl]
  apply foldl_true
  intro y hy
  try dsimp only
  rw [if_pos rfl, (h.2 x hx).1.1, (h.2 y hy).1.1]
  refine agree_of _ _ (hm.1 x hx) (hm.1 y hy)
    (fun j t t1 t2 l1 l2 => hm.2.2 j t t1 t2 (Or.inl ⟨x, hx, l1⟩) (Or.inl ⟨y, hy, l2⟩)) ?_
  intro e1 h1 e2 h2 ht hi
  exact he.2.2.2.2 e1 e2 (Or.inl ⟨x, hx, h1⟩) (Or.inl ⟨y, hy, h2⟩) ht hi

/-- Raft's Log Matching, for the real raft.server: in a cluster of distinct,
real ids, through any deliveries, timeouts, client commands and crashes
(runs shorter than i32max actions), two logs holding an entry of the same
index and term hold the same entries up to it. -/
theorem cluster_log_matching (S : JankState) (ids : List Int32) (actions : List Action)
    (hok : ids_ok_q ids = true) (hlen : actions.length < 2147483647) :
    logs_match_q (run_cluster__state S ids actions false).1 = true := by
  obtain ⟨hnd, hneg⟩ := ids_ok_spec ids hok
  have h : ClusterInv ids (run_cluster__state S ids actions false).1 ∧
      AEInv ids (run_cluster__state S ids actions false).1 ∧
      EntryInv ids actions.length (run_cluster__state S ids actions false).1 ∧
      MatchInv (run_cluster__state S ids actions false).1 := by
    unfold run_cluster__state run_from__state
    apply foldl_count (fun k (acc : List Node × JankState) =>
        ClusterInv ids acc.1 ∧ AEInv ids acc.1 ∧ EntryInv ids k acc.1 ∧ MatchInv acc.1) _
      (fun k acc x hacc hk => ⟨cluster_step_inv acc.2 ids acc.1 x hacc.1,
        cluster_step_ae acc.2 ids acc.1 x hacc.1 hacc.2.1,
        cluster_step_entries acc.2 ids k acc.1 x hnd hacc.1 hacc.2.1 hacc.2.2.1 hk,
        cluster_step_match acc.2 ids k acc.1 x hnd hacc.1 hacc.2.2.1 hk hacc.2.2.2⟩)
      actions 0 (boot ids, S)
      ⟨boot_inv ids hneg, boot_ae ids, boot_entries ids, boot_match ids⟩ (by omega)
    omega
  exact match_of_inv ids _ h.1 h.2.2.1 h.2.2.2
