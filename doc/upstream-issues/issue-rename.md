### Temporal lemmas apply only when the caller uses the lemma's own parameter names

**Summary**

A lemma whose parameters (`NEW`, `NEW STATE`) occur inside a temporal subformula cannot be used on an alpha-renamed instance of its statement, nor on an instance with concrete values for its parameters. This is a completeness limitation, not a soundness bug. It reproduces at 3d9a552, and it is not a regression: symbol names have been hashes of the formula's text since before 76e8b91.

**Reproduction** (tlapm at 3d9a552)

```tla
---- MODULE R17Renamed ----
EXTENDS Naturals, TLAPS, WellFoundedInduction
VARIABLE c
LEMMA L == ASSUME NEW D, NEW R, IsWellFoundedOn(R, D), NEW STATE m
           PROVE  <>[](m \in D) /\ <>[][(<<m', m>> \in R)]_m => <>[][FALSE]_m
OMITTED
THEOREM Renamed == ASSUME NEW D, NEW R, IsWellFoundedOn(R, D), NEW STATE mm
                   PROVE  <>[](mm \in D) /\ <>[][(<<mm', mm>> \in R)]_mm => <>[][FALSE]_mm
BY L
====
```

The theorem differs from `L` only by the name of one parameter, yet `BY L` fails, and so does `BY L, PTL`. The same happens when `D` and `R` are replaced by `Nat` and `OpToRel(<, Nat)`.

**Cause**

`Coalesce` replaces each temporal subformula with an opaque symbol named by the hash of the subformula's text, including the names of its variables. `<>[](m \in D)` in `L` and `<>[](mm \in D)` in the theorem therefore get different symbols. No backend can match them, whatever arguments they carry. With concrete values, `<>[](m \in Nat)` differs from `<>[](m \in D)` in the same way.

**Workaround**

At the call site, introduce definitions that carry the lemma's names, hide them, and cite `PTL` with the lemma:

```tla
<1> DEFINE m == mm
<1>. HIDE DEF m
<1>1. <>[](m \in D) /\ <>[][(<<m', m>> \in R)]_m => <>[][FALSE]_m
  BY L, PTL
```

This works because the texts coincide and LS4 receives atoms without arguments. It does not work with Zenon or SMT, which see the symbol with different arities (see the separate issue on coalesced symbols emitted with two arities). It also fails if the definition uses another name than the lemma's. The convention is easy to break: in our proofs, about 120 citations of generic temporal lemmas rely on it.

**Suggestions**

- *Alpha-renaming:* hash the text in which the arguments of the symbol are replaced by their positions (`#1`, `#2`, …), with the arguments listed in order of first occurrence (as proposed in #376). Alpha-equivalent formulas would then share the symbol and its argument order, and `R17Renamed` would be provable. We have not implemented this.
- *Concrete instances:* abstract the maximal constant-level subterms of a temporal formula as arguments of its symbol, so that `<>[](m \in Nat)` becomes an instance of `<>[](m \in D)`. This is the "smarter coalescing" that the comment above `coalesce` in `src/frontend/coalesce.ml` refers to.

If neither is planned, documenting the limitation and the workaround would help users who hit it.
