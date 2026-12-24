# Benchmark samples

Public TLA+ proofs used to measure each change of the series, from the
smallest to the largest.  The changes were selected one sample at a time:
peak memory first, then the CPU time of tlapm; once no remaining change gained
enough on a sample, the next, larger sample was used.  The gain quoted in each
commit message was measured on the sample where the change was selected.

| Sample | Obligations | Origin |
|---|---|---|
| `Sample1` | 2 703 | A nested-INSTANCE refinement stack written for this work (see `Sample1/README.md`). `Sample1.tla` is the level-2 proof, called `L2Proofs.tla` in that README. |
| `Sample2` | 900 | `specs/Graph3Theorems_proofs.tla` of [aneoconsulting/ArmoniK.Spec](https://github.com/aneoconsulting/ArmoniK.Spec) at commit `bf95f30`, renamed `Sample2.tla` (module `Sample2`), with the 24 modules it depends on. Apache License 2.0, see `Sample2/LICENSE`. |
| `Sample3` to `Sample7` | — | Proof modules of [wkirschenmann/armoniq](https://github.com/wkirschenmann/armoniq) at commit `bedcd9a`, directory `tla/`, not copied here (see below). |

Samples 3 to 7 are not copied into this repository: the license of ArmoniQ
does not allow redistributing its files.  Check out ArmoniQ at commit
`bedcd9a` and run tlapm on these modules, from the directory of each module,
with `-I` for every directory of `tla/` and for `third_party/armonik_temporal_logic`:

| Sample | Module (under `tla/`) |
|---|---|
| `Sample3` | `ArmoniQ_Engine/EngineAbstractTheorems_proofs.tla` |
| `Sample4` | `ArmoniQ_Scheduler/SchedulerEvictLoopTheorems_proofs.tla` |
| `Sample5` | `ArmoniQ_LongPoll/LongPollTimedTheorems_proofs.tla` |
| `Sample6` | `ArmoniQ_Engine/EngineConcurrentAbstractLiveEscP3ReturnTheorems_proofs.tla` |
| `Sample7` | `ArmoniQ_Engine/EngineConcurrentDueLockLoopEscTheorems_proofs.tla` |

`Sample4` selected no change; it is listed because it was measured.

## Running a sample

From the sample's directory:

```
tlapm --nofp --stretch 3 Sample1.tla      # full proof
tlapm --noproving --nofp Sample1.tla     # preparation only, as measured in the commit messages
```

Peak memory is the maximum resident set size of the `tlapm` process. CPU time
is the task clock of `tlapm` alone (`perf stat -i -e task-clock`), which leaves
out the provers. Runs are sequential: two runs in parallel disturb each other
by about 30%.  On the machine used, the time of one version varies by 10 to
30% from one series of runs to the next; the commit messages therefore compare
runs of the two versions interleaved in the same series.
