# Status of the changes on this branch

Every commit of this branch on top of tlaplus/tlapm 3d9a552, oldest
first.  The branch was then merged with upstream main at 342a744
(merge commit 6aefbc9); its base is now 342a744.

Upstream fixed #345 in Zenon's own sources (`zenon/ext_tla.ml`,
2ca4ef8).  Rebuild Zenon from this branch to get that fix: an older
Zenon binary still proves the false lemma of
`test/fast/regression/issue345_zenon_test.tla`.

Rule: a change that alters what a user observes must be covered by an
upstream issue that reports an observable bug with a TLA+ module that
reproduces it. A change with no observable effect may be kept without
an issue. When upstream fixes a bug, the local fix is removed in favour
of the upstream one.

Types: **perf**, output identical to upstream; **bugfix**, corrects a
bug; **tooling**, timing and differential oracles, off by default;
**docs**; **merge**.

| Change | Commit | Type | Issue | Issue text |
|---|---|---|---|---|
| Make clock accounting nestable | ae32600 | tooling | — | — |
| Host the named pipeline clocks | 59b5322 | tooling | — | — |
| Attribute generation, fingerprinting and fp saving to their clocks | eadecb1 | tooling | — | — |
| Reap finished provers early; refresh the deadline clock | 2025b9a | bugfix, perf | **none**: no TLA+ reproduction yet, upstream exposure not checked | — |
| Kill timed-out provers with SIGTERM, not SIGHUP | 80f183f | bugfix | #351 | `issue-sighup.md` (not filed: duplicate of #351) |
| Deque: cheaper `nth`, `first_n` and `equal` on rear-heavy deques | a07b7b4 | perf | — | — |
| Prune hidden definitions unreachable from the goal | ff8140c | perf | — | — |
| Prune unreferenced hidden facts from obligation contexts | aa843cb | perf | — | — |
| Reuse preparation work across obligations sharing a context prefix | ef13006 | perf | — | — |
| Prefix-resume cache for `Elab.normalize` | 7cbfa61 | perf | — | — |
| Differential oracle for the normalize cache | 52844df | tooling | — | — |
| Differential oracle for the level-annotation cache | f3476a7 | tooling | — | — |
| Pull tasks from a stream instead of a materialized list | 45c6298 | perf | — | — |
| Make ENABLED-axioms detection linear in context size | e2bcdba | perf | — | — |
| Resolve de Bruijn reference levels without slicing the context | 890e364 | perf | — | — |
| Memoize the two instances of each grammar rule | 291f937 | perf | — | — |
| Monomorphic pid equality, loop-based property lookups | ab6cda9 | perf | — | — |
| LSP: sorted obligation pool instead of per-step `RangeMap.partition` | 6dcb041 | perf | — | — |
| Ctx: logarithmic index lookup | 5d3aeee | perf | — | — |
| Smtlib: compile identifier-escaping regexes once | 564dc63 | perf | — | — |
| Subst: walk substitution spines in `app_ix` without allocating | 818f93e | perf | — | — |
| Skip identity rebuilds when flattening extracts nothing | cb15905 | perf | — | — |
| Emit obligation comments into solver files only when kept | 37fed85 | perf | — | — |
| Stop the level cache pinning one context per obligation | 724ef35 | perf | — | — |
| LSP: carry fingerprints positionally across versions, opt-in (`TLAPM_LSP_SCOPED`) | 712f70d | perf | — | — |
| Levels: constant-time de Bruijn lookups on large contexts | 0087a55 | perf | — | — |
| Visit: incremental `collect_identifiers` | 2e95b87 | perf | — | — |
| Levels: release the level cache of each elaborated module | 1a4907e | perf | — | — |
| Elab: share the elaboration of common unit prefixes between modules | 7f17311 | perf | — | — |
| Prepare all proof tasks before proving, as upstream does; fixes a regression of 45c6298, not an upstream bug | 658d6f2 | bugfix | not applicable | — |
| Subst: apply the shifts of crossed Bump layers once; trim level indexes | d9e286f | perf | — | — |
| Levels: memoize the result of the level computation per node | 7005d97 | perf | — | — |
| Fmt: print an application whose operator is an expression | 7c83411 | bugfix | #375 | not kept here |
| Start with a 16 MB minor heap | 44688d2 | perf | — | — |
| Anon: look hypotheses up by name in a persistent map | 38d6ab6 | perf | — | — |
| Deque: extend positional indexes instead of rebuilding them | 1c25c8f | perf | — | — |
| Elab: compose the substitutions of an instance's parameters | 1e037fb | perf | — | — |
| Coalesce: do not pass temporal LAMBDA arguments to the backends | 44c2114 | bugfix | to be filed | `issue-flex-lambda.md` |
| Coalesce: order the arguments of a coalesced formula by occurrence | 06c1c51 | bugfix | #376, and #310 | `issue-coalesce.md` |
| Levels: keep the node's properties when rebuilding 14 kinds of nodes | 5a83b92 | bugfix, no observable effect | none, on purpose | `issue-levels-binder.md` (not filed) |
| Add the texts of the issues reported upstream | eb50f24 | docs | — | — |
| Add a status table of the fixes carried by this branch | f4c92ce | docs | — | — |
| SIGTERM fix: mark it as local; add its issue text; this table | 5566a9f | docs | — | — |
| Status table: name the commit of the last row | f9ac952 | docs | — | — |
| Coalesce: put the arity of a coalesced symbol in its name | afcc12c | bugfix | to be filed | `issue-arity.md` |
| Status table: name the commit of the arity fix | 4465dae | docs | — | — |
| SIGTERM fix: cite upstream issue #351 | c8ef573 | docs | — | — |
| Issue index: name the arity fix; status table: name the #351 commit | f76eac7 | docs | — | — |
| Merge upstream main 342a744 | 6aefbc9 | merge | — | — |
| Status table: new base 342a744; issues still to be filed | 950a539 | docs | — | — |
| Add `doc/version-a-utiliser.md`, which version to use | 00f49b7 | docs | — | — |
| Prep caches: one normalize slot per kind; level cache reuses hypotheses that differ only in visibility | cc00b90 | perf | — | — |
| Version note: last code commit cc00b90; build with OCaml 5.5.2 | (this commit) | docs | — | — |

## Issues without a change on this branch

| Subject | Issue | Issue text | Status |
|---|---|---|---|
| Temporal lemmas apply only with the lemma's own parameter names (completeness) | to be filed | `issue-rename.md` | no fix |
| `compute_vars` and visible non-constant definitions | not to be filed: no observable effect, no TLA+ reproduction | `issue-coalesce-defn.md` | fix dropped |
