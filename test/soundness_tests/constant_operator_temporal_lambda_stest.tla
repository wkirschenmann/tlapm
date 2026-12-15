---- MODULE constant_operator_temporal_lambda_stest ----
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
