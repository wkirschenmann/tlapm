### Citing a theorem of an INSTANCE declared in a proof step ends tlapm with `Failure("Expr.Anon: 1EMPTY")` and no message

**Summary**

`BY D!Thm`, where `D` is an `INSTANCE` declared in a proof step, stops tlapm before any obligation with

```
tlapm ending abnormally with Failure("Expr.Anon: 1EMPTY")
```

and no other message. Nothing tells the user which citation is wrong. The definitions of such an instance can be used (`DEF D!Inv` works); only its theorems cannot be cited.

**Reproduction** (tlapm at 342a744)

```tla
---- MODULE Comp ----
EXTENDS Naturals
VARIABLE v
Inv  == v \in Nat
Next == v' = v + 1
THEOREM NextInv == Inv /\ [Next]_v => Inv'
  BY DEF Inv, Next
====
```

```tla
---- MODULE VecStep2 ----
EXTENDS Naturals
CONSTANT S
VARIABLE f
Loaded == INSTANCE Comp WITH v <- 0
TypeOK == f \in [S -> Nat]
THEOREM Lift == ASSUME NEW s \in S, TypeOK
                PROVE  [f'[s] = f[s] + 1]_(f[s]) => f'[s] \in Nat
<1> D == INSTANCE Comp WITH v <- f[s]
<1>1. D!Inv /\ [D!Next]_(f[s]) => D!Inv'  BY D!NextInv
<1>2. D!Inv  BY DEF TypeOK, D!Inv
<1>. QED BY <1>1, <1>2 DEF D!Inv, D!Next
====
```

```
tlapm --cleanfp --nofp --stretch 3 --threads 1 VecStep2.tla
```

(`Loaded` only makes tlapm load `Comp`: without it, tlapm stops earlier on `Module "Comp" unknown`.)

**Cause**

In `src/expr/e_anon.ml`, the lookup of a name with selectors fails on `D!NextInv`. Every failing branch prints `Operator "..." not found` with `Util.eprintf ~at:e`, records it with `Errors.set`, then raises `Failure`, except the branch for an empty selector list (`| [] ->`, `Expr.Anon: 1EMPTY`), which records the message but does not print it.

**Proposed fix**

Print the message in that branch as in the others:

```ocaml
| [] ->
    Util.eprintf ~at:e
        "Operator \"%s\" not found" pfx;
    Errors.set
        e (Printf.sprintf
            "Operator \"%s\" not found" pfx);
    failwith "Expr.Anon: 1EMPTY"
```

With it, the reproduction reports

```
File "./VecStep2.tla", line 10, characters 46-54:
Error: Operator "D!NextInv" not found
```

before ending. A further improvement would be to say that theorems of an instance declared in a proof step cannot be cited, and to suggest a module-level instance.
