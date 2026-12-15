---- MODULE constant_operator_temporal_lambda_one_stest ----
EXTENDS Naturals, TLAPS
VARIABLE x

Ap(F(_), a) == F(a)

LEMMA ApX == ASSUME NEW F(_) PROVE Ap(F, x) <=> F(x)
BY DEF Ap

LEMMA ApOne == ASSUME NEW F(_) PROVE Ap(F, 1) <=> F(1)
BY DEF Ap

LEMMA ApXX == Ap(LAMBDA y : [](x = y), x)
<1>1. x = x OBVIOUS
<1> QED BY <1>1, PTL DEF Ap

\* False: take x = 1 initially and x = 0 afterwards.
\* Ap(LAMBDA y : [](x = y), 1) is [](x = 1).
THEOREM ASSUME x = 1 PROVE Ap(LAMBDA y : [](x = y), 1)
<1> HIDE DEF Ap
<1> QED BY ApXX, ApOne, ApX
====
