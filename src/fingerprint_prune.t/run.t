A failure with `--prune` says nothing about a run without it, and conversely.
A proof holds in both cases.  `already:true` marks a result taken from the
fingerprints instead of a run of the prover.
  $ prove () {
  >   formula=$1; shift
  >   printf '%s\n' '---- MODULE Prune ----' 'EXTENDS Naturals' \
  >     'Z3T(X) == TRUE (*{ by (prover:"z33"; timeout:@) }*)' \
  >     "THEOREM $formula" 'BY Z3T(5)' '====' > Prune.tla
  >   tlapm --toolbox 0 0 "$@" Prune.tla 2>&1 \
  >     | grep -o -e 'status:proved' -e 'status:failed' -e 'already:true'
  > }
  $ prove '\A n \in Nat : n < n' --prune
  status:failed
  $ prove '\A n \in Nat : n < n' --prune
  status:failed
  already:true
  $ prove '\A n \in Nat : n < n'
  status:failed
  $ prove '\A n \in Nat : n < n'
  status:failed
  already:true
  $ prove '\A n \in Nat : n < n' --prune
  status:failed
  $ prove '\A n \in Nat : n < n + 1' --prune
  status:proved
  $ prove '\A n \in Nat : n < n + 1'
  status:proved
  already:true
  $ prove '\A n \in Nat : n < n + 2'
  status:proved
  $ prove '\A n \in Nat : n < n + 2' --prune
  status:proved
  already:true
