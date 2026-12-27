This fork: faster tlapm, and fixes pending upstream
====================================================
This is a fork of [tlaplus/tlapm](https://github.com/tlaplus/tlapm), based on
upstream commit `b02ff33`.  Its `main` branch adds a short series of commits on
top of upstream, meant as inspiration for upstream: each commit does one thing.
The upstream README follows below, unchanged; see also the
[upstream README](https://github.com/tlaplus/tlapm/blob/main/README.md).

**Download.**  Each push to `main` rebuilds the rolling pre-release of this fork,
with the same tag and file names as upstream's.  To switch from upstream to this
fork, replace `tlaplus` with `wkirschenmann` in the download URL:

| Platform | Archive |
|---|---|
| Linux x86_64 | [`tlapm-1.6.0-pre-x86_64-linux-gnu.tar.gz`](https://github.com/wkirschenmann/tlapm/releases/download/1.6.0-pre/tlapm-1.6.0-pre-x86_64-linux-gnu.tar.gz) |
| Linux ARM64 | [`tlapm-1.6.0-pre-aarch64-linux-gnu.tar.gz`](https://github.com/wkirschenmann/tlapm/releases/download/1.6.0-pre/tlapm-1.6.0-pre-aarch64-linux-gnu.tar.gz) |
| macOS ARM64 | [`tlapm-1.6.0-pre-arm64-darwin.tar.gz`](https://github.com/wkirschenmann/tlapm/releases/download/1.6.0-pre/tlapm-1.6.0-pre-arm64-darwin.tar.gz) |

`main` is updated every two days when upstream or this fork has changed, and
the release follows.  When upstream changes the version of its rolling pre-release, the tag and
the file names change here too.  The macOS archive can be missing or older than the
Linux ones, when GitHub has no macOS runner available.  `tlapm --version` prints the
commit of the build.

The series, in order (`git log b02ff33..main`): first the bug fixes, then the
optimizations, roughly by decreasing gain, then the optional pruning.  The
optimizations were selected on samples of increasing size (`bench/samples`);
commits that build on one another are kept together.

**Bug fixes.**  The text of each upstream issue is in
[`doc/issues/`](doc/issues/README.md).  A local fix is dropped as soon as
upstream fixes the bug.

| # | Change | Bug | Issue |
|---|---|---|---|
| 1 | Count a named theorem as two hypotheses when localizing an instance | unsound: proves a false theorem | #385, `comment-385.md` |
| 2 | Drop no assumption from a parameterized instance's theorem | crash `naxs > #cx` | `issue-param-instance-crash.md` |
| 3 | Order the arguments of a coalesced formula by occurrence | unsound | #376, #310, `issue-coalesce.md` |
| 4 | Do not pass temporal LAMBDA arguments to the backends | unsound | `issue-flex-lambda.md` |
| 5 | Put the arity of a coalesced symbol in its name | Zenon crash | `issue-arity.md` |
| 6 | Shift the indexed body of a function definition under its own binder | assertion failure | `issue-expandenabled-fcn.md` |
| 7 | Print an application whose operator is an expression | printer crash | #375 |
| 8 | Kill timed-out provers with SIGTERM, not SIGHUP | provers outlive tlapm under `nohup` | #351, `issue-sighup.md` |
| 9 | Report an operator not found when no selector follows its name | `Expr.Anon: 1EMPTY` | `issue-anon-1empty.md` |
| 10 | Do not compare a resource budget with a timeout in the fingerprints | stale failure reported | `issue-rlimit-cache.md` |

**Optimizations.**  "Effect of removing it" is the increase observed when the
commit alone is removed from the series: the larger, the more the commit
matters.  "real" is a full proof with the real provers; "stub" uses provers that
record their input and always fail, so that every obligation is translated for
every prover, which overstates the cost of the translation.  Most figures come
from one run per version, with the reference measured again every three
versions; differences below 5 % are within the noise.  "—": later commits build
on this one, so that it cannot be removed alone.  Effects do not add up.

| # | Change | Group | Effect of removing it | Sample | Provers |
|---|---|---|---|---|---|
| 11 | Prep: keep the hypotheses rebuilt by find_meth shared across obligations | A | +184 % CPU | Sample7 | stub |
| 12 | Prep: reuse the level annotations of the context prefix shared with the previous obligation | A | — |  |  |
| 13 | Prep: resume expand_defs from the context prefix shared with the previous obligation | A | — |  |  |
| 14 | Subst: apply the shifts of crossed Bump layers once | A | — |  |  |
| 15 | Subst: constant-time substitution table for the cached expand_defs | A | — |  |  |
| 16 | Rewrite: constant-time substitution in elim_flex | A | +5 % CPU | Sample5 | stub |
| 17 | Prep: blank the hidden definitions that nothing visible reaches | A | +23 % CPU | Sample7 | stub |
| 18 | Prep: resume the normalization from the context prefix shared with the previous obligation | A | +64 % CPU | Sample7 | stub |
| 19 | Action: resume the frontend passes from the context prefix shared with the previous obligation | A | — |  |  |
| 20 | Action: blank the hidden facts first | A | +15 % CPU | Sample7 | real |
| 21 | Action: blank the hidden definition bodies before the prime passes | A | +17 % CPU | Sample3 | stub |
| 22 | SubstOp: do not annotate the bodies of hidden definitions | A | +14 % CPU | Sample3 | stub |
| 23 | Levels: stop the level cache pinning one context per obligation | B | — |  |  |
| 24 | Schedule: release each proof task once the scheduler pulls it | B | +60 % peak memory | Sample2 | stub |
| 25 | Levels: release the level cache of each elaborated module | B | — |  |  |
| 26 | Levels: memoize the result of the level computation per node | B | +50 % CPU | Sample6 | stub |
| 27 | Elab: key the actplus recursion guard on context positions |  | +5 % CPU | Sample4 | stub |
| 28 | Visit: return unchanged nodes from map instead of copies | C | — |  |  |
| 29 | Deque: cheaper nth, first_n and equal on rear-heavy deques | C | +28 % CPU | Sample7 | stub |
| 30 | Deque: walk the lists directly | C | +2 % CPU | Sample7 | real |
| 31 | Levels: resolve de Bruijn reference levels without slicing the context | D | — |  |  |
| 32 | Levels: constant-time de Bruijn lookups on large contexts | D | — |  |  |
| 33 | Deque: extend positional indexes instead of rebuilding them | D | +8 % CPU | Sample6 | real |
| 34 | Prep: collect the identifiers of an obligation only when needed | D | +59 % CPU | Sample7 | stub |
| 35 | Visit: incremental collect_identifiers | D | +17 % CPU | Sample6 | stub |
| 36 | Flatten: substitute the rest of the context once, not after every fact |  | +7 % CPU | Sample7 | real |
| 37 | Ctx: keep the printed names in one map |  | +7 % CPU | Sample7 | real |
| 38 | Smtlib: escape identifiers with a table |  | +55 % CPU | Sample7 | real |
| 39 | Smtlib: print the declarations of constants directly |  | +6 % CPU | Sample4 | stub |
| 40 | Elab: share the elaboration of common unit prefixes between modules |  | +77 % CPU | Sample7 | stub |
| 41 | Anon: look hypotheses up by name in a persistent map |  | +7 % CPU | Sample7 | real |
| 42 | Elab: skip lambdify when nothing needs it |  | +27 % CPU | Sample7 | real |
| 43 | Elab: look used identifiers up in a set |  | +10 % CPU | Sample6 | stub |
| 44 | Start with a 192 MB minor heap |  | +12 % CPU | Sample7 | real |
| 45 | Pltl: blank the hidden definitions and facts |  | +46 % CPU | Sample7 | real |
| 46 | Subst: drop an assertion that is quadratic in the context size |  | +28 % CPU | Sample7 | real |
| 47 | Elab: make ENABLED-axioms detection linear in context size |  | +7 % CPU | Sample7 | real |
| 48 | Property: monomorphic pid equality, loop-based lookups |  | +6 % CPU | Sample7 | real |

The groups were measured when they were selected, each against the series
without it at that point (stub provers):

| Group | Commits | Sample | CPU | Peak memory |
|---|---|---|---|---|
| A: work shared between consecutive obligations | 11–22 | Sample1 | −83 % | −91 % |
| B: level cache | 23–26 | Sample2 | −49 % | −73 % |
| C: visits and deques | 28–30 | Sample2 | −46 % | −20 % |
| D: context lookups and identifiers | 31–35, without 33 | Sample2 | −36 % | not recorded |

**Pruning.**  #49 drops the hidden definitions and facts that the goal does not
reach.  It is off by default and `--prune` turns it on.  Full proofs with the
real provers, every obligation proved (Sample7: mean of two runs; Sample5: one
run, without `bench/samples/Sample5/provers.patch`):

| Sample | Wall time, default | Wall time, `--prune` | tlapm CPU, default | tlapm CPU, `--prune` |
|---|---|---|---|---|
| Sample5 | 220 s | 175 s | 116 s | 71 s |
| Sample7 | 66 s | 44 s | 61 s | 39 s |

It removes unused declarations from the prover input and renumbers Zenon labels,
without changing the formulas, but z3 is sensitive to that text and one proof of
`examples/Bakery.tla` fails with it.  A stored failure is therefore reused only
under the same option; proofs are reused in both cases.

**Fork only.**  "CI: publish the rolling pre-release from this fork" makes the
release workflow work without upstream's repository variables, and documents the
download URLs above.  It changes nothing in tlapm, but the releases of this fork
depend on it: keep it when the series is rebased on upstream.

Fixes #3, #4 and #5 change the encoding of some obligations after their
fingerprint is computed.  So that a proof stored by an earlier tlapm is
not reused, they add a version of the encoding to every fingerprint
(`Fingerprints.encoding_version`): every fingerprint differs from
upstream's, and the first run after the upgrade proves everything again.

By default, every optimization leaves the obligations, their status, the
fingerprints and the text sent to the provers as the fixes have them.

The TLA⁺ Proof System
=====================
[![Build & Test](https://github.com/tlaplus/tlapm/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/tlaplus/tlapm/actions/workflows/ci.yml)

This repository hosts what is collectively called the TLA⁺ Proof System, or TLAPS.
It consists of the TLA⁺ Proof Manager `tlapm` that interprets TLA⁺ proofs & manages their state, as well as interfaces to automatic backend provers such as [SMT](https://en.wikipedia.org/wiki/Satisfiability_modulo_theories) solvers like [Z3](https://github.com/Z3Prover/z3), the [tableau](https://en.wikipedia.org/wiki/Method_of_analytic_tableaux) prover [Zenon](https://github.com/zenon-prover/zenon), the [Isabelle](https://isabelle.in.tum.de/)/TLA⁺ object logic, and the LS4 decision procedure for [propositional temporal logic](https://plato.stanford.edu/entries/logic-temporal/).

TLAPS development is managed by the [TLA⁺ Foundation](https://foundation.tlapl.us/).
For documentation, see http://proofs.tlapl.us.
For information on TLA⁺ generally, see http://tlapl.us.

Installation & Use
------------------
Past versioned releases can be downloaded from the [GitHub Releases page](https://github.com/tlaplus/tlapm/releases).
For the latest development version, download the builds attached to the [1.6.0 rolling pre-release](https://github.com/tlaplus/tlapm/releases/tag/1.6.0-pre) or follow the instructions in [`DEVELOPING.md`](DEVELOPING.md) to build TLAPS from source.

Once TLAPS is installed, run `tlapm --help` to see documentation of the various command-line parameters.
Check the proofs in a simple example spec in this repo by running:
```sh
tlapm examples/Euclid.tla
```
Documentation is hosted at http://proofs.tlapl.us, or can be viewed locally from this repository starting at [`doc/web/index.html`](doc/web/index.html).

Developing & Contributing
-------------------------
For instructions on building & testing TLAPS as well as setting up a development environment, see [DEVELOPING.md](DEVELOPING.md).

We welcome your contributions to this open source project!
TLAPS is used in safety-critical systems, so we have a contribution process in place to ensure quality is maintained; read [CONTRIBUTING.md](CONTRIBUTING.md) before beginning work.

Authors
-------
The following people were instrumental in creating TLAPS:
- [Kaustuv Chaudhuri](https://chaudhuri.info/) (@[chaudhuri](https://github.com/chaudhuri))
- Denis Cousineau
- [Damien Doligez](http://cambium.inria.fr/~doligez/) (@[damiendoligez](https://github.com/damiendoligez))
- [Leslie Lamport](https://lamport.azurewebsites.net/) (@[xxyzzn](https://github.com/xxyzzn))
- [Tomer Libal](https://tomer.libal.info/) (@[shaolintl](https://github.com/shaolintl))
- [Stephan Merz](https://members.loria.fr/Stephan.Merz/) (@[muenchnerkindl](https://github.com/muenchnerkindl))
- [Jean-Baptiste Tristan](https://jtristan.github.io/) (@[jtristan](https://github.com/jtristan))
- [Hernán Vanzetto](https://www.cs.yale.edu/homes/vanzetto/) (@[hvanz](https://github.com/hvanz))

License & Copyright
-------------------
Copyright © 2008 INRIA & Microsoft Corporation  
Copyright © 2023 Linux Foundation

Licenses:
- Main codebase licensed under [2-Clause BSD](LICENSE)
- Contents of [`translate`](translate) directory licensed under LGPL2.1+LE

