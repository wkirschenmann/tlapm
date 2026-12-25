---- MODULE coalesce_argument_order_test ----

\* Good follows from L with a and b declared in the other order: the
\* arguments of the symbol that <>(v = <<a, b>>) is coalesced to must not
\* depend on the order of declaration.

EXTENDS TLAPS

VARIABLE v

LEMMA L == ASSUME NEW a, NEW b, a = 1, b = 2
           PROVE  <>(v = <<a, b>>)
OMITTED

LEMMA Good == ASSUME NEW b, NEW a, a = 1, b = 2
              PROVE  <>(v = <<a, b>>)
BY L

==============================================
