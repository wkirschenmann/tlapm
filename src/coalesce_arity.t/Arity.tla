---- MODULE Arity ----
VARIABLE v
Ap(F(_), x) == F(x)
LEMMA L == ASSUME NEW D PROVE Ap(LAMBDA y : [](v = y), D)
OMITTED
THEOREM TRUE
<1> DEFINE D == 1
<1> HIDE DEF D, Ap
<1>1. Ap(LAMBDA y : [](v = y), D) BY L
<1> QED OBVIOUS
====
