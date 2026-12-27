A failure under a Z3 resource budget says nothing about a time budget, and
conversely (doc/issues/issue-rlimit-cache.md).  `already:true` marks a result
taken from the fingerprints instead of a run of the prover.
  $ prove () {
  >   printf '%s\n' '---- MODULE Budget ----' 'EXTENDS Naturals' \
  >     'Z3T(X) == TRUE (*{ by (prover:"z33"; timeout:@) }*)' \
  >     "THEOREM $1" "BY $2" '====' > Budget.tla
  >   tlapm --toolbox 0 0 Budget.tla 2>&1 \
  >     | grep -o -e 'status:proved' -e 'status:failed' -e 'already:true'
  > }
  $ prove '\A n \in Nat : n < n + 1' 'Z3T("r0.00001")'
  status:failed
  $ prove '\A n \in Nat : n < n + 1' 'Z3T("r0.00001")'
  status:failed
  already:true
  $ prove '\A n \in Nat : n < n + 1' 'Z3T(5)'
  status:proved
A failure still stands for a smaller budget of the same kind.
  $ prove '\A n \in Nat : n < n' 'Z3T(5)'
  status:failed
  $ prove '\A n \in Nat : n < n' 'Z3T(2)'
  status:failed
  already:true
  $ prove '\A n \in Nat : n < n' 'Z3T(6)'
  status:failed
  $ prove '\A n \in Nat : n < n' 'Z3T("r1")'
  status:failed
  $ prove '\A n \in Nat : n < n' 'Z3T("r0.5")'
  status:failed
  already:true
