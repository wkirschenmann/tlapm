---- MODULE ENABLEDaxioms_primed_operator_application_test ----
(* The prime of a state-level operator applied to a constant used to make
   the printer fail, which aborted the whole module. *)
EXTENDS TLAPS

VARIABLE x

F(c) == x[c]
A(c) == x' = [x EXCEPT ![c] = 1]

THEOREM ASSUME NEW c, ENABLED <<A(c)>>_(F(c))
        PROVE ENABLED <<A(c)>>_(F(c))
  BY ENABLEDaxioms

THEOREM TRUE
  OBVIOUS
==============================================
