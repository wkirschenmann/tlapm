----------- MODULE parameterized_instance_nested_theorem_stest -----------

\* Same as parameterized_instance_named_theorem_stest, where the named
\* theorem comes from an instance nested in the instantiated module.
\* The theorem is false: y = <<0, 1>> is a counterexample.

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
