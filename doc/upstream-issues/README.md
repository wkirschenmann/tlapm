# Issue texts for tlaplus/tlapm

Texts of the issues reported, or to be reported, to the upstream repository, kept with the
local fixes they describe. Rule: an issue reports a bug that a user can
observe, with a TLA+ module that reproduces it.

| File | Subject | Upstream | Local fix |
|---|---|---|---|
| `issue-sighup.md` | Timed-out provers keep running when tlapm is started under `nohup` | not filed: duplicate of #351 | 80f183f |
| `issue-coalesce.md` | Argument order of coalesced symbols depends on declaration order (unsound) | #376 | 06c1c51 |
| `issue-flex-lambda.md` | A fact about a constant operator parameter is instantiated with a temporal LAMBDA (unsound) | to be filed | 44c2114 |
| `issue-arity.md` | Coalesced symbol emitted with two arities; Zenon crashes | to be filed | afcc12c |
| `issue-rename.md` | Temporal lemmas apply only with the lemma's own parameter names (completeness) | to be filed | none |
| `issue-coalesce-defn.md` | `compute_vars` and visible non-constant definitions | not to be filed: no observable effect, no TLA+ reproduction | none |
| `issue-levels-binder.md` | `compute_level` gives 14 kinds of nodes the properties of a subexpression | not filed: no observable effect | 5a83b92 |

The printer crash on a primed operator applied to arguments is #375
(local fix 7c83411); its text is not kept here.

See `STATUS.md` for the status of every commit on this branch.

When upstream fixes one of these bugs, the local fix is removed in
favour of the upstream one.
