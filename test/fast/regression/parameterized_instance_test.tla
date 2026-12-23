------------------- MODULE parameterized_instance_test -------------------

\* Parameterized instances of modules that contain a named theorem, or an
\* instance of a module with an ASSUME. The first lemma failed because the
\* parameter was replaced by another symbol. Elaborating `J` stopped with
\* "Module.hyps_of_modunit: naxs > #cx".

EXTENDS Naturals

---- MODULE Slice ----
CONSTANT c
VARIABLE y
THEOREM T == TRUE
Init == y[c] = 0
====

---- MODULE InnerAssume ----
EXTENDS Naturals
CONSTANT S
ASSUME AS == S \in Nat
VARIABLE x
Init == x = 0
THEOREM T == TRUE
====

---- MODULE MiddleNested ----
CONSTANT S
VARIABLE x
N == INSTANCE InnerAssume
Init == x = 0
====

CONSTANT S, Xs
VARIABLE y
I(z) == INSTANCE Slice WITH c <- z
J(z) == INSTANCE MiddleNested WITH x <- y[z]

LEMMA \A z \in Nat : I(z)!Init <=> y[z] = 0
BY DEF I!Init

LEMMA \A z \in Xs : J(z)!Init <=> y[z] = 0
BY DEF J!Init

=============================================================================
