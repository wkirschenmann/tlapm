### ExpandENABLED stops on an assertion when the context holds a hidden function definition that applies an operator

**Summary**

With `ExpandENABLED`, tlapm ends abnormally with

```
File "src/expr/e_substitutive.ml", line 151, characters 20-26: Assertion failed
```

as soon as the obligation's context contains a hidden definition `F == [x \in S |-> e]` whose body applies an operator. The obligation does not need to use `F`.

**Reproduction** (tlapm at 342a744)

```tla
---- MODULE R4 ----
EXTENDS TLAPS
VARIABLE x
Op(n) == n
W == [s \in {1} |-> Op(x)]
THEOREM ENABLED (x' = x)
  BY ExpandENABLED
====
```

```
tlapm --nofp R4.tla
```

tlapm stops with the assertion failure above. With `BY ExpandENABLED DEF W` (W visible), or with `ENABLEDrules`, `ENABLEDaxioms` or `ENABLEDrewrites` instead of `ExpandENABLED`, it does not.

**Cause**

`Expr.Action.lambdify_action_operators#expand` runs `E_anon.anon` again on the elaborated sequent (`src/expr/e_action.ml`, `E_anon.anon#expr ([], cx) e_`). For a definition `F == [x \in S |-> e]`, `anon_sg#defn` checks whether `F` is recursive: it visits the body under a binder for `F` (`Visit.adj scx (Fresh (nm, ...))`), then tests whether index 1 occurs in it. On the first run the body is still named, so this is correct. On the second run, the body of a hidden definition is already indexed, and its indices are not shifted past the new binder: its first free reference (`Op` above) is taken for `F`. The definition becomes `CHOOSE W : W = [s \in {1} |-> W(Op)]`, with every free reference off by one. `E_substitutive` then finds `W` applied to an argument while `W` is declared as a constant, and stops on `shape_to_arity Shape_expr`.

We have only observed the crash. We have not checked whether a definition rewritten this way can reach the backends.

**Proposed fix**

In `anon_sg#defn`, shift the body past the binder before visiting it:

```ocaml
let op = self#expr nscx (app_expr (shift 1) op) in
```

A named body contains no free index, so the first run is unchanged. With this change the reproduction above is proved (2/2 obligations).
