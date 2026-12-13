import Init.Omega

/-- Double a natural number by adding it to itself. -/
def double (n : Nat) : Nat := 2 * n

/-- `double n` is equal to `n + n`. -/
theorem double_eq (n : Nat) : double n = n + n := by
  unfold double
  omega
