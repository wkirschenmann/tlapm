### Unsound encoding of temporal formulas: argument order of coalesced symbols depends on declaration order

**Summary**

Before a proof obligation goes to a first-order backend (SMT, Zenon, Isabelle), the action front end (`src/frontend/coalesce.ml`) replaces each modal subformula (`[]`, `<>`, `~>`, `ENABLED`, `\cdot`, primes, `UNCHANGED`) with an opaque operator applied to the subformula's free variables.

The two parts of that encoding are computed independently:

- The operator's name (`coalesce` → `crypthash`) is the MD5 hash of the subformula printed with the names of its variables.
- Its arguments (`compute_vars`) are the free variables, collected in an `IxSet` and therefore ordered by De Bruijn index, which is declaration order.

So two occurrences of the same text get the same symbol, while the meaning of argument position *i* depends on the order in which the enclosing context declared the variables. A fact can then be instantiated with the variables swapped. As a result, tlapm proves a false lemma and fails a true one.

**Reproduction** (tlapm at 3d9a552, `--method smt`)

```tla
---- MODULE R16 ----
VARIABLE v
LEMMA L == ASSUME NEW a, NEW b, a = 1, b = 2
           PROVE  <>(v = <<a, b>>)
OMITTED
LEMMA Good == ASSUME NEW b, NEW a, a = 1, b = 2
              PROVE  <>(v = <<a, b>>)
BY L
LEMMA Bad == ASSUME NEW b, NEW a, b = 1, a = 2
             PROVE  <>(v = <<a, b>>)
BY L
====
```

```
tlapm --toolbox 0 0 --nofp --method smt R16.tla
```

| Lemma | Truth | Result |
|---|---|---|
| `Good` (follows from `L`) | true | **failed** |
| `Bad` (asserts `<>(v = <<2, 1>>)`) | false | **proved** |

The SMT file (kept with `--debug tempfiles`) shows the mismatch:

```
L    : ∀ a1 b1. a1 = 1 ⇒ b1 = 2 ⇒ hJTSG…(b1, a1, v)
Goal : hJTSG…(a, b, v)                   ; context: b = 1, a = 2
```

The first argument of `hJTSG…` is the second component of the tuple in `L`, and the first component in `Bad`. Instantiating `a1 := b`, `b1 := a` closes the goal.

Since the symbol is shared by every obligation containing the same text, the issue can be triggered by any proof that uses a temporal fact whose free constants or variables are declared in a different order than in the goal.

**Expected behavior**

Two occurrences of the same coalesced symbol must denote the same formula of their arguments: argument *i* must play the same role in both. `Bad` must not be provable from `L`, and `Good` should be.

**Proposed fix**

Order the arguments of a coalesced formula by first occurrence in a fixed traversal of the formula, instead of by De Bruijn index. In `vars_visitor`, collect the indices in a list in insertion order, without duplicates, instead of an `IxSet`:

```ocaml
val mutable vars = ref []   (* reversed order of first occurrence *)
...
vars := [];
self#expr (max_bound_idx, cx) e;
List.rev !vars
...
if not (List.exists (fun x -> match x.core with
                              | Ix k -> k = m | _ -> false) !vars)
then vars := (Ix m @@ e) :: !vars
```

With identical text, the names appear in the same positions, so argument *i* names the same position in the formula in every obligation. With this change on 3d9a552, `Good` is proved and `Bad` fails. The SMT encoding becomes `h(v, a1, b1)` for `L` and `h(v, a, b)` for the goal.

As defence in depth, the hashed text could also identify argument positions, for example by printing the free variables as `#1`, `#2`, … in argument order rather than by name. This prevents two formulas whose printed texts coincide but whose variables are bound differently from sharing a symbol.

Either change alters the encoding of every temporal obligation that has free variables, but not its fingerprint: the fingerprint is computed before coalescing. A result proved before the fix, such as the proof of `Bad`, is therefore still found in the fingerprint file and reported as proved (`already:true`) after the upgrade; only `--nofp` or `--cleanfp` shows the failure. The fix must also invalidate the stored results, for example by adding a version of the encoding to the fingerprint and incrementing it with each change of this kind. Our branch does this (`Fingerprints.encoding_version`), and every fingerprint changes once.

**Interaction with another bug**

This fix makes a separate soundness bug visible: a fact about a constant operator parameter can be instantiated with a temporal `LAMBDA` (see `issue-flex-lambda.md`). With the fix above and without a fix for that bug, Isabelle proves the false theorems of `issue355_substitutivity_congruence_flex_stest` and `issue355_substitutivity_forwarded_flex_stest`. Both fixes must be applied together.
