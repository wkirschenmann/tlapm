A result stored before a change of the encoding is not reused.
`fingerprints-342a744` is the fingerprint file that tlapm 342a744 wrote
for this module with `--method smt`.  That version coalesced the two
temporal formulas of `Bad` with their arguments in declaration order, and
proved the false lemma `Bad`.  The current encoding does not prove it,
and the stored success must not be found again.
  $ mkdir -p .tlacache/Upgrade.tlaps
  $ cp fingerprints-342a744 .tlacache/Upgrade.tlaps/fingerprints
  $ chmod u+w .tlacache/Upgrade.tlaps/fingerprints
  $ tlapm --method smt Upgrade.tla 2>&1 | grep -e '^\[ERROR\]' -e '^\[INFO\]: All'
  [ERROR]: Could not prove or check:
  [ERROR]: 1/2 obligations failed.
