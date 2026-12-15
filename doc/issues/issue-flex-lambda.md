### Unsound: a fact about a constant operator parameter is instantiated with a temporal LAMBDA

**Summary**

A lemma `ASSUME NEW F(_) PROVE ...` holds for constant-level operators `F`. In the first-order encoding sent to the backends, nothing prevents the prover from instantiating `F` with a `LAMBDA` whose body is temporal. After beta-reduction, a flexible expression lands in a position that the coalesced temporal formula treats as a rigid value. tlapm then proves false theorems.

This is the same family as #355. The tests `issue355_substitutivity_*_flex_stest` exercise this pattern. They pass today only because no backend finds the proof for those exact statements: Isabelle accepts a three-line manual proof of the obligation that tlapm generates for `issue355_substitutivity_congruence_flex_stest`. Small variants are proved automatically. Also, the argument-order fix proposed in #376 makes Isabelle find the proofs of `issue355_substitutivity_congruence_flex_stest` and `issue355_substitutivity_forwarded_flex_stest` on its own, so both fixes need to land together.

**Reproduction** (tlapm at 3d9a552, default methods)

```tla
---- MODULE FlexArg ----
EXTENDS TLAPS
VARIABLES x, z

Ap(F(_), a) == F(a)

LEMMA ApX == ASSUME NEW F(_) PROVE Ap(F, x) <=> F(x)
BY DEF Ap

LEMMA ApZ == ASSUME NEW F(_) PROVE Ap(F, z) <=> F(z)
BY DEF Ap

LEMMA ApXX == Ap(LAMBDA y : [](x = y), x)
<1>1. x = x OBVIOUS
<1> QED BY <1>1, PTL DEF Ap

\* False: x = 1 initially and 0 afterwards, z = 1 forever.
\* The goal is [](x = z).
THEOREM ASSUME x = 1, z = 1 PROVE Ap(LAMBDA y : [](x = y), z)
<1> HIDE DEF Ap
<1> QED BY ApXX, ApZ, ApX
====
```

Result: `All 10 obligations proved.` The final step is proved by Zenon.

The three lemmas are valid: two unfold the definition of `Ap`, and one is `[](x = x)`. The theorem is false: in a behavior where `x` is 1 and then 0 while `z` stays 1, the hypotheses hold initially but `[](x = z)` does not.

The same happens with `ASSUME x = 1 PROVE Ap(LAMBDA y : [](x = y), 1)` if `ApZ` is replaced by `ASSUME NEW F(_) PROVE Ap(F, 1) <=> F(1)`.

**Cause**

In the obligation of the last step, `[](x = y)` is coalesced to `h(y, x)`, and `Ap` is kept as an operator taking the `LAMBDA` as a term (Isabelle syntax):

```
ApXX : hR(λy. h(y, x), x)
ApX  : ∀F. hR(F, x) ⇔ F(x)
ApZ  : ∀F. Ap(F, z) ⇔ F(z)            (similar)
goal : hT(λy. h(y, x), z)
```

Instantiating `F := λy. h(y, x)` gives `h(x, x)` from `ApXX`, and the goal reduces to `h(z, x)`. With `x = 1` and `z = 1`, both are `h(1, 1)`.

The step `F := λy. h(y, x)` is the unsound one. `ApX` holds for constant `F`, but `LAMBDA y : [](x = y)` is temporal. In TLA+, `Ap(LAMBDA y : [](x = y), x)` is `[](x = x)`, a formula in which `x` keeps varying. In the encoding, it becomes `h(x, x)`, a statement about the current value of `x`. Equalities between current values can then be substituted under `[]`.

**Proposed fix**

Do not let an operator argument of non-constant level reach the backends as a term. In `coalesce_modal_visitor` (`src/frontend/coalesce.ml`), coalesce the whole application when one of its arguments is a `LAMBDA` of non-constant level, as is already done for modal operators:

```ocaml
| Apply ({core = Ix _}, args) when List.exists
        (fun a -> match a.core with
            | Lambda _ ->
                let a = Expr.Levels.compute_level cx a in
                Expr.Levels.get_level a > 0
            | _ -> false) args ->
    (* An operator argument of non-constant level must not reach the
    backends as a term: a fact about a constant operator parameter
    (`NEW F(_)`) could be instantiated with it.  Coalesce the whole
    application. *)
    let vars = compute_vars cx e in
    let op = coalesce cx e in
    begin match vars with
    | [] -> op
    | _ -> Apply (op, vars) @@ e
    end
```

With this change on 3d9a552, the obligation becomes:

```
ApXX : h1(x)
ApX  : ∀F. hR(F, x) ⇔ F(x)
ApZ  : ∀F. hP(F, z) ⇔ F(z)
goal : h2(z, x)
```

No `LAMBDA` is left for `F`, and the false theorem fails, as does its variant with `1`. The other obligations are still proved.

This rule gives up uses of lemmas about constant operator parameters with temporal `LAMBDA` arguments. Those uses are not justified in TLA+, since a `NEW F(_)` lemma only covers constant operators. Proofs that need such a step have to unfold the definition instead.

**Validation of the fix** (on 3d9a552)

- `test/TOOLS/do_tests`: 296/296 tests pass.
- `test/TOOLS/do_soundness_tests`: 146 tests, no failure.
- All 349 test modules run with `--nofp`: every obligation has the same status and prover as without the fix.
