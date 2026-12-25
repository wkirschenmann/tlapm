---- MODULE coalesce_argument_order_stest ----

\* Take v = <<1, 2>> forever.  L holds, but Bad requires v = <<2, 1>> at
\* some point.  Both <>(v = <<a, b>>) are coalesced to the same symbol;
\* its arguments must not depend on the order in which a and b are
\* declared.

EXTENDS TLAPS

VARIABLE v

LEMMA L == ASSUME NEW a, NEW b, a = 1, b = 2
           PROVE  <>(v = <<a, b>>)
OMITTED

LEMMA Bad == ASSUME NEW b, NEW a, b = 1, a = 2
             PROVE  <>(v = <<a, b>>)
BY L

==============================================
