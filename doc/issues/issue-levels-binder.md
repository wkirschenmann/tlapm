### `compute_level` gives 14 kinds of nodes the properties of one of their subexpressions

**Summary**

In `level_computation` (`src/expr/e_levels.ml`), each case rebuilds the node with `new_X @@ e`, where `e` is meant to be the node being visited, so that the rebuilt node keeps the node's properties (location and others). In 14 cases, the pattern binds a subexpression to `e`, shadowing the node:

```ocaml
| Quant (q, bs, e) ->
    ...
    let new_e = new_quant @@ e in      (* e is the body here *)
```

The rebuilt node therefore takes the properties of that subexpression instead of its own. The cases are `Quant`, `Tquant`, `Choose`, `SetSt`, `SetOf`, `Fcn`, `Let`, `If`, `Except`, `Dot`, `Sub`, `Tsub`, `Fair` and `Parens`. `Lambda` avoids the problem by naming its body `e2`.

**Reproduction** (inline test, tlapm at 3d9a552)

```ocaml
let%test_module "compute_level keeps the location of the node" = (module struct
  let loc line =
    let pt col = Loc.Actual { Loc.line = line ; bol = 0 ; col } in
    { Loc.start = pt 1 ; stop = pt 10 ; file = "t.tla" }
  let at line e = Util.locate e (loc line)
  let line_of e = Loc.line (Util.get_locus e).Loc.start
  let body = at 2 (Internal Builtin.TRUE)
  let cx = Deque.empty
  let%test "Quant" =
    let e = at 1 (Quant (Forall, [(noprops "y", Constant, No_domain)], body)) in
    line_of (compute_level cx e) = 1
  let%test "If" =
    let e = at 1 (If (body, at 3 (Internal Builtin.TRUE),
                      at 4 (Internal Builtin.FALSE))) in
    line_of (compute_level cx e) = 1
end)
```

Both tests fail: after `compute_level`, the `\A` node and the `IF` node are located at line 2, the location of their first subexpression.

**Impact**

We found no visible effect on the obligations sent to the backends. On our branch (3d9a552 plus performance changes), with the fix below, the backend input files (Isabelle, Zenon, SMT), the fingerprints and the status of every obligation are identical over the 349 modules of the test suite.

The defect still matters for two reasons:

- Any later consumer of node properties (locations in messages, other properties attached before level computation) sees those of a subexpression.
- `compute_level` is not the identity on an expression whose levels are already computed, because it relocates these nodes. Code that would like to skip a redundant level computation, such as `Module.Elab.lambdify` followed by `rm_expr_level`, cannot do so without changing the result. With the fix, skipping it gives the same result on the module we checked; on our branch, loading that large module then takes about 13% less time and 90 MB less memory.

**Proposed fix**

Rename the subexpression in the 14 patterns, as `Lambda` already does, so that `@@ e` refers to the node:

```ocaml
| Quant (q, bs, body) -> ... self#expr e_scx body ... new_quant @@ e
| If (c, f, g)        -> let es = [c; f; g] in ...  new_if @@ e
| Except (ex, xs)     -> let e_ = self#expr scx ex in ... new_except @@ e
| Sub (s, a, f)       -> ... max_args_level scx [a; f] ... new_sub @@ e
(* likewise for Tquant, Choose, SetSt, SetOf, Fcn, Let, Dot, Tsub, Fair, Parens *)
```

With this change on 3d9a552, the tests above pass.
