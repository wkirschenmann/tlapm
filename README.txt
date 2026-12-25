Test logs for branch claude/rev6-tests (wkirschenmann/tlapm).
Environment: OCaml 5.5.2 (opam), z3 4.8.12 and cvc5 1.1.2 from Ubuntu 24.04 apt,
zenon, ls4 and ptl_to_trp built from deps/ and translate/ in the repository. No Isabelle (per instructions).
Built with `dune build src/tlapm.exe translate/main.exe deps/zenon/zenon deps/ls4/ls4`; plain `dune build`
was avoided because it downloads Isabelle, z3 and tla2tools.jar.

Isabelle is not installed, so every obligation that goes to Isabelle fails with
  Executable ".../backends/Isabelle-install/poly/poly" not found.
That is the cause of the do_tests failures and of the one soundness failure
(issue310_bound_var_capture_arity_isa_stest.tla, a known-bug test that must still prove its false
theorem with Isa). The reference 299/299 run had Isabelle available.

Files per commit <sha>: .build.txt, .tests.txt, .stests.txt, .tests.log (do_tests log),
.failing.txt / .sfailing.txt (failing tests), .rerun.txt (each failing test rerun alone), .line.
invalid-run-missing-usr-bin-time/: first attempt on aaced03, discarded: /usr/bin/time was missing,
so every do_tests case failed before running tlapm. `apt-get install time` fixed it.
