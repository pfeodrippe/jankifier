/-
List facts behind raft.proof.log-proofs/log-safety, about the translated
raft.core functions (entry_at, merge_entry, merge_log) and the predicates of
raft.proof.log-proofs. jank2lean places this text after the generated model,
inside the check's namespace, so it refers to the generated names.

The argument, with nidx e the index of e as a natural number:
- a valid log's indices are range' b m, and a valid batch's are
  range' (prev + 1) k (chain_spec; indices are never negative, so the Int32
  arithmetic never wraps);
- merge_log L es = L ++ (the entries of es past L's end) (merge_spec): an entry
  inside L's range finds its unique, agreeing entry and changes nothing; one
  past the end finds nothing and is appended, with nothing truncated;
- so every entry of L is still found at its index (all_kept_append).
-/
set_option linter.deprecated false

/-- An entry's index as a natural number (indices are never negative). -/
def nidx (e : Entry) : Nat := e.index.toInt.toNat

theorem int32_eq_of_toNat {a b : Int32} (ha : 0 ≤ a.toInt) (hb : 0 ≤ b.toInt)
    (h : a.toInt.toNat = b.toInt.toNat) : a = b :=
  Int32.toInt_inj.mp (by omega)

theorem int32_succ_toInt {a : Int32} (ha : 0 ≤ a.toInt) (h1 : 0 ≤ (a + 1).toInt) :
    (a + 1).toInt = a.toInt + 1 := by
  have hlt := a.toInt_lt
  rw [Int32.toInt_add] at h1 ⊢
  have h1' : (1 : Int32).toInt = 1 := by decide
  rw [h1'] at h1 ⊢
  rw [Int.bmod_def] at h1 ⊢
  have hm : (a.toInt + 1) % (2 ^ 32 : Nat) = a.toInt + 1 := Int.emod_eq_of_lt (by omega) (by omega)
  simp only [hm] at h1 ⊢
  split at h1 <;> simp_all <;> omega

theorem neg_one_toInt : (-1 : Int32).toInt = -1 := by decide

/-- One step of the chain, whatever form the translated `and` takes. -/
theorem chain_step_mk (b : Bool) (s : Int32) (x : Entry) :
    chain_step (Chain.mk b s) x =
      Chain.mk (b && decide (x.index = s) && decide (0 ≤ x.index)) (x.index + 1) := by
  unfold chain_step
  cases b <;> by_cases h1 : x.index = s <;> by_cases h2 : 0 ≤ x.index <;> simp [h1, h2]

theorem chain_false (xs : List Entry) (n : Int32) :
    (List.foldl chain_step (Chain.mk false n) xs).ok = false := by
  induction xs generalizing n with
  | nil => rfl
  | cons x xs ih => simp only [List.foldl, chain_step_mk]; exact ih _

theorem chain_spec (xs : List Entry) (s : Int32)
    (h : (List.foldl chain_step (Chain.mk true s) xs).ok = true) :
    (∀ e ∈ xs, 0 ≤ e.index.toInt) ∧ (∀ y ∈ xs.head?, y.index = s) ∧
      xs.map nidx = List.range' s.toInt.toNat xs.length := by
  induction xs generalizing s with
  | nil => simp
  | cons x xs ih =>
    simp only [List.foldl, chain_step_mk, Bool.true_and] at h
    by_cases hc : (x.index = s ∧ 0 ≤ x.index)
    · obtain ⟨hs, hge⟩ := hc
      subst hs
      have h' : (List.foldl chain_step (Chain.mk true (x.index + 1)) xs).ok = true := by
        simpa [hge] using h
      obtain ⟨hnn, hhead, hmap⟩ := ih _ h'
      have hx0 : 0 ≤ x.index.toInt := Int32.le_iff_toInt_le.mp hge
      refine ⟨?_, by simp, ?_⟩
      · intro e he
        rcases List.mem_cons.mp he with rfl | he
        · exact hx0
        · exact hnn e he
      · cases xs with
        | nil => simp [nidx]
        | cons y ys =>
          have hy : 0 ≤ y.index.toInt := hnn y (by simp)
          have hy1 : y.index = x.index + 1 := hhead y (by simp)
          have hsucc : (x.index + 1).toInt = x.index.toInt + 1 :=
            int32_succ_toInt hx0 (hy1 ▸ hy)
          rw [List.map_cons, hmap, hsucc]
          have hn : (x.index.toInt + 1).toNat = x.index.toInt.toNat + 1 := by omega
          rw [hn, List.length_cons, List.range'_succ]
          rfl
    · have hf : (List.foldl chain_step (Chain.mk false (x.index + 1)) xs).ok = false :=
        chain_false xs _
      have hd : (decide (x.index = s) && decide (0 ≤ x.index)) = false := by
        simp only [Bool.and_eq_false_iff, decide_eq_false_iff_not]
        by_cases h1 : x.index = s
        · exact Or.inr (fun h2 => hc ⟨h1, h2⟩)
        · exact Or.inl h1
      have : (List.foldl chain_step (Chain.mk false (x.index + 1)) xs).ok = true := by
        rw [hd] at h; exact h
      simp [hf] at this

/-- The step of entry_at's fold. -/
def found_step (i : Int32) (found e : Entry) : Entry := if e.index = i then e else found

theorem entry_at_eq (L : List Entry) (i : Int32) :
    entry_at L i = List.foldl (found_step i) missing_entry L := rfl

theorem found_const (X : List Entry) (i : Int32) (acc : Entry)
    (h : ∀ x ∈ X, x.index ≠ i) : List.foldl (found_step i) acc X = acc := by
  induction X generalizing acc with
  | nil => rfl
  | cons x xs ih =>
    simp only [List.foldl, found_step, if_neg (h x (by simp))]
    exact ih acc (fun y hy => h y (by simp [hy]))

theorem found_unique (L : List Entry) (i : Int32) (x acc : Entry) (hxi : x.index = i)
    (hu : ∀ y ∈ L, y.index = i → y = x) (hx : x ∈ L ∨ acc = x) :
    List.foldl (found_step i) acc L = x := by
  induction L generalizing acc with
  | nil => simpa using hx
  | cons y ys ih =>
    simp only [List.foldl, found_step]
    by_cases hy : y.index = i
    · rw [if_pos hy]
      exact ih y (fun z hz => hu z (by simp [hz])) (Or.inr (hu y (by simp) hy))
    · rw [if_neg hy]
      refine ih acc (fun z hz => hu z (by simp [hz])) ?_
      rcases hx with hx | hx
      · rcases List.mem_cons.mp hx with rfl | hx
        · exact absurd hxi hy
        · exact Or.inl hx
      · exact Or.inr hx

theorem found_result (L : List Entry) (i : Int32) (acc : Entry) :
    List.foldl (found_step i) acc L = acc ∨
      (List.foldl (found_step i) acc L ∈ L ∧ (List.foldl (found_step i) acc L).index = i) := by
  induction L generalizing acc with
  | nil => simp
  | cons y ys ih =>
    simp only [List.foldl, found_step]
    by_cases hy : y.index = i
    · rw [if_pos hy]
      rcases ih y with h | ⟨hm, hi⟩
      · right; rw [h]; exact ⟨by simp, hy⟩
      · right; exact ⟨by simp [hm], hi⟩
    · rw [if_neg hy]
      rcases ih acc with h | ⟨hm, hi⟩
      · left; exact h
      · right; exact ⟨by simp [hm], hi⟩

theorem index_eq_of_nidx {a b : Entry} (ha : 0 ≤ a.index.toInt) (hb : 0 ≤ b.index.toInt)
    (h : nidx a = nidx b) : a.index = b.index :=
  int32_eq_of_toNat ha hb h

theorem nidx_ne_of_index_ne {a b : Entry} (h : nidx a ≠ nidx b) : a.index ≠ b.index := by
  intro he; exact h (by simp [nidx, he])

theorem index_lt_of_nidx {a b : Entry} (ha : 0 ≤ a.index.toInt) (hb : 0 ≤ b.index.toInt)
    (h : nidx a < nidx b) : a.index < b.index := by
  rw [Int32.lt_iff_toInt_lt]; simp only [nidx] at h; omega

theorem index_ne_neg_one {a : Entry} (ha : 0 ≤ a.index.toInt) : a.index ≠ -1 := by
  intro h; rw [h, neg_one_toInt] at ha; omega

theorem missing_index : missing_entry.index = -1 := rfl

theorem inj_of_nodup_map {f : Entry → Nat} :
    ∀ {L : List Entry}, (L.map f).Nodup → ∀ {x y : Entry}, x ∈ L → y ∈ L → f x = f y → x = y
  | [], _, _, _, hx, _, _ => by simp at hx
  | z :: zs, hnd, x, y, hx, hy, hf => by
    rw [List.map_cons, List.nodup_cons] at hnd
    obtain ⟨hz, hnd'⟩ := hnd
    rcases List.mem_cons.mp hx with hxz | hx' <;> rcases List.mem_cons.mp hy with hyz | hy'
    · rw [hxz, hyz]
    · subst hxz; exact absurd (hf ▸ List.mem_map_of_mem hy') hz
    · subst hyz; exact absurd (hf.symm ▸ List.mem_map_of_mem hx') hz
    · exact inj_of_nodup_map hnd' hx' hy' hf

theorem merge_spec (L : List Entry) (b m : Nat) (hL : L.map nidx = List.range' b m)
    (hLnn : ∀ x ∈ L, 0 ≤ x.index.toInt) :
    ∀ (es : List Entry) (s : Nat) (A : List Entry),
      es.map nidx = List.range' s es.length →
      (∀ e ∈ es, 0 ≤ e.index.toInt) →
      b ≤ s →
      (∀ a ∈ A, b + m ≤ nidx a ∧ nidx a < s ∧ 0 ≤ a.index.toInt) →
      (∀ e ∈ es, agrees_q L e = true) →
      merge_log (L ++ A) es = L ++ A ++ es.filter (fun e => decide (b + m ≤ nidx e)) := by
  have hnd : (L.map nidx).Nodup := hL ▸ List.nodup_range'
  intro es
  induction es with
  | nil => intro s A _ _ _ _ _; simp [merge_log]
  | cons e es ih =>
    intro s A hmap hnn hbs hA hag
    simp only [List.map_cons, List.length_cons, List.range'_succ, List.cons.injEq] at hmap
    obtain ⟨hes, hmap'⟩ := hmap
    have he0 : 0 ≤ e.index.toInt := hnn e (by simp)
    have hnn' : ∀ x ∈ es, 0 ≤ x.index.toInt := fun x hx => hnn x (by simp [hx])
    have hag' : ∀ x ∈ es, agrees_q L x = true := fun x hx => hag x (by simp [hx])
    have hLlt : ∀ x ∈ L, nidx x < b + m := by
      intro x hx
      have : nidx x ∈ List.range' b m := hL ▸ List.mem_map_of_mem hx
      rw [List.mem_range'_1] at this; omega
    have hLge : ∀ x ∈ L, b ≤ nidx x := by
      intro x hx
      have : nidx x ∈ List.range' b m := hL ▸ List.mem_map_of_mem hx
      rw [List.mem_range'_1] at this; omega
    have hAi : ∀ a ∈ A, a.index ≠ e.index := fun a ha =>
      nidx_ne_of_index_ne (by have := hA a ha; omega)
    show List.foldl merge_entry (merge_entry (L ++ A) e) es = _
    by_cases hin : s < b + m
    · -- e's index is in L: L holds an agreeing entry there, nothing changes.
      have hmem : s ∈ L.map nidx := by rw [hL, List.mem_range'_1]; omega
      obtain ⟨x, hxL, hxs⟩ := List.mem_map.mp hmem
      have hxi : x.index = e.index := index_eq_of_nidx (hLnn x hxL) he0 (by omega)
      have hu : ∀ y ∈ L, y.index = e.index → y = x := by
        intro y hy hye
        exact inj_of_nodup_map hnd hy hxL (by simp [nidx, hye, hxi])
      have hfound : entry_at L e.index = x :=
        found_unique L e.index x missing_entry hxi hu (Or.inl hxL)
      have hfound' : entry_at (L ++ A) e.index = x := by
        rw [entry_at_eq, List.foldl_append, ← entry_at_eq, hfound]
        exact found_const A e.index x hAi
      have hterm : x.term = e.term := by
        have := hag e (by simp)
        simp only [agrees_q, hfound] at this
        have hx1 : x.index ≠ -1 := index_ne_neg_one (hLnn x hxL)
        simpa [hx1] using this
      have hstep : merge_entry (L ++ A) e = L ++ A := by
        simp only [merge_entry, hfound', hterm]
        have hx1 : x.index ≠ -1 := index_ne_neg_one (hLnn x hxL)
        simp [hx1]
      rw [hstep]
      have := ih (s + 1) A hmap' hnn' (by omega)
        (fun a ha => by have := hA a ha; omega) hag'
      rw [merge_log] at this
      rw [this]
      have hnot : ¬ (b + m ≤ nidx e) := by omega
      simp [hnot]
    · -- e's index is past L's end and past A: it is appended, nothing removed.
      have hnf : entry_at (L ++ A) e.index = missing_entry := by
        rw [entry_at_eq]
        apply found_const
        intro x hx
        rcases List.mem_append.mp hx with hx | hx
        · exact nidx_ne_of_index_ne (by have := hLlt x hx; omega)
        · exact hAi x hx
      have hkeep : List.filter (fun x => decide (x.index < e.index)) (L ++ A) = L ++ A := by
        rw [List.filter_eq_self]
        intro x hx
        rcases List.mem_append.mp hx with hx | hx
        · simpa using index_lt_of_nidx (hLnn x hx) he0 (by have := hLlt x hx; omega)
        · simpa using index_lt_of_nidx (hA x hx).2.2 he0 (by have := hA x hx; omega)
      have hstep : merge_entry (L ++ A) e = L ++ (A ++ [e]) := by
        simp only [merge_entry, hnf, missing_index]
        simp [hkeep]
      rw [hstep]
      have := ih (s + 1) (A ++ [e]) hmap' hnn' (by omega)
        (by
          intro a ha
          rcases List.mem_append.mp ha with ha | ha
          · have := hA a ha; omega
          · simp at ha; subst ha; refine ⟨by omega, by omega, he0⟩)
        hag'
      rw [merge_log] at this
      rw [this]
      have hyes : b + m ≤ nidx e := by omega
      simp [hyes]

theorem all_kept_of (old new : List Entry) (h : ∀ e ∈ old, kept_q new e = true) :
    all_kept_q old new = true := by
  unfold all_kept_q
  suffices ∀ acc : Bool, acc = true →
      List.foldl (fun (ok : Bool) (e : Entry) => if ok then kept_q new e else ok) acc old = true by
    exact this true rfl
  induction old with
  | nil => intro acc h; simpa using h
  | cons x xs ih =>
    intro acc hacc
    simp only [List.foldl, hacc, if_true]
    exact ih (fun e he => h e (by simp [he])) _ (h x (by simp))

theorem no_conflict_false (L es : List Entry) :
    List.foldl (fun (ok : Bool) (e : Entry) => if ok then agrees_q L e else ok) false es = false := by
  induction es with
  | nil => rfl
  | cons x xs ih => simpa [List.foldl] using ih

theorem agrees_of_no_conflict (L es : List Entry) (h : no_conflict_q L es = true) :
    ∀ e ∈ es, agrees_q L e = true := by
  unfold no_conflict_q at h
  induction es with
  | nil => simp
  | cons x xs ih =>
    simp only [List.foldl, if_true] at h
    by_cases hx : agrees_q L x = true
    · rw [hx] at h
      intro e he
      rcases List.mem_cons.mp he with rfl | he
      · exact hx
      · exact ih h e he
    · have hf : agrees_q L x = false := by simpa using hx
      rw [hf, no_conflict_false] at h
      contradiction

theorem kept_of_unique (L X : List Entry) (y : Entry) (hy : y ∈ L)
    (hu : ∀ z ∈ L, z.index = y.index → z = y) (hX : ∀ x ∈ X, x.index ≠ y.index) :
    kept_q (L ++ X) y = true := by
  have hf : entry_at (L ++ X) y.index = y := by
    rw [entry_at_eq, List.foldl_append, found_const X _ _ hX]
    exact found_unique L y.index y missing_entry rfl hu (Or.inl hy)
  simp [kept_q, hf]

/-- Every entry of a valid log survives appending entries with other indices. -/
theorem all_kept_append (L X : List Entry) (b m : Nat) (hL : L.map nidx = List.range' b m)
    (hLnn : ∀ x ∈ L, 0 ≤ x.index.toInt) (hX : ∀ x ∈ X, b + m ≤ nidx x) :
    all_kept_q L (L ++ X) = true := by
  have hnd : (L.map nidx).Nodup := hL ▸ List.nodup_range'
  apply all_kept_of
  intro y hy
  have hyl : nidx y < b + m := by
    have : nidx y ∈ List.range' b m := hL ▸ List.mem_map_of_mem hy
    rw [List.mem_range'_1] at this; omega
  apply kept_of_unique L X y hy
  · intro z hz hzy
    exact inj_of_nodup_map hnd hz hy (by simp [nidx, hzy])
  · intro x hx
    exact nidx_ne_of_index_ne (by have := hX x hx; omega)

theorem log_spec (L : List Entry) (h : log_ok_q L = true) :
    (∀ x ∈ L, 0 ≤ x.index.toInt) ∧ L.map nidx = List.range' (nidx L.head!) L.length := by
  obtain ⟨hnn, _, hmap⟩ := chain_spec L _ h
  exact ⟨hnn, hmap⟩

/-- AppendEntries on a valid log, whose prev entry exists, with a valid,
non-conflicting batch: every entry of the log survives the merge. -/
theorem merge_keeps (L es : List Entry) (prev : Int32)
    (hlog : log_ok_q L = true)
    (hmsg : contiguous_from_q es (prev + 1) = true)
    (hnc : no_conflict_q L es = true)
    (hex : (entry_at L prev).index ≠ -1) :
    all_kept_q L (merge_log L es) = true := by
  obtain ⟨hLnn, hL⟩ := log_spec L hlog
  -- prev is the index of an entry of L
  have hprev : ∃ p ∈ L, p.index = prev := by
    rcases found_result L prev missing_entry with h | ⟨hm, hi⟩
    · rw [entry_at_eq, h] at hex; exact absurd rfl hex
    · exact ⟨_, hm, hi⟩
  obtain ⟨p, hpL, hpi⟩ := hprev
  have hp0 : 0 ≤ p.index.toInt := hLnn p hpL
  have hpb : nidx L.head! ≤ nidx p := by
    have : nidx p ∈ List.range' (nidx L.head!) L.length := hL ▸ List.mem_map_of_mem hpL
    rw [List.mem_range'_1] at this; omega
  obtain ⟨hesnn, hhead, hesmap⟩ := chain_spec es _ hmsg
  -- the batch starts right after prev
  have hesmap' : es.map nidx = List.range' (nidx p + 1) es.length := by
    cases es with
    | nil => simp
    | cons e es' =>
      have he : e.index = prev + 1 := hhead e (by simp)
      have he0 : 0 ≤ e.index.toInt := hesnn e (by simp)
      have hs : (prev + 1).toInt = prev.toInt + 1 :=
        int32_succ_toInt (hpi ▸ hp0) (he ▸ he0)
      rw [hesmap, hs, ← hpi]
      congr 1
      simp only [nidx]; omega
  have := merge_spec L _ _ hL hLnn es (nidx p + 1) [] hesmap' hesnn (by omega)
    (by simp) (agrees_of_no_conflict L es hnc)
  simp only [List.append_nil] at this
  rw [this]
  exact all_kept_append L _ _ _ hL hLnn (fun x hx => by simp at hx; exact hx.2)

theorem all_kept_self (L : List Entry) (hlog : log_ok_q L = true) : all_kept_q L L = true := by
  obtain ⟨hLnn, hL⟩ := log_spec L hlog
  have := all_kept_append L [] _ _ hL hLnn (by simp)
  simpa using this
