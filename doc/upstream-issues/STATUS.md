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
Files: each file the commit changes, with the lines it adds (+) and
removes (−), as `git show --numstat` counts them.
Upstream: what upstream has done about the change, checked on
22 December 2026 with upstream main at 342a744.  "no upstream
equivalent": upstream has no change with the same effect.  A row whose
upstream issue gets fixed is the next local change to remove.

Upstream reopened #345 on 18 December: Zenon no longer proves the false
lemma, but tlapm still reports an obligation proved when `tlapm -C`
rejects Zenon's proof.  This branch does not change that.

Updating from upstream: the branch is first rebased on the new upstream
main, on a new branch.  If the rebase does not apply cleanly, the
changes are rewritten from scratch on top of upstream instead of
resolving the conflicts commit by commit.

| Change | Commit | Type | Issue | Issue text | Upstream | Files (+/−) |
|---|---|---|---|---|---|---|
| Make clock accounting nestable | ae32600 | tooling | — | — | no upstream equivalent | `src/tlapm_lib.ml` +5 −4<br>`src/util/timing.ml` +28 −7<br>`src/util/timing.mli` +5 −2 |
| Host the named pipeline clocks | 59b5322 | tooling | — | — | no upstream equivalent | `src/tlapm_lib.ml` +3 −11<br>`src/util/timing.ml` +15 −0<br>`src/util/timing.mli` +15 −0 |
| Attribute generation, fingerprinting and fp saving to their clocks | eadecb1 | tooling | — | — | no upstream equivalent | `src/backend/fpfile.ml` +12 −6<br>`src/backend/prep.ml` +5 −1<br>`src/module/m_elab.ml` +4 −1<br>`src/tlapm_lib.ml` +2 −1 |
| Reap finished provers early; refresh the deadline clock | 2025b9a | bugfix, perf | **none**: no TLA+ reproduction yet, upstream exposure not checked | — | not reported | `src/backend/schedule.ml` +31 −0 |
| Kill timed-out provers with SIGTERM, not SIGHUP | 80f183f | bugfix | #351 | `issue-sighup.md` (not filed: duplicate of #351) | #351 open; no upstream fix | `src/system.ml` +12 −1 |
| Deque: cheaper `nth`, `first_n` and `equal` on rear-heavy deques | a07b7b4 | perf | — | — | no upstream equivalent | `src/util/deque.ml` +37 −27 |
| Prune hidden definitions unreachable from the goal | ff8140c | perf | — | — | no upstream equivalent | `src/backend/prep.ml` +75 −0 |
| Prune unreferenced hidden facts from obligation contexts | aa843cb | perf | — | — | no upstream equivalent | `src/backend/prep.ml` +27 −16 |
| Reuse preparation work across obligations sharing a context prefix | ef13006 | perf | — | — | no upstream equivalent | `src/backend/prep.ml` +165 −25 |
| Prefix-resume cache for `Elab.normalize` | 7cbfa61 | perf | — | — | no upstream equivalent | `src/backend/prep.ml` +117 −29<br>`src/expr.mli` +9 −0<br>`src/expr/e_elab.ml` +17 −8<br>`src/expr/e_elab.mli` +11 −0<br>`src/expr/e_levels.mli` +4 −0 |
| Differential oracle for the normalize cache | 52844df | tooling | — | — | no upstream equivalent | `src/backend/prep.ml` +38 −0 |
| Differential oracle for the level-annotation cache | f3476a7 | tooling | — | — | no upstream equivalent | `src/backend/prep.ml` +19 −1 |
| Pull tasks from a stream instead of a materialized list | 45c6298 | perf | — | — | no upstream equivalent | `src/backend/schedule.ml` +26 −2<br>`src/backend/schedule.mli` +8 −0<br>`src/tlapm_lib.ml` +23 −7 |
| Make ENABLED-axioms detection linear in context size | e2bcdba | perf | — | — | no upstream equivalent | `src/module/m_elab.ml` +26 −18 |
| Resolve de Bruijn reference levels without slicing the context | 890e364 | perf | — | — | no upstream equivalent | `src/expr/e_levels.ml` +57 −29 |
| Memoize the two instances of each grammar rule | 291f937 | perf | — | — | no upstream equivalent | `src/expr/e_parser.ml` +75 −21 |
| Monomorphic pid equality, loop-based property lookups | ab6cda9 | perf | — | — | no upstream equivalent | `src/util/property.ml` +43 −12 |
| LSP: sorted obligation pool instead of per-step `RangeMap.partition` | 6dcb041 | perf | — | — | no upstream equivalent | `lsp/lib/docs/proof_step.ml` +96 −11 |
| Ctx: logarithmic index lookup | 5d3aeee | perf | — | — | no upstream equivalent | `src/ctx.ml` +23 −2 |
| Smtlib: compile identifier-escaping regexes once | 564dc63 | perf | — | — | no upstream equivalent | `src/backend/smtlib.ml` +25 −7 |
| Subst: walk substitution spines in `app_ix` without allocating | 818f93e | perf | — | — | no upstream equivalent | `src/expr/e_subst.ml` +20 −10 |
| Skip identity rebuilds when flattening extracts nothing | cb15905 | perf | — | — | no upstream equivalent | `src/backend/prep.ml` +5 −1<br>`src/encode/n_flatten.ml` +6 −2 |
| Emit obligation comments into solver files only when kept | 37fed85 | perf | — | — | no upstream equivalent | `src/backend/prep.ml` +5 −1 |
| Stop the level cache pinning one context per obligation | 724ef35 | perf | — | — | no upstream equivalent | `src/backend/prep.ml` +4 −0<br>`src/expr.mli` +2 −0<br>`src/expr/e_levels.ml` +25 −1<br>`src/expr/e_levels.mli` +5 −0 |
| LSP: carry fingerprints positionally across versions, opt-in (`TLAPM_LSP_SCOPED`) | 712f70d | perf | — | — | no upstream equivalent | `lsp/lib/docs/doc_actual.ml` +19 −8<br>`lsp/lib/docs/proof_step.ml` +105 −8<br>`lsp/lib/docs/proof_step.mli` +2 −1 |
| Levels: constant-time de Bruijn lookups on large contexts | 0087a55 | perf | — | — | no upstream equivalent | `src/expr/e_levels.ml` +65 −2<br>`src/util/deque.ml` +96 −0<br>`src/util/deque.mli` +11 −0 |
| Visit: incremental `collect_identifiers` | 2e95b87 | perf | — | — | no upstream equivalent | `src/expr/e_visit.ml` +100 −1 |
| Levels: release the level cache of each elaborated module | 1a4907e | perf | — | — | no upstream equivalent | `src/expr.mli` +3 −0<br>`src/expr/e_levels.ml` +19 −0<br>`src/expr/e_levels.mli` +6 −0<br>`src/module/m_elab.ml` +6 −0 |
| Elab: share the elaboration of common unit prefixes between modules | 7f17311 | perf | — | — | no upstream equivalent | `src/backend/toolbox.ml` +2 −0<br>`src/errors.ml` +4 −1<br>`src/module.mli` +1 −0<br>`src/module/m_elab.ml` +287 −2<br>`src/module/m_elab.mli` +4 −0<br>`src/params.ml` +1 −0<br>`src/params.mli` +1 −0<br>`src/tlapm_lib.ml` +1 −0<br>`src/util/ext.ml` +6 −3<br>`src/util/ext.mli` +1 −0<br>`src/util/util.ml` +5 −0<br>`src/util/util.mli` +5 −0 |
| Prepare all proof tasks before proving, as upstream does; fixes a regression of 45c6298, not an upstream bug | 658d6f2 | bugfix | not applicable | — | not applicable: fixes a regression of this branch | `src/backend/prep.ml` +3 −0<br>`src/tlapm_lib.ml` +17 −18 |
| Subst: apply the shifts of crossed Bump layers once; trim level indexes | d9e286f | perf | — | — | no upstream equivalent | `src/expr/e_levels.ml` +6 −2<br>`src/expr/e_subst.ml` +17 −11<br>`src/util/deque.ml` +3 −4 |
| Levels: memoize the result of the level computation per node | 7005d97 | perf | — | — | no upstream equivalent | `src/expr/e_levels.ml` +90 −15 |
| Fmt: print an application whose operator is an expression | 7c83411 | bugfix | #375 | not kept here | #375 open; no upstream fix | `src/expr/e_fmt.ml` +14 −7<br>`test/fast/enabled_cdot/ENABLEDaxioms_primed_operator_application_test.tla` +17 −0 |
| Start with a 16 MB minor heap | 44688d2 | perf | — | — | no upstream equivalent | `src/tlapm.ml` +19 −0 |
| Anon: look hypotheses up by name in a persistent map | 38d6ab6 | perf | — | — | no upstream equivalent | `src/expr.mli` +2 −0<br>`src/expr/e_anon.ml` +133 −7<br>`src/expr/e_anon.mli` +6 −0<br>`src/module/m_elab.ml` +6 −8<br>`src/util/deque.ml` +24 −0<br>`src/util/deque.mli` +5 −0 |
| Deque: extend positional indexes instead of rebuilding them | 1c25c8f | perf | — | — | no upstream equivalent | `src/expr/e_constness.ml` +1 −1<br>`src/expr/e_levels.ml` +8 −64<br>`src/expr/e_t.ml` +83 −2<br>`src/expr/e_t.mli` +7 −0<br>`src/util/deque.ml` +96 −53<br>`src/util/deque.mli` +8 −7 |
| Elab: compose the substitutions of an instance's parameters | 1e037fb | perf | — | — | no upstream equivalent | `src/module/m_elab.ml` +83 −5 |
| Coalesce: do not pass temporal LAMBDA arguments to the backends | 44c2114 | bugfix | to be filed | `issue-flex-lambda.md` | not reported yet | `src/frontend/coalesce.ml` +24 −0<br>`test/soundness_tests/constant_operator_temporal_lambda_one_stest.tla` +22 −0<br>`test/soundness_tests/constant_operator_temporal_lambda_stest.tla` +22 −0 |
| Coalesce: order the arguments of a coalesced formula by occurrence | 06c1c51 | bugfix | #376, and #310 | `issue-coalesce.md` | #376 open; no upstream fix; upstream draft PR #354 adds tests for #376 and #310; #310 open | `src/frontend/coalesce.ml` +24 −4<br>`test/fast/regression/coalesce_argument_order_test.tla` +19 −0<br>`test/soundness_tests/coalesce_argument_order_stest.tla` +20 −0<br>`test/soundness_tests/issue310_enabled_binder_order_stest.tla` +0 −1 |
| Levels: keep the node's properties when rebuilding 14 kinds of nodes | 5a83b92 | bugfix, no observable effect | none, on purpose | `issue-levels-binder.md` (not filed) | not reported, on purpose | `src/expr/e_levels.ml` +49 −29 |
| Add the texts of the issues reported upstream | eb50f24 | docs | — | — | — | `doc/upstream-issues/README.md` +20 −0<br>`doc/upstream-issues/issue-arity.md` +73 −0<br>`doc/upstream-issues/issue-coalesce-defn.md` +56 −0<br>`doc/upstream-issues/issue-coalesce.md` +75 −0<br>`doc/upstream-issues/issue-flex-lambda.md` +97 −0<br>`doc/upstream-issues/issue-levels-binder.md` +59 −0<br>`doc/upstream-issues/issue-rename.md` +46 −0 |
| Add a status table of the fixes carried by this branch | f4c92ce | docs | — | — | — | `doc/upstream-issues/README.md` +2 −0<br>`doc/upstream-issues/STATUS.md` +22 −0 |
| SIGTERM fix: mark it as local; add its issue text; this table | 5566a9f | docs | — | — | — | `doc/upstream-issues/README.md` +2 −1<br>`doc/upstream-issues/STATUS.md` +64 −18<br>`doc/upstream-issues/issue-sighup.md` +51 −0<br>`src/system.ml` +6 −1 |
| Status table: name the commit of the last row | f9ac952 | docs | — | — | — | `doc/upstream-issues/STATUS.md` +1 −1 |
| Coalesce: put the arity of a coalesced symbol in its name | afcc12c | bugfix | to be filed | `issue-arity.md` | not reported yet | `doc/upstream-issues/STATUS.md` +2 −1<br>`src/frontend/coalesce.ml` +12 −0 |
| Status table: name the commit of the arity fix | 4465dae | docs | — | — | — | `doc/upstream-issues/STATUS.md` +1 −1 |
| SIGTERM fix: cite upstream issue #351 | c8ef573 | docs | — | — | — | `doc/upstream-issues/README.md` +1 −1<br>`doc/upstream-issues/STATUS.md` +3 −1<br>`doc/upstream-issues/issue-sighup.md` +5 −0<br>`src/system.ml` +2 −2 |
| Issue index: name the arity fix; status table: name the #351 commit | f76eac7 | docs | — | — | — | `doc/upstream-issues/README.md` +1 −1<br>`doc/upstream-issues/STATUS.md` +2 −1 |
| Merge upstream main 342a744 | 6aefbc9 | merge | — | — | — | upstream changes 3d9a552..342a744, not listed |
| Status table: new base 342a744; issues still to be filed | 950a539 | docs | — | — | — | `doc/upstream-issues/README.md` +5 −5<br>`doc/upstream-issues/STATUS.md` +15 −7 |
| Add `doc/version-a-utiliser.md`, which version to use | 00f49b7 | docs | — | — | — | `doc/upstream-issues/STATUS.md` +2 −1<br>`doc/version-a-utiliser.md` +45 −0 |
| Prep caches: one normalize slot per kind; level cache reuses hypotheses that differ only in visibility | cc00b90 | perf | — | — | no upstream equivalent | `doc/upstream-issues/STATUS.md` +2 −1<br>`src/backend/prep.ml` +64 −8 |
| Version note: last code commit cc00b90; build with OCaml 5.5.2 | 0d84c88 | docs | — | — | — | `doc/upstream-issues/STATUS.md` +2 −1<br>`doc/version-a-utiliser.md` +3 −1 |
| Version note: name cc00b90 as the last performance commit | 6ca73c5 | docs | — | — | — | `doc/version-a-utiliser.md` +1 −1 |
| Version note: OCaml 5.5.2 vs 5.1 peaks measured on the branch head | 8a5be36 | docs | — | — | — | `doc/version-a-utiliser.md` +1 −1 |
| Status table: list the files of each commit with their added and removed lines | 54de149 | docs | — | — | — | `doc/upstream-issues/STATUS.md` +60 −55 |
| Subst: constant-time substitution table for the cached `expand_defs` | ab445e3 | perf | — | — | no upstream equivalent | `src/backend/prep.ml` +36 −8<br>`src/expr.mli` +4 −0<br>`src/expr/e_subst.ml` +53 −0<br>`src/expr/e_subst.mli` +7 −0 |
| Prep: collect the identifiers of an obligation only when needed | ed1c785 | perf | — | — | no upstream equivalent | `src/backend/prep.ml` +9 −5 |
| Status table and version note: the two commits above | d375614 | docs | — | — | — | `doc/upstream-issues/STATUS.md` +4 −1<br>`doc/version-a-utiliser.md` +4 −4 |
| Elab: key the actplus recursion guard on context positions | 5426aca | perf | — | — | no upstream equivalent | `src/module/m_elab.ml` +9 −6 |
| Visit: return unchanged nodes from `map` instead of copies | e02d8f4 | perf | — | — | no upstream equivalent | `src/expr/e_visit.ml` +168 −84 |
| Status table and version note: the two commits above | 4f2c451 | docs | — | — | — | `doc/upstream-issues/STATUS.md` +4 −1<br>`doc/version-a-utiliser.md` +5 −4 |
| Final summary; upstream status of each change; update rule | (this commit) | docs | — | — | — | `doc/upstream-issues/STATUS.md` +78 −64<br>`doc/version-a-utiliser.md` +30 −0 |

## Issues without a change on this branch

| Subject | Issue | Issue text | Status |
|---|---|---|---|
| Temporal lemmas apply only with the lemma's own parameter names (completeness) | to be filed | `issue-rename.md` | no fix |
| `compute_vars` and visible non-constant definitions | not to be filed: no observable effect, no TLA+ reproduction | `issue-coalesce-defn.md` | fix dropped |
