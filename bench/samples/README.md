# Benchmark samples

Public TLA+ proofs used to measure each performance change, from the smallest
to the largest. Each change is measured one commit at a time on a sample: peak
memory first, then the CPU time of tlapm. A sample must run on unmodified
upstream tlapm within the memory of the machine, so that the gain of each
change can be measured from upstream.

| Sample | Obligations | Origin |
|---|---|---|
| `Sample1` | 2 703 | A nested-INSTANCE refinement stack written for this work (see `Sample1/README.md`). `Sample1.tla` is the level-2 proof, called `L2Proofs.tla` in that README. |
| `Sample2` | 900 | `specs/Graph3Theorems_proofs.tla` of [aneoconsulting/ArmoniK.Spec](https://github.com/aneoconsulting/ArmoniK.Spec) at commit `bf95f30`, renamed `Sample2.tla` (module `Sample2`), with the 24 modules it depends on. Apache License 2.0, see `Sample2/LICENSE`. |

## Running a sample

From the sample's directory:

```
tlapm --nofp --stretch 3 Sample1.tla      # full proof
tlapm --summary --nofp Sample1.tla        # obligation generation only, no prover
```

Peak memory is the maximum resident set size of the `tlapm` process. CPU time
is the task clock of `tlapm` alone (`perf stat -i -e task-clock`), which leaves
out the provers. Runs are sequential: two runs in parallel disturb each other
by about 30%.
