A coalesced operator has one arity.  In the step below, the formula
`[](v = y)` with `y := D` is coalesced in the hypothesis `L`, where `D` is
declared and passed as an argument, and in the goal, where `D` is a hidden
definition and is not.  The two uses must get two symbols, one per arity,
not one symbol with two arities, which Zenon reports and other backends
reject.  The step itself is not proved (doc/issues/issue-arity.md).
  $ tlapm --method zenon --nofp --debug tempfiles Arity.tla > out.txt 2>&1
  [3]
  $ grep -c 'inconsistent arities' out.txt
  0
  [1]
  $ grep -ho 'a_h[A-Z0-9]*unde_[0-9]a' .tlacache/Arity.tlaps/*.znn | sed 's/^a_h[A-Z0-9]*unde_//' | sort -u
  1a
  2a
