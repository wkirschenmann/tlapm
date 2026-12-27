# A failure cached under a Z3 resource budget hides a proof under a time budget

`Z3T("rN")` and `SMTT("rN")` set a resource budget instead of a timeout. The fingerprint file stores both kinds of budget as the same number, so a failure under a resource budget is compared with a budget in seconds, and tlapm does not retry an obligation that would be proved.

## Steps to reproduce

With upstream `b02ff33`, in a fresh directory:

```tla
---- MODULE BudgetSwitch ----
EXTENDS Naturals, TLAPS
THEOREM Main == \A n \in Nat : n < n + 1
BY Z3T("r0.00001")
====
```

1. `tlapm --toolbox 0 0 BudgetSwitch.tla`: the obligation fails, as expected with such a small budget.
2. Replace `Z3T("r0.00001")` with `Z3T(5)` and run the same command again.

**Expected:** Z3 is called with 5 seconds and proves the obligation.

**Actual:** `status:failed` with `already:true`: the old failure is reported and Z3 is not called.

With `--nofp`, step 2 proves the obligation.

## Cause

In `src/backend/fpfile.ml`, `meth_to_Vx` maps `Smt3 (_, Some r)` and `Z33 (_, Some r)` to `F (float_of_int r)`, and a time budget to `F seconds`. A failure is reused when its budget is at least the new one. Here, 30 resource units pass for more than 5 seconds.

## Possible fix

Store the kind of the budget, and reuse a failure only for a budget of the same kind. Failures already stored are ambiguous, so they should be tried again; stored proofs stay valid.
