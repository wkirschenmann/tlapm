### Coalesced symbol emitted with two arities when a temporal formula mentions hidden definitions (Zenon crashes)

**Summary**

The same coalesced symbol can appear with two different arities in one obligation. Zenon then aborts with `uncaught exception File "prove.ml", line 215: Assertion failed` instead of reporting a failure.

The symbol name is the hash of the formula's text, and its arguments are the variables that `vars_visitor` collects. Hidden definitions are not collected (see the TODO in `vars_visitor`, `src/frontend/coalesce.ml`). A lemma `ASSUME NEW STATE m, ... PROVE <>[](m \in D)` therefore yields `h(m, D)`. A step whose `m` and `D` are hidden definitions with the same names yields `h` with no argument, under the same name.

**Reproduction** (tlapm at 3d9a552)

```tla
---- MODULE R17Hidden ----
EXTENDS Naturals, TLAPS, WellFoundedInduction
VARIABLE c
LEMMA L == ASSUME NEW D, NEW R, IsWellFoundedOn(R, D), NEW STATE m
           PROVE  <>[](m \in D) /\ <>[][(<<m', m>> \in R)]_m => <>[][FALSE]_m
OMITTED
THEOREM Hidden == ASSUME NEW x \in Nat
                  PROVE  <>[](c + x \in Nat) /\ <>[][(<<(c + x)', c + x>> \in OpToRel(<, Nat))]_(c + x)
                             => <>[][FALSE]_(c + x)
<1> DEFINE m == c + x
           R == OpToRel(<, Nat)
           D == Nat
<1>0. IsWellFoundedOn(R, D)
  BY NatLessThanWellFounded
<1>. HIDE DEF m, R, D
<1>1. <>[](m \in D) /\ <>[][(<<m', m>> \in R)]_m => <>[][FALSE]_m
  BY <1>0, L
<1>. QED BY <1>1 DEF m, R, D
====
```

```
tlapm --nofp --stretch 3 R17Hidden.tla < /dev/null
```

On step `<1>1`, Zenon aborts with the assertion failure. The Zenon input that tlapm generates (kept with `--debug tempfiles`, names shortened) is:

```
$hyp "a_CONSTANTunde_xunde_a_in" (TLA.in a_CONSTANTunde_xunde_a arith.N)
$hyp "v'67" (IsWellFoundedOn R D)
$hyp "v'68" (A. ((D_1) (A. ((R_1) (=> (IsWellFoundedOn R_1 D_1)
              (A. ((m_1) (=> (/\ (hJDXICWY… m_1 D_1) (hFYZGS7U… m_1 R_1))
                             (h2HLV4QM… m_1)))))))))
$goal (=> (/\ hJDXICWY… hFYZGS7U…) h2HLV4QM…)
```

`hJDXICWY…` (for `<>[](m \in D)`) has two arguments in `v'68` and none in the goal. Running Zenon alone on this file reproduces the crash.

Before 76e8b91, `compute_vars` always returned an empty list (the method filled the field `vars` but returned a local reference), so both occurrences had arity 0. Since 76e8b91, the arguments are collected, but only for declared variables and constants.

**Expected behavior**

tlapm should not emit one symbol with two arities. Zenon should report an ordinary failure on this step (or prove it, see below), not crash.

**Proposed fix**

*Minimal:* make the arity part of the coalesced name, so that the two occurrences become distinct symbols. In `coalesce_modal_visitor`:

```ocaml
let vars = compute_vars cx e in
let op = coalesce cx e in
let op = match op.core with
    | Opaque h when vars <> [] ->
        Opaque (h ^ "_" ^ string_of_int (List.length vars)) @@ op
    | _ -> op in
```

With this change on 3d9a552, the hypothesis uses `hJDXICWY…_2` and the goal `hJDXICWY…`. Zenon fails with `exhausted search space without finding a proof` instead of crashing. We have not run the test suite with this change.

*Complete:* address the TODO in `vars_visitor` by passing applications of hidden non-constant definitions as arguments, like declared variables. The goal would become `hJDXICWY…(m, D)`, an instance of the lemma with `m`, `D` and `R` bound to the hidden definitions, and step `<1>1` would be provable soundly. We have not implemented this.

**Note.** With a bounded `NEW x \in Nat`, the step is expected to fail since f8e0a45 (no necessitation under bounded `NEW`). With `NEW x, x \in Nat` and `BY <1>0, L, PTL`, it is proved. This report concerns only the inconsistent arity and the resulting crash.
