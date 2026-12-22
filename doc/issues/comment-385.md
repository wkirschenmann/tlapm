# Comment proposed for #385

**Status:** to be posted as a comment on #385.

---

I can confirm this on main at 342a744, and the fix suggested in the issue works. Here is a patch:

```diff
--- a/src/module/m_elab.ml
+++ b/src/module/m_elab.ml
@@ let rec localize body body_len iname niargs iargs not_complained inst local =
           let prf = Omitted (Elsewhere (Util.get_locus mu)) @@ mu in
           let mu = Theorem (nm, sq, naxs, prf, prf_orig, summ) @@ mu in
-          localize (mu :: body) (body_len + 1) iname niargs iargs
+          (* A named theorem adds two hypotheses (`M_t.hyp_size`). *)
+          localize (mu :: body) (body_len + hyp_size mu) iname niargs iargs
             not_complained inst local mus
```

With it:
- the reproduction in the issue fails as expected (`[ERROR]: 1/1 obligation failed.`, instead of `All 1 obligation proved.`);
- `I(1)!Init => I(2)!Init` (false) fails and `\A z \in Nat : I(z)!Init <=> y[z] = 0` (true) is proved, where `I(z) == INSTANCE M WITH c <- z` and `M` has a named theorem before `Init == y[c] = 0`. The same holds when the named theorem comes from `EXTENDS TLAPS`, or from an `INSTANCE` nested in `M`. Before the patch, the false one is proved and the true one fails, because the expansion of `I!Init(z)` reads `y[I!T] = 0` (`y[I!Nat] = 0` with `EXTENDS TLAPS`);
- instances without parameters are unaffected: `resub_for` is the identity when there are no instance arguments, whatever `body_len`.

Regression tests (both prove their false theorem without the patch):

`test/soundness_tests/parameterized_instance_named_theorem_stest.tla`
```tla
------------ MODULE parameterized_instance_named_theorem_stest ------------
EXTENDS Naturals

---- MODULE M ----
CONSTANT c
VARIABLE y
THEOREM T == TRUE
Init == y[c] = 0
====

VARIABLE y
I(z) == INSTANCE M WITH c <- z

THEOREM I(1)!Init => I(2)!Init
BY DEF I!Init
=============================================================================
```

`test/soundness_tests/parameterized_instance_nested_theorem_stest.tla`
```tla
----------- MODULE parameterized_instance_nested_theorem_stest -----------
EXTENDS Naturals

---- MODULE Inner ----
CONSTANT S
THEOREM T == TRUE
====

---- MODULE Middle ----
CONSTANT S
VARIABLE x
N == INSTANCE Inner
Init == x = 0
====

CONSTANT S
VARIABLE y
I(z) == INSTANCE Middle WITH x <- y[z]

THEOREM I(1)!Init => I(2)!Init
BY DEF I!Init
=============================================================================
```

With the patch, `do_soundness_tests` (including these two) and `do_tests fast` pass.

While testing this, I hit a separate crash in the same function (`Module.hyps_of_modunit: naxs > #cx` on a parameterized instance of a module that instantiates a module with an `ASSUME` and a theorem). It happens with or without this patch; I will file it separately.
