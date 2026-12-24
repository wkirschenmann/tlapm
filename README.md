This fork: faster tlapm, and fixes pending upstream
====================================================
This is a fork of [tlaplus/tlapm](https://github.com/tlaplus/tlapm), based on
upstream commit `342a744`.  Its `main` branch adds a short series of commits on
top of upstream, meant as inspiration for upstream: each commit does one thing
and can be taken on its own.  The upstream README follows below, unchanged; see
also the [upstream README](https://github.com/tlaplus/tlapm/blob/main/README.md).

The series, in order (`git log 342a744..main`): first the bug fixes, then
the optimizations in the order in which they were selected.  The
optimizations were selected one at a time, on samples of increasing size
(`bench/samples`): on each sample, memory reductions first, then speed-ups;
each one was kept only if it gained enough on top of the ones already kept.
The gain of each optimization is therefore measured against the previous
commit of the series, on the sample where it was selected.  Gains on
different samples do not compare.  Two fixes (#6 and #9) were added during
the selection; they were absent from the measurements of #10 to #23.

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

**Optimizations.**  CPU time of tlapm, preparation only
(`--noproving --nofp`), mean of two runs or more; peak resident memory of
tlapm.  "with #n": measured together with commit #n.  Each commit message
gives every run.  #16 and #17 were measured in the same round, both
against #15.

| # | Change | Kind | Sample | CPU before (s) | CPU after (s) | Gain | Peak before | Peak after |
|---|---|---|---|---|---|---|---|---|
| 10 | Stop the level cache pinning one context per obligation | memory | Sample1 | with #11 | | | | |
| 11 | Release each proof task once the scheduler pulls it | memory | Sample1 | 41.3 | 45.0 | peak −92 % (with #10) | 1.39 GiB | 0.11 GiB |
| 12 | Reuse the level annotations of the shared context prefix | speed | Sample1 | 36.4 | 17.2 | −53 % | 111 MiB | 107 MiB |
| 13 | Keep the hypotheses rebuilt by find_meth shared | memory | Sample1 | 14.6 | 13.7 | peak −16 % | 108 MiB | 91 MiB |
| 14 | Resume `expand_defs` from the shared context prefix | speed | Sample1 | 16.6 | 14.4 | −13 % |  |  |
| 15 | Resume the normalization from the shared context prefix | speed | Sample1 | 14.4 | 11.7 | −18 % |  |  |
| 16 | Release the level cache of each elaborated module | memory | Sample1 | 5.15 | 5.08 | peak −5 % | 91 MiB | 87 MiB |
| 17 | Start with a 16 MB minor heap | speed | Sample1 | 5.15 | 3.47 | −33 % (against #15) | 91 MiB | 99 MiB |
| 18 | Cheaper `nth`, `first_n` and `equal` on rear-heavy deques | speed | Sample2 | 190.1 | 113.5 | −40 % | 441 MiB | 425 MiB |
| 19 | Key the actplus recursion guard on context positions | speed | Sample2 | with #20 | | | | |
| 20 | Return unchanged nodes from `map` instead of copies | speed | Sample2 | 113.5 | 87.2 | −23 % (with #19) | 425 MiB | 399 MiB |
| 21 | Apply the shifts of crossed Bump layers once | speed | Sample3 | with #22 | | | | |
| 22 | Constant-time substitution table for the cached `expand_defs` | speed | Sample3 | 18.8 | 14.8 | −21 % (with #21) | 375 MiB | 377 MiB |
| 23 | Collect the identifiers of an obligation only when needed | speed | Sample3 | 14.8 | 11.3 | −23 % | 377 MiB | 379 MiB |
| 24 | Resolve de Bruijn reference levels without slicing the context | speed | Sample5 | with #26 | | | | |
| 25 | Constant-time de Bruijn lookups on large contexts | speed | Sample5 | with #26 | | | | |
| 26 | Incremental `collect_identifiers` | speed | Sample5 | 254.8 | 148.2 | −42 % (with #24, #25) | 1.87 GiB | 1.81 GiB |
| 27 | Share the elaboration of common unit prefixes between modules | speed | Sample5 | 130.3 | 122.7 | −6 % | 1.81 GiB | 1.76 GiB |
| 28 | Memoize the level computation per node | speed | Sample6 | 49.0 | 25.1 | −49 % (with #29) | 614 MiB | 615 MiB |
| 29 | Keep the node's properties when rebuilding 14 kinds of nodes | speed | Sample6 | with #28 | | | | |
| 30 | Look hypotheses up by name in a persistent map | speed | Sample6 | 24.4 | 19.9 | −18 % | 604 MiB | 576–591 MiB |
| 31 | Make ENABLED-axioms detection linear in context size | speed | Sample7 | 116.5 | 102.9 | −12 % | 2.74 GiB | 2.74 GiB |

Fixes #3, #4 and #5 change the encoding of some obligations after their
fingerprint is computed.  So that a proof stored by an earlier tlapm is
not reused, they add a version of the encoding to every fingerprint
(`Fingerprints.encoding_version`): every fingerprint differs from
upstream's, and the first run after the upgrade proves everything again.

By default, every optimization leaves the obligations, their status, the
fingerprints and the text sent to the provers as the fixes have them.  The
pruning of #36 is off by default and `--prune` turns it on: it removes
unused declarations from the prover input and renumbers Zenon labels,
without changing the formulas, but z3 is sensitive to that text and one
proof of `examples/Bakery.tla` fails with it.  It was selected right after
#20, and #21 to #31 were selected and measured with it on, which was then
the default; it was moved to the end of the series once off by default.

#32 makes the list map introduced by #20 run in constant stack space, as
the `Ext.List.map` it replaced does: without it, a list of tens of
millions of elements overflows the stack.  It has no measured effect on
the samples.

Without the pruning, the translation for the SMT backends dominates a
full run on large modules.  #33 to #35 reduce it and the preparation
without changing the text sent to the provers (all 1,916 inputs of
EngineAbstract and 3,314 of EngineConcurrentAbstract are identical).
They were measured on full runs (`--nofp`) with provers that record
their input and answer at once, so that the CPU time is tlapm's;
cumulative, one run each unless two are given.

| # | Change | EngineAbstract CPU (s) | EngineConcurrentAbstract CPU (s) |
|---|---|---|---|
| 32 | (before #33) | 396, 407 | not measured (over 6,900 estimated) |
| 33 | Substitute the rest of the context once in `Flatten` | 177, 181 (−55 %) | 3,491 |
| 34 | Resume the frontend passes from the shared context prefix | 156, 162 (−11 %) | 3,211 (−8 %); preparation only: 1,363 → 378 (−72 %) |
| 35 | Constant-time substitution in `elim_flex` | 142 (−11 %) | 2,594 (−19 %) |

#36 is the pruning, measured on Sample3 against #20 (preparation only):

| # | Change | Kind | Sample | CPU before (s) | CPU after (s) | Gain | Peak before | Peak after |
|---|---|---|---|---|---|---|---|---|
| 36 | Prune the hidden definitions and facts that the goal does not reach (off by default, `--prune`) | speed | Sample3 | 22.7 | 18.8 | −17 % | 386 MiB | 375 MiB |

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

