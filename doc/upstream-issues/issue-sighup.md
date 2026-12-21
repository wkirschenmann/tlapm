> **Not filed.** This bug is already reported upstream as
> https://github.com/tlaplus/tlapm/issues/351, with the same diagnosis.
> The text is kept for its TLA+ reproduction, which can be added to #351
> as a comment.

### Timed-out provers keep running when tlapm is started under `nohup`

**Summary**

tlapm stops a prover that exceeds its time limit by sending it SIGHUP (`System.unix_kill`, `Unix.kill pid 1`). When tlapm is started with SIGHUP ignored, as `nohup` does, the provers it starts inherit that setting: SIG_IGN is kept across `fork` and `exec`. The signal then has no effect. tlapm reports the timeout, frees the scheduler slot and starts the next prover, while the previous one keeps running. The provers outlive tlapm itself.

z3 and Zenon are started without a time limit of their own (`zenon ... -max-time 1d`), so the signal from tlapm is the only thing that stops them.

**Reproduction** (tlapm at 3d9a552, z3 4.8.12, GNU coreutils `nohup` 9.4, Linux)

```tla
---- MODULE Hup ----
EXTENDS Naturals, TLAPS

THEOREM T1 == \A a, b, c \in Nat \ {0} : a*a*a + b*b*b # c*c*c
  BY SMTT(2)
THEOREM T2 == \A a, b, c \in Nat \ {0} : a*a*a*a + b*b*b*b # c*c*c*c
  BY SMTT(2)
THEOREM T3 == \A a, b, c \in Nat \ {0} : a*a*a*a*a + b*b*b*b*b # c*c*c*c*c
  BY SMTT(2)
====
```

```
$ nohup tlapm --nofp Hup.tla
$ pgrep -a z3
```

tlapm reports the three SMT obligations as failed on a timeout (`reason:timeout` with `--toolbox 0 0`) and exits. Afterwards, the three z3 processes are still running, reparented to PID 1. Ten seconds after a 2-second limit, each had used 10 s of CPU time. Their `/proc/<pid>/status` shows `SigIgn: 0000000000002001`, that is, SIGHUP ignored.

Started the same way without `nohup`, tlapm leaves no z3 process behind.

On a large module, the leaked provers accumulate: more provers run at the same time than the scheduler allows, they compete for the CPU, and the run is much slower and uses much more memory.

**Expected behavior**

A prover that exceeds its time limit is stopped, however tlapm was started.

**Proposed fix**

Send SIGTERM, the conventional request to stop, which launchers do not set to ignored:

```diff
 let unix_kill pid =
-  try Unix.kill pid 1 with _ -> ()
+  try Unix.kill pid Sys.sigterm with _ -> ()
```

With this change on 3d9a552, the reproduction above leaves no z3 process behind under `nohup`, and the timeouts are reported as before. The LSP server is not affected: it already stops provers with SIGINT.

An alternative is to reset SIGHUP to its default action in the child before `exec`, but the child is started through `Unix.open_process` and `/bin/sh`, so the signal change is simpler.
