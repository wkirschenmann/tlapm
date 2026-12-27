# Issue texts for tlaplus/tlapm

Texts of the issues reported, or to be reported, to the upstream repository,
kept with the local fixes they describe.  Rule: an issue reports a bug that a
user can observe, with a TLA+ module that reproduces it.  A local fix is
dropped as soon as upstream fixes the bug, in favour of the upstream fix.

| File | Subject | Upstream | Local fix (`git log --grep`) |
|---|---|---|---|
| `comment-385.md` | A named theorem of a parameterized instance proves a false theorem | comment on #385 | "count a named theorem as two hypotheses" |
| `issue-param-instance-crash.md` | `Module.hyps_of_modunit: naxs > #cx` on a parameterized instance | to be filed | "drop no assumption from a parameterized instance" |
| `issue-coalesce.md` | Argument order of coalesced symbols depends on declaration order (unsound) | #376, #310 | "order the arguments of a coalesced formula" |
| `issue-flex-lambda.md` | A fact about a constant operator parameter is instantiated with a temporal LAMBDA (unsound) | to be filed | "do not pass temporal LAMBDA arguments" |
| `issue-arity.md` | Coalesced symbol emitted with two arities; Zenon crashes | to be filed | "put the arity of a coalesced symbol in its name" |
| `issue-expandenabled-fcn.md` | ExpandENABLED stops on an assertion with a hidden function definition | to be filed | "shift the indexed body of a function definition" |
| — | Printer crash on an application whose operator is an expression | #375 | "print an application whose operator is an expression" |
| `issue-sighup.md` | Timed-out provers keep running when tlapm is started under `nohup` | not filed: duplicate of #351 | "Kill timed-out provers with SIGTERM" |
| `issue-anon-1empty.md` | `Failure("Expr.Anon: 1EMPTY")` when citing a theorem of an INSTANCE declared in a proof step | to be filed | "report an operator not found" |
| `issue-rlimit-cache.md` | A failure cached under a Z3 resource budget hides a proof under a time budget | to be filed | "do not compare a resource budget with a timeout" |
| `issue-rename.md` | Temporal lemmas apply only with the lemma's own parameter names (completeness) | to be filed | none |
| `issue-levels-binder.md` | `compute_level` gives 14 kinds of nodes the properties of a subexpression | not filed: no observable effect | none |
| `issue-coalesce-defn.md` | `compute_vars` and visible non-constant definitions | not filed: no observable effect | none |
