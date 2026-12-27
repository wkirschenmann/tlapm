# Benchmark samples

Public TLA+ proofs used to measure each change of the series, from the
smallest to the largest.  The changes were selected one sample at a time, the
largest gain in CPU time or peak memory first; once no remaining change gained
enough on a sample, the next, larger sample was used.  Each commit message names
the sample and the provers of its measurement.

| Sample | Obligations | Origin |
|---|---|---|
| `Sample1` | 2 703 | A nested-INSTANCE refinement stack written for this work (see `Sample1/README.md`). `Sample1.tla` is the level-2 proof, called `L2Proofs.tla` in that README. |
| `Sample2` | 900 | `specs/Graph3Theorems_proofs.tla` of [aneoconsulting/ArmoniK.Spec](https://github.com/aneoconsulting/ArmoniK.Spec) at commit `bf95f30`, renamed `Sample2.tla` (module `Sample2`), with the 24 modules it depends on. Apache License 2.0, see `Sample2/LICENSE`. |
| `Sample3` to `Sample7` | — | Proof modules of [wkirschenmann/armoniq](https://github.com/wkirschenmann/armoniq) at commit `bedcd9a`, directory `tla/`, not copied here (see below). |

Samples 3 to 7 are not copied into this repository: the license of ArmoniQ
does not allow redistributing its files.  Only the lines changed by the patch of
`Sample5` appear here.  Check out ArmoniQ at commit `bedcd9a` and run tlapm on these modules, from the directory of each module,
with `-I` for every directory of `tla/` and for `third_party/armonik_temporal_logic`:

| Sample | Module (under `tla/`) |
|---|---|
| `Sample3` | `ArmoniQ_Engine/EngineAbstractTheorems_proofs.tla` |
| `Sample4` | `ArmoniQ_Scheduler/SchedulerEvictLoopTheorems_proofs.tla` |
| `Sample5` | `ArmoniQ_LongPoll/LongPollTimedTheorems_proofs.tla` |
| `Sample6` | `ArmoniQ_Engine/EngineConcurrentAbstractLiveEscP3ReturnTheorems_proofs.tla` |
| `Sample7` | `ArmoniQ_Engine/EngineConcurrentDueLockLoopEscTheorems_proofs.tla` |

`Sample5` is that module with `Sample5/provers.patch`, which names the prover
(`Isa` 47 times, `Zenon` twice) in 49 proof steps.  Without it, tlapm waits for
provers that time out before reaching the one that succeeds.  Apply it from
`tla/ArmoniQ_LongPoll`:

```
patch -p1 < <this repository>/bench/samples/Sample5/provers.patch
```

With the whole series and the real provers (one run each), the full proof takes
202 s without the patch and 104 s with it, where all 5 453 obligations are proved.
The other `Sample5` figures, in the main README and in the commit messages, were
measured before the patch was added.

## Running a sample

From the sample's directory:

```
tlapm --nofp --stretch 3 Sample1.tla      # full proof
tlapm --noproving --nofp Sample1.tla     # preparation only
```

Peak memory is the maximum resident set size of the `tlapm` process. CPU time
is the task clock of `tlapm` alone (`perf stat -i -e task-clock`), which leaves
out the provers. Runs are sequential: two runs in parallel disturb each other
by about 30%.  On the machine used, the time of one version varies by 10 to
30% from one series of runs to the next; the versions compared were therefore
interleaved in the same series.
