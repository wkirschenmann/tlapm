------------ MODULE parameterized_instance_named_theorem_stest ------------

\* A named theorem of the instantiated module adds two hypotheses to its
\* context. When the instance has a parameter, the definitions that follow
\* the theorem were localized one position off, so that `z` below became
\* another symbol (`I!T`, or `I!Nat` with EXTENDS TLAPS). The theorem is
\* false: y = <<0, 1>> is a counterexample.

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
