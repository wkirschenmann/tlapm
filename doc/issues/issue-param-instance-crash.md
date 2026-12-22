# `naxs > #cx` crash on a parameterized INSTANCE of a module that instantiates a module with an ASSUME and a theorem

**Status:** to be filed.

**Version:** tlapm main at 342a744.

## Reproduction

`ParamInstanceCrash.tla`:

```tla
------------------------ MODULE ParamInstanceCrash ------------------------
---- MODULE Inner ----
CONSTANT S
ASSUME S # {}
THEOREM T == TRUE
====

---- MODULE Middle ----
CONSTANT S
VARIABLE x
N == INSTANCE Inner
Init == x = {}
====

CONSTANT S
VARIABLE y
J(z) == INSTANCE Middle WITH x <- y[z]

LEMMA \A z : J(z)!Init <=> y[z] = {}
BY DEF J!Init
=============================================================================
```

```
$ tlapm --cleanfp ParamInstanceCrash.tla
File "./ParamInstanceCrash.tla", line 10, characters 1-17 :
`Module.hyps_of_modunit`: naxs > #cx
 tlapm ending abnormally with File "src/errors.ml", line 73, characters 4-10: Assertion failed
```

**Expected:** the lemma is proved.
**Actual:** tlapm stops before proving anything.

The crash needs all of the following:
- the instance has a parameter (`J(z)`); with `J == INSTANCE Middle WITH x <- y[0]` there is no crash;
- `Middle` instantiates a module with an `ASSUME` (named or not);
- that module has a theorem after the `ASSUME`.

## Cause

In the `Theorem` case of `M_elab.localize` (src/module/m_elab.ml):
- `localize_axioms` puts the instantiated `ASSUME`s at the front of the theorem's context, and `naxs` counts them;
- with instance parameters, `lambdify` wraps the theorem's sequent in a `LAMBDA`, and the theorem is rebuilt as `{context = Deque.empty; active = e}`: the `ASSUME`s are now inside the `LAMBDA`;
- `naxs` is kept, so `M_t.hyps_of_modunit` tries to drop `naxs` hypotheses from an empty context and fails.

## Proposed fix

When the sequent is wrapped, the theorem has no context hypothesis left to drop: set `naxs` to 0.

```diff
--- a/src/module/m_elab.ml
+++ b/src/module/m_elab.ml
@@ let rec localize body body_len iname niargs iargs not_complained inst local =
           let e = lambdify e inst niargs in
-          let sq =
+          let (sq, naxs) =
             match e.core with
-            | Sequent sq -> sq
-            | _ -> {context = Deque.empty ; active = e}
+            | Sequent sq -> (sq, naxs)
+            | _ -> ({context = Deque.empty ; active = e}, 0)
           in
```

The `ASSUME`s stay as hypotheses inside the `LAMBDA`-wrapped theorem, so the exported fact is not strengthened. The theorems of a parameterized instance are hidden and cannot be cited anyway ("Instancing produces parametric theorems. Such theorems will be forcibly hidden and cannot be cited.").

With this change, the module above is accepted and its lemma is proved; the false `J(1)!Init => J(2)!Init` (in the same module) fails.

Related: #385, a different defect in the same function (a named theorem shifts the later units of a parameterized instance); the module above crashes with or without its fix.
