### `Coalesce.compute_vars` returns wrong variables for a visible non-constant definition

**Summary**

`vars_visitor` in `src/frontend/coalesce.ml` collects the free variables of a modal subformula, which become the arguments of its coalesced symbol. When it reaches `Ix n` bound to a visible definition of non-constant level, it walks the definition's body in `Expr.T.scx_front scx n`:

```ocaml
| Defn ({core = Operator (_, expr)}, _, Visible, _)
    when not ((Expr.Levels.get_level expr) = 0) ->
    let scx = Expr.T.scx_front scx n in
    super#expr scx expr
```

The indices in the body are relative to the context before the definition, which is shorter by `n` entries. Variables found there are nevertheless recorded as `Ix (k - max_bound_idx)`, as if relative to the current context. The offset `n` is missing, so the coalesced symbol receives other variables than those the definition depends on.

**Reproduction** (inline test, tlapm 3d9a552)

Context, from oldest to newest: `VARIABLE v`, `NEW a`, `NEW b`, `D == v = a` (visible). The expression `D` is `Ix 1` and depends on `v` (`Ix 4`) and `a` (`Ix 3`).

```ocaml
let%test_module "compute_vars through a visible definition" = (module struct
  let ix n = noprops (Ix n)
  let hv = noprops (Flex (noprops "v"))
  let fresh s = noprops (Fresh (noprops s, Shape_expr, Constant, Unbounded))
  let cx3 = Deque.of_list [hv; fresh "a"; fresh "b"]
  let body = noprops (Apply (noprops (Internal Builtin.Eq), [ix 3; ix 2]))
  let body = Expr.Levels.compute_level cx3 body
  let hd = noprops (Defn (noprops (Operator (noprops "D", body)),
                          User, Visible, Local))
  let cx = Deque.snoc cx3 hd
  let%test _ =
    let r = List.map (fun e -> match e.core with Ix n -> n | _ -> -1)
              (compute_vars cx (ix 1)) in
    Stdlib.List.sort compare r = [3; 4]
end)
```

The test fails: `compute_vars` returns `[2; 3]`, which is `b` and `a`, instead of `[3; 4]`, which is `a` and `v`.

**Impact**

`Backend.Prep` expands every visible operator definition (`expand_defs`) before calling the action front end, so in the current pipeline this branch does not seem to be reached. An instrumented build that logs every visit of this branch recorded none over the 211 test-suite modules that use temporal operators. We also found no TLA+ input that reaches it: `LET` definitions inside `<>`, under a quantifier or with parameters, `INSTANCE` inside `LET`, nested `ASSUME`/`PROVE`, proof-step `DEFINE` with and without `HIDE`, and `ExpandENABLED` on a `LET` all arrive with their definitions already expanded. The defect is therefore latent, but it would make the encoding unsound as soon as a visible definition reaches this code, for example if definitions were kept or expanded lazily.

**Proposed fix**

Shift the body into the current context and visit it there, so that bound-variable bookkeeping (`max_bound_idx`) applies unchanged:

```ocaml
| Defn ({core = Operator (_, expr)}, _, Visible, _)
    when not ((Expr.Levels.get_level expr) = 0) ->
    (* `expr` is relative to the context before the definition *)
    let expr = Expr.Subst.app_expr (Expr.Subst.shift n) expr in
    self#expr scx expr
```

With this change, the test above passes (`[3; 4]`). If the branch is meant to be unreachable, replacing it with `assert false` would also prevent a silent unsoundness.
