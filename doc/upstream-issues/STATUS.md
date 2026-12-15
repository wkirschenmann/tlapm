# Status of the fixes on this branch

Fixes carried by this branch on top of tlaplus/tlapm 3d9a552, oldest
first. Performance-only commits are not listed: their output is
identical to upstream's.

Rule: a fix that changes what a user observes must be covered by an
upstream issue, with a TLA+ module that reproduces the bug. A fix with
no observable effect may be kept without an issue. When upstream fixes
a bug, the local fix is removed in favour of the upstream one.

| Fix | Commit | Observable effect | Upstream issue | Status |
|---|---|---|---|---|
| Kill timed-out provers with SIGTERM instead of SIGHUP; under `nohup`, timed-out provers kept running | 80f183f | yes: leaked provers, time and memory | **none** | merged, issue text to write |
| Prepare all proof tasks before proving, as upstream does; fixes a regression of this branch (45c6298), not an upstream bug | 658d6f2 | restores upstream's output | not applicable | merged |
| Print an application whose operator is an expression ("Cannot print this") | 7c83411 | yes: the module is no longer aborted | #375 | merged |
| Coalesce: do not pass temporal LAMBDA arguments to the backends | 44c2114 | yes: a false theorem is no longer proved | filed (`issue-flex-lambda.md`) | merged |
| Coalesce: order the arguments of a coalesced formula by occurrence | 06c1c51 | yes: a false theorem is no longer proved; `issue310_enabled_binder_order_stest` now fails as intended | #376 (and #310) | merged |
| Levels: keep the node's properties when rebuilding 14 kinds of nodes | 5a83b92 | none: backend inputs, fingerprints and outputs identical over the 349 test modules | none, on purpose (`issue-levels-binder.md`) | merged |
| Coalesced symbol carries its arity in its name | — | yes: Zenon fails cleanly instead of crashing | filed (`issue-arity.md`) | ready, not merged |
| `compute_vars`: shift the expression of a visible definition | — | none: the code is not reached | filed (`issue-coalesce-defn.md`), to be closed | dropped |
| Temporal lemmas do not apply after renaming a parameter (completeness) | — | yes: the proof fails | filed (`issue-rename.md`) | no fix |
