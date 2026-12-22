(* Preparation of proof obligations, and calls to backends.

Copyright (C) 2008-2010  INRIA and Microsoft Corporation
*)

(** Backend preparations *)

open Ext
open Property

open Expr.T
open Expr.Subst

open Proof.T

open Types

(* let debug = Printf.eprintf *)

(*
let debug_time name f x =
  let t0 = Sys.time () in
  try
    let res = f x in
    Printf.eprintf "%s returns; time: %f\n%!" name (Sys.time () -. t0);
    res
  with e ->
    Printf.eprintf "%s raises; time: %f\n%!" name (Sys.time () -. t0);
    raise e
*)

let vprintf fmt =
  if !Params.verbose then
    Printf.kfprintf flush stderr fmt
  else
    Printf.ifprintf stderr fmt

(* Substitutions of [expand_defs], where [None] stands for the identity.
   Unlike [shift 0], it keeps the hypotheses before the first expanded
   definition unchanged: [app_expr] also normalizes applications. *)
let app_sub f s x = match s with None -> x | Some s -> f s x
let scons_sub e s = Some (scons e (Option.default (shift 0) s))

let expand_defs ?(what = fun _ -> true) ob =
  (* Inline the visible operator / pragma definitions of the obligation's
     context into the rest of the sequent.

     This formulation makes a single front-to-back pass, accumulating one
     substitution `s` (exactly the composition the iterated version applied
     one definition at a time) and rebuilding the sequent only once.  It
     mirrors the De Bruijn bookkeeping of `Expr.Subst.app_hyps`: `bump s`
     under a kept hypothesis, `scons e s` to drop and inline a visible
     definition.  The body `e` is read from the hypothesis *after* `app_hyp s`,
     so prior inlinings are already substituted into it -- exactly as in the
     iterated version.  The resulting obligation is identical. *)
  let sq = ob.obl.core in
  let rec fold s kept cx = match Deque.front cx with
    | None -> (s, kept)
    | Some (h, hs) ->
        let h = app_sub app_hyp s h in
        begin match h.core with
          | Defn ({core = Operator (_, e)}, wd, Visible, _) when what wd ->
              fold (scons_sub e s) kept hs
          | Defn ({core = Bpragma (_, e, _)}, wd, _, _) when what wd ->
              fold (scons_sub e s) kept hs
          | _ ->
              fold (Option.map bump s) (Deque.snoc kept h) hs
        end
  in
  let (s, context) = fold None Deque.empty sq.context in
  let active = app_sub app_expr s sq.active in
  { ob with obl = { ob.obl with core = { context ; active } } }

(* Cross-obligation cache for [expand_defs] (default [what] only, which is its
   single live call site, in [normalize_expr]).

   All obligations of a module share a long, physically identical (==) context
   prefix (the module-level scope; measured: the median obligation shares >99%
   of its context with the previous one).  The fold state of [expand_defs]
   after position [i] -- the substitution [s] ([None] for the identity, as in
   [expand_defs]) and the kept-hypotheses deque -- is a pure function of
   hypotheses [0..i-1], so for the shared prefix it is
   the same value as for the previous obligation and can be resumed instead of
   recomputed.  Keying on physical equality makes stale hits impossible: nodes
   from another module or a rebuilt context compare unshared and fall back to
   a full (cache-refreshing) fold.  The cache pins the previous obligation's
   context and fold snapshots; everything is substructure-shared, so the
   footprint is one array of pairs per module. *)
let expand_cache
    : (hyp array * (Expr.Subst.sub option * hyp Deque.dq) array) ref
  = ref ([||], [||])

let expand_table = Expr.Subst.table_create ()

let expand_defs_cached ob =
  let sq = ob.obl.core in
  let raw = Array.of_list (Deque.to_list sq.context) in
  let n = Array.length raw in
  let (craw, cstates) = !expand_cache in
  let m = min n (Array.length craw) in
  let l = ref 0 in
  while !l < m && raw.(!l) == craw.(!l) do incr l done;
  let l = !l in
  let states = Array.make (n + 1) (None, Deque.empty) in
  Array.blit cstates 0 states 0 (min (l + 1) (Array.length cstates));
  (* The substitution after [i] hypotheses is [table_sub expand_table i]
     (or [None] before the first inlining), the constant-time form of the
     [scons_sub]/[bump] spine that [expand_defs] builds: entry [i] of the
     table is a function of hypotheses [0..i], so the entries below [l]
     are those of the previous obligation, and the substitutions of the
     checkpoints below [l] stay valid.  The fold overwrites the entries
     from [l] on, which the cached checkpoints above [l] read: drop the
     cache until the fold completes, so that an exception raised by the
     fold cannot leave checkpoints that read the new entries. *)
  expand_cache := ([||], [||]);
  let tbl = expand_table in
  let rec fold i ((s, kept) as st) =
    if i = n then st
    else begin
      let h = app_sub app_hyp s raw.(i) in
      let inline e =
        Expr.Subst.table_set tbl i (Some e);
        (Some (Expr.Subst.table_sub tbl (i + 1)), kept) in
      let st = match h.core with
        | Defn ({core = Operator (_, e)}, _, Visible, _) -> inline e
        | Defn ({core = Bpragma (_, e, _)}, _, _, _) -> inline e
        | _ ->
            Expr.Subst.table_set tbl i None;
            (Option.map (fun _ -> Expr.Subst.table_sub tbl (i + 1)) s,
             Deque.snoc kept h)
      in
      states.(i + 1) <- st;
      fold (i + 1) st
    end
  in
  let (s, context) = fold l states.(l) in
  let active = app_sub app_expr s sq.active in
  expand_cache := (raw, states);
  { ob with obl = { ob.obl with core = { context ; active } } }

(*
let expand_defs ?(what = fun _ -> true) ob =
  debug_time "expand_defs" (fun () -> expand_defs ~what ob) ()
*)

let%test_module "expand_defs" = (module struct
  (* [ix n] refers to the n-th closest hypothesis or binder, counting from 1.
     Strings and tuples stand in for propositions in facts and goals, so
     that substitution results are easy to inspect. *)
  let ix n = noprops (Ix n)
  let str s = noprops (String s)
  let tuple es = noprops (Tuple es)
  let lambda name body =
    noprops (Lambda ([noprops name, Shape_expr], body))
  let apply op args = noprops (Apply (op, args))
  let fresh ?(dom = Unbounded) name =
    noprops (Fresh (noprops name, Shape_expr, Constant, dom))
  let fact e = noprops (Fact (e, Visible, Now))
  let operator ?(where = User) ?(visibility = Visible) name body =
    noprops (Defn (noprops (Operator (noprops name, body)),
                  where, visibility, Local))
  let pragma ?(where = User) ?(visibility = Visible) name body =
    noprops (Defn (noprops (Bpragma (noprops name, body, [])),
                  where, visibility, Local))
  let obligation context active = {
    id = Some 42;
    obl = noprops { context = Deque.of_list context; active };
    fingerprint = Some "expand_defs-test";
    kind = Ob_support;
  }

  let check_sequent ob context active =
    (* Compare the full AST, including hypothesis names and visibility.
       Compare contexts as lists, independently of the deque's layout. *)
    assert (Deque.to_list ob.obl.core.context = context);
    assert (ob.obl.core.active = active)

  (* Physical equality: [expand_defs] rebuilt no node. *)
  let check_unchanged before after =
    assert (List.for_all2 ( == )
              (Deque.to_list before.obl.core.context)
              (Deque.to_list after.obl.core.context));
    assert (before.obl.core.active == after.obl.core.active)

  (* A beta-redex: substituting into it, even with [shift 0], reduces it
     to "value". *)
  let unreduced = apply (lambda "u" (ix 1)) [str "value"]

  let%test_unit "identity: empty context -> goal unchanged" =
    let ob = obligation [] unreduced in
    check_unchanged ob (expand_defs ob)

  (* CONSTANT x; H == x (hidden); fact unreduced; goal unreduced. *)
  let%test_unit "identity: no visible definition -> sequent unchanged" =
    let ob = obligation [
      fresh "x";
      operator ~visibility:Hidden "H" (ix 1);
      fact unreduced;
    ] unreduced in
    check_unchanged ob (expand_defs ob)

  (* A == unreduced; pragma P == A; pragma Q == P (hidden);
     goal unreduced. *)
  let%test_unit "identity: what rejects all -> sequent unchanged" =
    let ob = obligation [
      operator "A" unreduced;
      pragma "P" (ix 1);
      pragma ~visibility:Hidden "Q" (ix 1);
    ] unreduced in
    check_unchanged ob (expand_defs ~what:(fun _ -> false) ob)

  (* CONSTANT x; fact unreduced; A == "a"; fact A; goal A. *)
  let%test_unit "identity: hypotheses before first expansion -> unchanged" =
    let prefix = [fresh "x"; fact unreduced] in
    let ob = obligation
        (prefix @ [operator "A" (str "a"); fact (ix 1)]) (ix 2) in
    let result = expand_defs ob in
    check_sequent result (prefix @ [fact (str "a")]) (str "a");
    assert (List.for_all2 ( == ) prefix
              (Deque.to_list (Deque.first_n result.obl.core.context 2)))

  (* A == unreduced; goal A. *)
  let%test_unit "identity: first expanded body -> inlined unnormalized" =
    let ob = obligation [operator "A" unreduced] (ix 1) in
    check_sequent (expand_defs ob) [] unreduced

  (* A tuple declaration of a and b (FreshTuply); goal TRUE.
     The frontend desugars tuple declarations, so this does not reach
     [expand_defs].  Defence in depth: substituting into it would fail,
     because [Expr.Subst.app_hyp] does not support it. *)
  let%test_unit "identity: FreshTuply, no definition -> sequent unchanged" =
    let ob = obligation
        [noprops (FreshTuply ([noprops "a"; noprops "b"], Unbounded))]
        (noprops (Internal Builtin.TRUE)) in
    check_unchanged ob (expand_defs ob)

  (* A == "a"; B == <<A, "b">>; C == <<B, A>>; goal <<C, B, A>>. *)
  let%test_unit "expansion: definition chain -> fully inlined" =
    let a = str "a" in
    let b = tuple [a; str "b"] in
    let c = tuple [b; a] in
    let ob = obligation [
      operator "A" a;
      operator "B" (tuple [ix 1; str "b"]);
      operator "C" (tuple [ix 1; ix 2]);
    ] (tuple [ix 1; ix 2; ix 3]) in
    check_sequent (expand_defs ob) [] (tuple [c; b; a])

  (* A == "a"; pragma P == <<A, "p">>; B == <<P, A>>; goal <<B, P, A>>. *)
  let%test_unit "expansion: visible or hidden pragma -> expanded" =
    List.iter (fun visibility ->
      let p = tuple [str "a"; str "p"] in
      let ob = obligation [
        operator "A" (str "a");
        pragma ~visibility "P" (tuple [ix 1; str "p"]);
        operator "B" (tuple [ix 1; ix 2]);
      ] (tuple [ix 1; ix 2; ix 3]) in
      check_sequent (expand_defs ob) []
        (tuple [tuple [p; str "a"]; p; str "a"])
    ) [Visible; Hidden]

  (* CONSTANT x; A == x; H == <<A, x>> (hidden); B == <<A, H, x>>;
     goal <<B, H, A, x>>. *)
  let%test_unit "expansion: hidden operator -> kept, body substituted" =
    let x = fresh "x" in
    let ob = obligation [
      x;
      operator "A" (ix 1);
      operator ~visibility:Hidden "H" (tuple [ix 1; ix 2]);
      operator "B" (tuple [ix 2; ix 1; ix 3]);
    ] (tuple [ix 1; ix 2; ix 3; ix 4]) in
    check_sequent (expand_defs ob) [
      x;
      operator ~visibility:Hidden "H" (tuple [ix 1; ix 1]);
    ] (tuple [tuple [ix 2; ix 1; ix 2]; ix 1; ix 2; ix 2])

  (* A == "a"; K == A (builtin or proof); B == <<K, A>>; goal B. *)
  let%test_unit "what: rejected operator -> kept, body substituted" =
    List.iter (fun where ->
      let ob = obligation [
        operator "A" (str "a");
        operator ~where "K" (ix 1);
        operator "B" (tuple [ix 1; ix 2]);
      ] (ix 1) in
      check_sequent (expand_defs ~what:(fun wd -> wd = User) ob)
        [operator ~where "K" (str "a")]
        (tuple [ix 1; str "a"])
    ) [Builtin; Proof Always]

  (* A == "a"; pragma P == A (builtin); B == <<P, A>>; goal B. *)
  let%test_unit "what: rejected pragma -> kept, body substituted" =
    List.iter (fun visibility ->
      let ob = obligation [
        operator "A" (str "a");
        pragma ~where:Builtin ~visibility "P" (ix 1);
        operator "B" (tuple [ix 1; ix 2]);
      ] (ix 1) in
      check_sequent (expand_defs ~what:(fun wd -> wd = User) ob)
        [pragma ~where:Builtin ~visibility "P" (str "a")]
        (tuple [ix 1; str "a"])
    ) [Visible; Hidden]

  (* CONSTANT x; A == x; NEW y \in A; fact <<A, y, x>>; VARIABLE z;
     B == <<A, z, y, x>>; goal <<B, A, z, y, x>>. *)
  let%test_unit "indices: kept hypotheses and facts -> substitution bumped" =
    let x = fresh "x" in
    let z = noprops (Flex (noprops "z")) in
    let ob = obligation [
      x;
      operator "A" (ix 1);
      fresh ~dom:(Bounded (ix 1, Visible)) "y";
      fact (tuple [ix 2; ix 1; ix 3]);
      z;
      operator "B" (tuple [ix 4; ix 1; ix 3; ix 5]);
    ] (tuple [ix 1; ix 5; ix 2; ix 4; ix 6]) in
    let b = tuple [ix 4; ix 1; ix 3; ix 4] in
    check_sequent (expand_defs ob) [
      x;
      fresh ~dom:(Bounded (ix 1, Visible)) "y";
      fact (tuple [ix 2; ix 1; ix 2]);
      z;
    ] (tuple [b; ix 4; ix 1; ix 3; ix 4])

  (* CONSTANT x; A == x; F(y) == <<A, y, x>>; goal \A z \in A: F(z),
     which becomes \A z \in x: <<x, z, x>>. *)
  let%test_unit "indices: LAMBDA and quantifier -> substitution bumped" =
    let x = fresh "x" in
    let forall domain body =
      noprops (Quant (Forall, [noprops "z", Constant, Domain domain], body))
    in
    let ob = obligation [
      x;
      operator "A" (ix 1);
      operator "F" (lambda "y" (tuple [ix 2; ix 1; ix 3]));
    ] (forall (ix 2) (apply (ix 2) [ix 1])) in
    check_sequent (expand_defs ob) [x]
      (forall (ix 1) (tuple [ix 2; ix 1; ix 2]))

  (* A == "a"; fact A; goal A, with properties on the sequent, fact,
     and goal. *)
  let%test_unit "metadata: obligation fields, node properties -> preserved" =
    let marker : string Property.pfuncs = Property.make "expand_defs-test" in
    let mark value node = assign node marker value in
    let ob = obligation [
      operator "A" (str "a");
      mark "hypothesis" (fact (ix 1));
    ] (mark "goal" (ix 2)) in
    let ob = { ob with obl = mark "sequent" ob.obl } in
    let result = expand_defs ob in
    check_sequent result [mark "hypothesis" (fact (str "a"))]
      (mark "goal" (str "a"));
    assert (result.id = ob.id);
    assert (result.fingerprint = ob.fingerprint);
    assert (result.kind = ob.kind);
    assert (result.obl.props == ob.obl.props)

  (* n expanded operators and pragmas, then n hidden operators; goal TRUE. *)
  let%test_unit "complexity: doubled context -> allocation < 3x" =
    let measure n =
      (* Model the pragmas and hidden operators accumulated by INSTANCEs.
         Closed, fixed-size bodies prevent actual expansion of expressions
         from increasing the output size beyond O(n). *)
      let body = tuple (List.init 32 (fun i -> str (string_of_int i))) in
      let expanded = List.init n (fun i ->
        let name = "P" ^ string_of_int i in
        if i mod 2 = 0 then operator name (str "value")
        else pragma ~visibility:Hidden name (str "value")) in
      let hidden = List.init n (fun i ->
        operator ~visibility:Hidden ("H" ^ string_of_int i) body) in
      let goal = noprops (Internal Builtin.TRUE) in
      let ob = obligation (expanded @ hidden) goal in
      (* Count only expansion allocations, excluding fixture construction
         and result checks.  Allocation counts avoid timing noise in CI. *)
      let before = Gc.allocated_bytes () in
      let result = expand_defs ob in
      let allocated = Gc.allocated_bytes () -. before in
      check_sequent result hidden goal;
      allocated
    in
    let small = measure 128 in
    let large = measure 256 in
    (* Doubling both the expanded and retained definitions should allocate
       about twice as much.  The original repeated app_sequent traversal
       allocates about four times as much; 3 leaves ample room for constant
       overhead. *)
    if small <= 0. || large >= 3. *. small then
      failwith (Printf.sprintf
        "expand_defs allocation growth: %.0f -> %.0f bytes (%.2fx; expected < 3x)"
        small large (large /. small))
end)

(*****************************************************************************)

let nobounds (_, _, ran) = ran = No_domain

let rec extract_equalities e = match e.core with
  | List ((And | Refs), es) -> begin
      let (eqs, es) = List.split (List.map extract_equalities es) in
      let eqs = List.concat eqs in
      let es = List.filter_map (fun x -> x) es in
      match es with
        | [] -> (eqs, None)
        | [e] -> (eqs, Some e)
        | es -> (eqs, Some (List (And, es) @@ e))
    end
  | Apply ({core = Internal Builtin.Conj} as conj, [a ; b]) -> begin
      let (aqs, a) = extract_equalities a in
      let (bqs, b) = extract_equalities b in
      let eqs = aqs @ bqs in
      match a, b with
        | None, None ->
            (eqs, None)
        | ( Some p, None | None, Some p ) ->
            (eqs, Some p)
        | Some a, Some b ->
            (eqs, Some (Apply (conj, [a ; b]) @@ e))
    end
  | Internal Builtin.TRUE ->
      ([], None)
  | Quant (Forall, bs, a) when List.for_all nobounds bs -> begin
      let (eqs, a) = extract_equalities a in
      let eqs = List.map (fun e -> Quant (Forall, bs, e) @@ e) eqs in
      match a with
        | None -> (eqs, None)
        | Some a -> (eqs, Some (Quant (Forall, bs, a) @@ e))
    end
  | Apply ({core = Internal Builtin.Eq}, _) ->
      ([e], None)
  | _ ->
      ([], Some e)

let flatten ob =
  let prefix = ref Deque.empty in
  let rec rewrite sq = match Deque.front sq.context with
    | Some ({core = Fact (e, Visible, tm)} as h, cx) -> begin
        let (eqs, e) = extract_equalities e in
        let k = match e with
          | None -> 0
          | Some e ->
              prefix := Deque.snoc !prefix (Fact (e, Visible, tm) @@ h) ;
              1
        in
        List.iteri begin
          fun n eq ->
            prefix := Deque.snoc !prefix (Fact (app_expr (shift (n + k)) eq, Visible, tm) @@ h)
        end eqs ;
        let sq = { sq with context = cx } in
        (* shift 0 is the common no-equalities-extracted case: skip the
           full sequent rebuild (the input is beta-normal here, so the
           rebuild is the identity) *)
        let m = List.length eqs + k - 1 in
        let sq = if m = 0 then sq else app_sequent (shift m) sq in
        rewrite sq
      end
    | Some (h, cx) ->
        prefix := Deque.snoc !prefix h ;
        rewrite { sq with context = cx }
    | None ->
        sq.active
  in
  let act = rewrite ob.obl.core in
  let sq = { context = !prefix ;
             active = act } in
  { ob with obl = sq @@ ob.obl }


(*****************************************************************************)

let rec rebalance_sequent sq = match sq.active.core with
  | Sequent asq ->
      let sq = { context = Deque.append sq.context asq.context ;
                 active = asq.active }
      in
      rebalance_sequent sq
  | _ ->
      sq

let cleanup =
  let visitor = object (self : 'self)
    inherit [unit] Expr.Visit.map as super

    method expr scx oe = match oe.core with
      | Apply ({core = Internal Builtin.Unprimable}, [e]) ->
          self#expr scx e
      | _ -> super#expr scx oe
  end in
  fun ob ->
    let (_, obl) = visitor#sequent ((), Deque.empty) ob.obl.core in
    let obl = rebalance_sequent obl in
    { ob with obl = obl @@ ob.obl }


(*****************************************************************************)

let mk_timec ob org_ob warnings timeout (prover, tac) =
  fun () ->
    Toolbox.toolbox_print (Lazy.force org_ob) "being proved" prover tac timeout None true None
                          warnings None;
    Schedule.Continue ((fun () -> Schedule.Timeout), timeout)


let mk_donec finished cleanup res_cont warnings =
  fun result time_used ->
    match result with
    | Schedule.Finished -> finished (Some time_used)
    | Schedule.Stopped_kill ->
       !cleanup ();
       res_cont warnings Method.Interrupted (Some time_used)
    | Schedule.Stopped_timeout ->
       !cleanup ();
       res_cont warnings Method.Timedout (Some time_used)


let mk_temps cleanup suffix =
  let (inf, inc) = Util.temp_file cleanup suffix in
  let outf = inf ^ ".out" in
  let outc = open_in_gen [Open_rdonly; Open_creat; Open_binary] 0o777 outf in
  let f () =
    close_in outc;
    Util.rm_temp_file outf;
  in
  Util.add_hook cleanup f ();
  (inf, inc, outf, outc)


let zenon_prove ob org_ob time res_cont =
  let cleanup = ref (fun () -> ()) in
  try
    let (inf, inc, outf, outc) = mk_temps cleanup ".znn" in
    let zcmd =
      Printf.sprintf "%s >%s" (Params.solve_cmd Params.zenon inf) (Filename.quote outf)
    in
    let in_text =
      begin
        ignore (Format.flush_str_formatter ());
        Zenon.pp_print_obligation Format.str_formatter ob;
        Format.flush_str_formatter ()
      end
    in
    output_string inc in_text;
    flush inc;
    let warnings = Errors.get_warnings () in
    let finished time_used =
      let zinput =
        let header = "\n(* BEGIN ZENON INPUT\n" in
        let footer = "\nEND ZENON  INPUT *)\n" in
        Printf.sprintf "%s;; %s\n%s%s" header zcmd in_text footer
      in
      let result = Std.input_all outc in
      !cleanup ();
      if Ext.is_prefix "(* PROOF-FOUND *)" result then
        res_cont warnings (Method.Proved (zinput ^ result)) time_used
      else
        res_cont warnings (Method.Failed "") time_used
    in
    let done_cont = mk_donec finished cleanup res_cont warnings in
    let timo = Printf.sprintf "(%g s)" time in
    let
      time_cont = mk_timec ob org_ob warnings time (Some "zenon", Some timo)
    in
    Schedule.Todo {
      Schedule.line = zcmd;
      Schedule.timeout = float_of_int !Params.wait;
      Schedule.timec = time_cont;
      Schedule.donec = done_cont;
    }
  with Failure msg ->
    !cleanup ();
    let w = Errors.get_warnings () in
    Schedule.Immediate (res_cont w (Method.NotTried msg) None)


let ls4_prove ob org_ob time res_cont =
  let cleanup = ref (fun () -> ()) in
  try
    let (inf, inc, outf, outc) = mk_temps cleanup ".ls4" in
    let cmd =
      Printf.sprintf "%s >%s" (Params.solve_cmd Params.ls4 inf) (Filename.quote outf)
    in
    let in_text =
      ignore (Format.flush_str_formatter ());
      Ls4.pp_print_obligation Format.str_formatter ob;
      Format.flush_str_formatter ()
    in
    output_string inc in_text;
    flush inc;
    let warnings = Errors.get_warnings () in
    let finished time_used =
      let result = Std.input_all outc in
      !cleanup ();
      if Ext.string_contains result "UNSAT" then
        res_cont warnings (Method.Proved "") time_used
      else
        res_cont warnings (Method.Failed "") time_used
    in
    let done_cont = mk_donec finished cleanup res_cont warnings in
    let timo = Printf.sprintf "(%g s)" time in
    let time_cont = mk_timec ob org_ob warnings time (Some "ls4", Some timo) in
    Schedule.Todo {
      Schedule.line = cmd;
      Schedule.timeout = float_of_int !Params.wait;
      Schedule.timec = time_cont;
      Schedule.donec = done_cont;
    }
  with Failure msg ->
    !cleanup ();
    let w = Errors.get_warnings () in
    Schedule.Immediate (res_cont w (Method.NotTried msg) None)


let isabelle_prove ob org_ob tmo tac res_cont =
  let cleanup = ref (fun () -> ()) in
  try
    let (inf, inc, outf, outc) = mk_temps cleanup ".thy" in
    let thy_path = Filename.chop_extension inf in
    let thy_mod_name = Filename.basename thy_path in
    Isabelle.thy_temp ob tac thy_mod_name inc;
    flush inc;
    let cmdline =
      Printf.sprintf "%s >%s" (Params.solve_cmd Params.isabelle thy_path) (Filename.quote outf)
    in
    let warnings = Errors.get_warnings () in
    let finished time_used =
      let rec spin log =
        let line = try Some (input_line outc) with End_of_file -> None in
        match line with
        | None -> (false, List.rev log)
        | Some l when Ext.is_prefix "Loading theory" l -> spin []
        | Some l when Ext.is_prefix Params.isabelle_success_string l ->
           (true, [])
        | Some l -> spin (l :: log)
      in
      let (result, log) = spin [] in
      !cleanup ();
      if result then
        let proof = Printf.sprintf "using assms by %s\n" tac in
        res_cont warnings (Method.Proved proof) time_used
      else
        res_cont warnings (Method.Failed "") time_used
    in
    let done_cont = mk_donec finished cleanup res_cont warnings in
    let prov_tac = Method.prover_meth_of_tac (Method.Isabelle (tmo, tac)) in
    let
      time_cont = mk_timec ob org_ob warnings tmo prov_tac
    in
    Schedule.Todo {
      Schedule.line = cmdline;
      Schedule.timeout = float_of_int !Params.wait;
      Schedule.timec = time_cont;
      Schedule.donec = done_cont;
    }
  with Failure msg ->
    !cleanup ();
    let w = Errors.get_warnings () in
    Schedule.Immediate (res_cont w (Method.NotTried msg) None)


let zipper_unsat_re = Str.regexp "SZS status Theorem";;

let zipper_prove ob org_ob time res_cont =
  let cleanup = ref (fun () -> ()) in
  try
    let (inf, inc, outf, outc) = mk_temps cleanup ".p" in
    let zcmd =
      Printf.sprintf "%s >%s" (Params.solve_cmd Params.zipper inf) (Filename.quote outf)
    in
    let in_text =
      ignore (Format.flush_str_formatter ());
      Thf.pp_print_obligation Format.str_formatter ob;
      Format.flush_str_formatter ()
    in
    output_string inc in_text;
    flush inc;
    let warnings = Errors.get_warnings () in
    let finished time_used =
      let zinput =
        let header = "\n(* BEGIN ZIPPERPOSITION INPUT\n" in
        let footer = "\nEND ZIPPERPOSITION INPUT *)\n" in
        Printf.sprintf "%s;; %s\n%s%s" header zcmd in_text footer
      in
      let result = Std.input_all outc in
      !cleanup ();
      let success =
        try ignore (Str.search_forward zipper_unsat_re result 0); true
        with Not_found -> false
      in
      if success then
        res_cont warnings (Method.Proved (zinput ^ result)) time_used
      else
        let msg = "" in
        res_cont warnings (Method.Failed msg) time_used
    in
    let done_cont = mk_donec finished cleanup res_cont warnings in
    let timo = Printf.sprintf "(%g s)" time in
    let
      time_cont = mk_timec ob org_ob warnings time (Some "zipper", Some timo)
    in
    Schedule.Todo {
      Schedule.line = zcmd;
      Schedule.timeout = float_of_int !Params.wait;
      Schedule.timec = time_cont;
      Schedule.donec = done_cont;
    }
  with Failure msg ->
    !cleanup ();
    let w = Errors.get_warnings () in
    Schedule.Immediate (res_cont w (Method.NotTried msg) None)
;;

(****************************************************************************)

let print_obligation ob =
    let msg = Printf.sprintf "Proof obligation %d :\n" (Option.get ob.id) in
    let pr_obl fmt = ignore (
        let print = Expr.Fmt.pp_print_sequent in
        let cx = (Deque.empty, Ctx.dot) in
        let fmt = Format.std_formatter in
        print cx fmt ob.obl.core) in
    Util.printf
        ~at:ob.obl
        ~prefix:"[INFO]: "
        "%s@\n  @[<b0>%t@]@." msg pr_obl
    (* TODO: conditional printing in more verbose mode of `tlapm`. *)
    (* ignore (sequent_stats ob.obl.core) *)


let log_info (msg: string) =
    let at = noprops "" in
    (* to print `prefix`, set `at <> None` *)
    Util.printf
        ~at:at
        ~prefix:"[INFO]: " "%s" msg


let print_obl_and_msg
        (ob: Proof.T.obligation)
        (msg: string):
            unit =
    (* Print message `msg` and then the obligation `ob`.

    If the obligation is `TRUE` (trivial), then no printing.
    *)
    (* Trivial obligation ?  (for example, a proof directive) *)
    if (((Internal TRUE) <> ob.obl.core.active.core)
        && !Params.verbose) then
    begin
        log_info msg;
        print_obligation ob
    end


let pp_print_ob ?comm:(c=";;") chan ob =
  output_string chan (Printf.sprintf "%s Proof obligation:\n" c);
  let ob_buf = Buffer.create 2000 in
  let fmt = Format.formatter_of_buffer ob_buf in
  Proof.Fmt.pp_print_obligation fmt ob;
  Format.pp_print_flush fmt ();
  let pat = Str.regexp "^" in
  let ob_str = Str.global_replace pat (c ^ "\t") (Buffer.contents ob_buf) in
  output_string chan ob_str;
  output_string chan "\n"


let spass_unsat_re = Str.regexp "SPASS beiseite: Proof found"
let eprover_unsat_re = Str.regexp "SZS status Theorem"
let generic_unsat_re = Str.regexp "^unsat"

let gen_smt_solve ?(rlimit=None) suffix exec desc fmt_expr meth ob org_ob f res_cont comm =
  let cleanup = ref (fun () -> ()) in
  try
    let (inf, inc, outf, outc) = mk_temps cleanup suffix in
    let solver = Params.solve_cmd exec inf in
    let cmdline = Printf.sprintf "%s >%s" solver (Filename.quote outf) in
    let in_text =
      begin
        ignore (Format.flush_str_formatter ());
        fmt_expr Format.str_formatter ob;
        Format.flush_str_formatter ()
      end
      in
    (* The pretty-printed obligation header is a debugging aid for humans
       reading the solver input file; solvers ignore it.  Printing it costs
       a full Proof.Fmt render plus a regex pass per attempt, so only emit
       it when the temp files are actually kept. *)
    if Params.debugging "tempfiles" then pp_print_ob ~comm:comm inc ob;
    (* A deterministic Z3 `rlimit` budget makes the pass/fail outcome
       independent of CPU speed and load, so it reproduces on any machine and
       every rerun (see issue #281). It is a Z3 mechanism, hence only emitted
       for the Z3-based backends. *)
    (match rlimit with
     | Some n -> Printf.fprintf inc "(set-option :rlimit %d)\n" n
     | None -> ());
    output_string inc in_text;
    flush inc;
    let warnings = Errors.get_warnings () in
    let contains re s =
      try ignore (Str.search_forward re s 0); true
      with Not_found -> false
    in
    let is_unsat res =
      contains generic_unsat_re res
      || contains spass_unsat_re res
      || contains eprover_unsat_re res
    in
    let finished time_used =
      let res = Std.input_all outc in
      !cleanup ();
      if is_unsat res then
        res_cont warnings (Method.Proved "") time_used
      else if Ext.is_prefix "sat" res
              || Ext.is_prefix "unknown" res
      then begin
        let msg = "(* SMT failed with status = " ^ res ^ " *)\n" in
        res_cont warnings (Method.Failed msg) time_used
      end else begin
        res_cont warnings (Method.Failed "") time_used
      end
    in
    let done_cont = mk_donec finished cleanup res_cont warnings in
    let prov_tac = Method.prover_meth_of_tac meth in
    let time_cont = mk_timec ob org_ob warnings f prov_tac in
    Schedule.Todo {
      Schedule.line = cmdline;
      Schedule.timeout = float_of_int !Params.wait;
      Schedule.timec = time_cont;
      Schedule.donec = done_cont;
    }
  with
  | Failure msg ->
    !cleanup ();
    let w = Errors.get_warnings () in
    Schedule.Immediate (res_cont w (Method.NotTried msg) None)
  | Util.Internal_timeout as e ->
     !cleanup ();
     raise e;
  | e ->
    let backtrace = Printexc.get_backtrace () in
    !cleanup ();
    let w =
      Printf.sprintf "%s\nUnexpected exception: %s\n%s" (Errors.get_warnings ())
                     (Printexc.to_string e) backtrace
    in
    let msg = "Unexpected error in SMT back-end" in
    Schedule.Immediate (res_cont w (Method.NotTried msg) None)


let smt_solve ?(rlimit=None) ob org_ob f res_cont =
  gen_smt_solve ~rlimit ".smt" Params.smt "default SMT solver" Smtlib.pp_print_obligation
                (Method.Smt3 (f, rlimit)) ob org_ob f res_cont ";;"


let cvc3_solve ob org_ob f res_cont =
  gen_smt_solve ".smt" Params.cvc5 "cvc5" (Smtlib.pp_print_obligation ~solver:"CVC5")
                (Method.Cvc33 f) ob org_ob f res_cont ";;"


let yices_solve ob org_ob f res_cont =
  gen_smt_solve ".ys" Params.yices "Yices" Smtlib.pp_print_obligation
                (Method.Yices3 f) ob org_ob f res_cont ";;"


let z3_solve ?(rlimit=None) ob org_ob f res_cont =
  gen_smt_solve ~rlimit ".smt2" Params.z3 "Z3" (Smtlib.pp_print_obligation ~solver:"Z3")
                (Method.Z33 (f, rlimit)) ob org_ob f res_cont ";;"


let verit_solve ob org_ob f res_cont =
  gen_smt_solve ".smt2" Params.verit "veriT" (Smtlib.pp_print_obligation ~solver:"veriT")
                (Method.Verit f) ob org_ob f res_cont ";;"


let spass_solve ob org_ob f res_cont =
  gen_smt_solve ".tptp" Params.spass_tptp "Spass" (Smtlib.pp_print_obligation ~solver:"fof")
                (Method.Spass f) ob org_ob f res_cont "%%"


let tptp_solve ob org_ob f res_cont =
  gen_smt_solve ".tptp" Params.eprover "Tptp" (Smtlib.pp_print_obligation ~solver:"fof")
                (Method.Tptp f) ob org_ob f res_cont "% "


(*****************************************************************************)

exception Nontrivial

let rec find_fact cx e rest =
  match Deque.rear cx with
  | Some (cx, ({core = Fact (f, _, tm)} as fac)) ->
      let e = app_expr (shift (-1)) e in
      if Expr.Eq.expr f e then
        let cx = Deque.snoc cx (Fact (f, Visible, tm) @@ fac) in
        let cx = Deque.append_list cx rest in
        cx
      else find_fact cx e (fac :: rest)
  | Some (cx, ({core = Fresh (hx, shp, hk, Bounded (ran, _))} as frs)) ->
      let f = Apply begin
        Internal Builtin.Mem @@ nowhere,
        [ Ix 1 @@ nowhere
        ; app_expr (shift 1) ran]
      end @@ nowhere in
      if Expr.Eq.expr f e then
        let cx =
          Deque.snoc cx (Fresh (hx, shp, hk, Bounded (ran, Visible)) @@ frs)
        in
        let cx = Deque.append_list cx rest in
        cx
      else find_fact cx (app_expr (shift (-1)) e) (frs :: rest)
  | Some (cx, h) ->
      find_fact cx (app_expr (shift (-1)) e) (h :: rest)
  | None ->
      raise Nontrivial

let trying_to_prove_true = function
  | Internal Builtin.TRUE -> true
  | _ -> false

(* [trivial expanded obligation]
   Check the triviality of [obligation].
   If it is not trivial, raise Nontrivial.
   If it is trivial, return a proof that lets Isabelle check the
       triviality, with or without expanded defintions, depending on
       [expanded]
  @raise Nontrivial
*)
(* FIXME printing should probably be done in save_result *)
let trivial ob =
  match ob.kind with
  | Ob_main | Ob_omitted _ -> raise Nontrivial
  | Ob_support ->
      let sq = ob.obl.core in
      let cx = if (trying_to_prove_true sq.active.core)
        then sq.context
        else find_fact sq.context sq.active [] in
      vprintf "(* ... trivial *)\n" ;
      let sq = { sq with context = cx } in
      let prob = { ob with obl = sq @@ ob.obl } in
      Toolbox.print_new_res prob Triv "" None;
      {
        Types.final_form = prob;
        Types.log = ["trivial"];
        Types.proof = "";
        Types.results = [Types.Triv];
      }
  | Ob_error msg ->
      let res = NTriv (RFail (Some (Cantwork "user error")), Method.Fail) in
      Toolbox.print_new_res ob res "" None;
      {
        final_form = ob;
        log = ["error"];
        proof = "";
        results = [res];
      }


(******************************************************************************)


let get_prover_name m =
  match m with
  | Method.Zenon _ -> "Zenon"
  | Method.LS4 _ -> "LS4"
  | Method.Isabelle _ -> "Isabelle"
  | Method.SmtT _ -> "SMT"
  | Method.YicesT _ -> "Yices"
  | Method.Z3T _ -> "Z3"
  | Method.Cvc3T _ -> "CVC3"
  | Method.Cooper -> "Cooper"
  | Method.Fail -> "Fail"
  | Method.Smt2lib _ -> "Smt2lib"
  | Method.Smt2z3 _ -> "Smt2z3"
  | Method.Smt3 _ -> "SMT3"
  | Method.Z33 _ -> "Z33"
  | Method.Cvc33 _ -> "CVC33"
  | Method.Yices3 _ -> "Yices3"
  | Method.Verit _ -> "Verit"
  | Method.Zipper _ -> "Zipperposition"
  | Method.Spass _ -> "Spass"
  | Method.Tptp _ -> "TPTP"
  | Method.ExpandENABLED -> "ExpandENABLED"
  | Method.ExpandCdot -> "ExpandCdot"
  | Method.AutoUSE -> "AutoUSE"
  | Method.Lambdify -> "Lambdify"
  | Method.ENABLEDaxioms -> "ENABLEDaxioms"
  | Method.ENABLEDrewrites -> "ENABLEDrewrites"
  | Method.ENABLEDrules -> "ENABLEDrules"
  | Method.LevelComparison -> "LevelComparison"
  | Method.Trivial -> "Trivial"


let already_processed ob meth =
  let fp = Option.get ob.fingerprint in
  let loc = Option.get (Util.query_locus ob.Proof.T.obl) in
  if !Params.no_fp || !Params.nofp_sl-1 < Loc.line loc.Loc.start
                      && Loc.line loc.Loc.stop < !Params.nofp_el+1
  then begin
    Fpfile.remove fp;
    (Some meth, [])
  end else begin
    let success_warning m1 m2 =
      let f1 = Method.timeout m1 in
      let f2 = Method.timeout m2 in
      let prover = get_prover_name m2 in
      if f1 < f2 then
        Errors.err ~at:ob.Proof.T.obl
                   "%s already succeeded in proving that obligation with \
                    a longer timeout (%g seconds).\n\
                    If you want to relaunch %s on that obligation with a \
                    shorter timeout, use the \"Launch prover\" command to \
                    forget previous results." prover f2 prover;
    in
    match Fpfile.query fp meth with
        (* No fingerprint *)
    | (None, others) -> (Some meth, [])
        (* Successful proof already *)
    | (Some (NTriv (RSucc, m) as st), others) ->
       success_warning meth m;
       (None, [st])
       (* No proof, fingerprint exists *)
    | (Some (NTriv ((RFail r), m)), others) -> (None, [NTriv ((RFail r), m)])
        (* Interrupted, fingerprint exists *)
    | (Some (NTriv (RInt, m)), others) -> (None, [NTriv (RInt, m)])
    | (Some Triv, others) -> (None, [Triv])
        (*
    | (Some st, others) -> (None, [st])
    *)
  end


(*******************************************************************)

let make_methname meth =
  Format.pp_print_string Format.str_formatter "attempted " ;
  Method.pp_print_tactic Format.str_formatter meth ;
  Format.flush_str_formatter ()


let make_res_cont org_ob meth save =
  let methname = make_methname meth in
  let res_cont
        (warnings: string)
        (res: Method.result)
        (time_used: float option):
            bool =
      match res with
      | Method.Proved prf ->
         let res = NTriv (RSucc, meth) in
         Toolbox.print_new_res
            (Lazy.force org_ob) res warnings time_used;
         save methname prf res;
         (* FIXME call success function *)
         true
      | Method.Failed msg ->
         (* `res` has type `status_type6` of
         `status_type_aux6 * Method.t`
         and
         `status_type_aux6` has value
         `RFail of reason option`
         and `reason option` has values
         `None`
         `Some False`
         `Some Timeout`
         `Some (Cantwork of string)`
         *)
         let res = NTriv (RFail (Some False), meth) in
         Toolbox.print_new_res
            (Lazy.force org_ob) res (warnings ^ msg) time_used;
         save methname "" res;
         false
      | Method.Timedout ->
         let res = NTriv (RFail (Some Timeout), meth) in
         Toolbox.print_new_res
            (Lazy.force org_ob) res warnings time_used;
         save methname "" res;
         false
      | Method.Interrupted ->
         let res = NTriv (RInt, meth) in
         Toolbox.print_new_res
            (Lazy.force org_ob) res warnings time_used;
         save methname "" res;
         false
      | Method.NotTried msg ->
         let res = NTriv (RFail (Some (Cantwork msg)), meth) in
         Toolbox.print_new_res
            (Lazy.force org_ob) res warnings time_used;
         save methname "" res;
         false
    in
    res_cont


let prove_with ob org_ob meth save =  (* FIXME add success fuction *)
  let methname = make_methname meth in
  let res_cont = make_res_cont org_ob meth save
  in
  match meth with
  | Method.Zenon f ->
     if !Params.verbose then begin
       let (_, zv, _) = Option.get !Params.zenon_version in
       vprintf "(* ... using zenon version [%d] (timeout: %fs) *)\n" zv f
     end;
     zenon_prove ob org_ob f res_cont
  | Method.LS4 f ->
     vprintf "(* ... using LS4 *)\n";
     ls4_prove ob org_ob  f res_cont
  | Method.Isabelle (tmo, tac) ->
     vprintf "(* ... using isabelle tactic %s (%g s) *)\n" tac tmo;
     isabelle_prove ob org_ob tmo tac res_cont
  | Method.SmtT f -> (* FIXME remove *)
     vprintf "(* ... using the default SMT solver *)\n" ;
     smt_solve ob org_ob f res_cont
  | Method.Cvc3T f -> (* FIXME remove *)
     vprintf "(* ... using CVC3 *)\n" ;
     cvc3_solve ob org_ob f res_cont
  | Method.YicesT f -> (* FIXME remove *)
     vprintf "(* ... using Yices *)\n" ;
     yices_solve ob org_ob f res_cont
  | Method.Z3T f -> (* FIXME remove *)
     vprintf "(* ... using Z3 *)\n" ;
     z3_solve ob org_ob f res_cont
  | Method.Smt2lib f -> (* FIXME remove *)
     vprintf "(* ... using SMTLIB(2) *)\n" ;
     smt_solve ob org_ob f res_cont
  | Method.Smt2z3 f ->
     vprintf "(* ... using Z3(2) *)\n" ;
     z3_solve ob org_ob f res_cont
  | Method.Smt3 (f, rlimit) ->
     vprintf "(* ... using SMT(v3) *)\n" ;
     smt_solve ~rlimit ob org_ob f res_cont
  | Method.Z33 (f, rlimit) ->
     vprintf "(* ... using Z3(v3) *)\n" ;
     z3_solve ~rlimit ob org_ob f res_cont
  | Method.Cvc33 f ->
     vprintf "(* ... using cvc5 *)\n" ;
     cvc3_solve ob org_ob f res_cont
  | Method.Yices3 f ->
     vprintf "(* ... using Yices(v3) *)\n" ;
     yices_solve ob org_ob f res_cont
  | Method.Verit f ->
     vprintf "(* ... using Verit *)\n" ;
     verit_solve ob org_ob f res_cont
  | Method.Zipper f ->
     vprintf "(* ... using Zipperposition *)\n" ;
     zipper_prove ob org_ob f res_cont
  | Method.Spass f ->
     vprintf "(* ... using Spass *)\n" ;
     spass_solve ob org_ob f res_cont
  | Method.Tptp f ->
     vprintf "(* ... using default TPTP prover *)\n" ;
     tptp_solve ob org_ob f res_cont
  | Method.Cooper ->
     vprintf "(* ... using Cooper's method *)\n" ;
     Errors.warn "Cooper's method is not available any more.\n";
     let res = NTriv (RFail None, meth) in
     Toolbox.print_new_res ob res (Errors.get_warnings ()) None;
     save methname "" res;
     Schedule.Immediate false
  | Method.ExpandENABLED ->
     (* TODO: use `Util.printf` ? *)
     print_string "(* ... unexpected expansion of `ENABLED` *)\n";
     assert false
  | Method.ExpandCdot ->
     print_string "(* ... unexpected expansion of `\\cdot` *)\n";
     assert false
  | Method.AutoUSE ->
     print_string "(* ... unexpected auto-expansion of definitions *)\n";
     assert false
  | Method.Lambdify ->
     print_string "(* ... unexpected lambdification *)\n";
     assert false
  | Method.ENABLEDaxioms ->
     print_string "(* ... unexpected application of `ENABLED` axioms *)\n";
     assert false
  | Method.ENABLEDrewrites ->
     print_string "(* ... unexpected application of `ENABLED` rewrites *)\n";
     assert false
  | Method.ENABLEDrules ->
     print_string "(* ... unexpected application of `ENABLED` rules *)\n";
     assert false
  | Method.LevelComparison ->
     print_string "(* ... unexpected level comparison *)\n";
     assert false
  | Method.Trivial ->
     vprintf "%s" ("(* ... using only TLAPM " ^
        "(trivial backend:  `Schedule.Immediate true` ) *)\n");
     Schedule.Immediate true
  | Method.Fail ->
     vprintf "(* ... failing *)\n" ;
     Schedule.Immediate false


(*****************************************************************************)


(* For reading, the function `Tlapm.process_obs.record`,
which is called from within the function `save_result` below.
*)
(*
let record
        (success: bool)
        (ob: Proof.T.obligation) =
    (* the number `obl_id \in Nat` that identifies the obligation `ob` *)
    let obl_id = Option.get ob.id in
    (* store the obligation id number in the internal table `treated` *)
    treated := IntSet.add obl_id !treated;
    (* if the prover (frontend or backend) succeeded, *)
    if success then (* then store the obligation id number in
                    the internal table `proved`
                    *)
        proved := IntSet.add obl_id !proved;
*)


let save_result fpout thyout record (r: package) =
    (* `record` is the function `Tlapm.process_obs.record` *)
    if r.proof <> "" then Isabelle.thy_write thyout r.final_form r.proof;
    (* write fingerprint and results to the fingerprints file `fpout` *)
    let fingerprint: string = Option.get r.final_form.fingerprint in
    Fpfile.fp_writes
        fpout fingerprint r.results;
    (* write results to the internal table `Tlapm.process_obs.treated` and
    only those obligations whose proof succeeded in the internal table
    `Tlapm.process_obs.proved`
    *)
    let f res =
        match res with
        | Types.Triv
        | Types.NTriv (Types.RSucc, _) ->
            record true r.final_form
        | _ ->
            record false r.final_form  (* filter obligations that have not been
                proved, so that they are not added to the `IntSet` `proved`.
                *)
        in
    List.iter f r.results


(*
type Proot.T.obligation = {
    id  : int option;
    obl : sequent wrapped;
    fingerprint : string option;
    kind : obligation_kind;
}
*)


let expr_from_obl
        (ob: Proof.T.obligation):
            Expr.T.expr =
    (* Return expression for the sequent of the proof obligation `obl`. *)
    let sequent_wrapped: Expr.T.sequent wrapped = ob.obl in
    let sequent: Expr.T.sequent = sequent_wrapped.core in
    let expr_: Expr.T.expr_ = Sequent sequent in
    (* let expr: Expr.T.expr = noprops expr_ in *)
    expr_ @@ ob.obl


let obl_from_expr
        (expr: Expr.T.expr)
        (ob: Proof.T.obligation):
            Proof.T.obligation =
    (* Return proof obligation `obl` with the sequent from `expr`. *)
    match expr.core with
    | Sequent sequent ->
        let sequent_wrapped = {ob.obl with core = sequent} in
        (* the properties of `ob.obl` are propagated, because they are used in
        Toolbox messages.
        *)
        {ob with obl = sequent_wrapped}
    | _ -> failwith "Backend.Prep.obl_from_expr"


let prune_context ob =
  (* Drop context hypotheses the obligation cannot reach.

     After `expand_defs` has inlined the visible definitions, the obligation
     still carries every hidden definition and fact imported by `INSTANCE` --
     most of which a given goal never references.  This pass keeps only the
     hypotheses transitively reachable, via de Bruijn references, from the goal
     and the facts, and drops the rest, renumbering with the same
     substitution machinery as `expand_defs`.

     Only UNREFERENCED HIDDEN hypotheses are dropped, of two kinds: hidden
     operator/pragma definitions (opaque declarations: when nothing
     transitively refers to one, the backends never see it) and hidden facts
     (a fact is hidden here only when the obligation does not cite it -- a
     `BY`/`USE` citation marks it Visible during proof generation, before this
     pass -- and the backend translations only assert visible facts, so an
     unreferenced hidden fact is dead weight carried through every backend
     encoding pass; dropping a premise can also never turn an unprovable
     sequent provable).  Everything else is kept -- all declarations
     (`Fresh`/`Flex`/`FreshTuply`), recursive/instance definitions, visible or
     referenced hypotheses; un-analyzable hypotheses conservatively keep all
     their predecessors.

     Self-checking: a dropped slot is filled with a distinctive
     `Opaque "__pruned__"`.  Because dropped hypotheses are unreachable, it
     never appears in the result; a reachability bug would surface as that
     opaque leaking into an obligation (a failing proof), never as a silent
     miscompilation. *)
  let sq = ob.obl.core in
  let n = Deque.size sq.context in
  if n = 0 then ob else begin
    let arr = Array.of_list (Deque.to_list sq.context) in  (* arr.(0) = front *)
    let keep = Array.make n false in
    let mark m fv =
      (* mark the positions referenced by free indices `fv` of a node whose
         enclosing context has size `m` (de Bruijn index k -> position m - k) *)
      Util.Coll.Is.iter
        (fun k -> let pos = m - k in if pos >= 0 && pos < n then keep.(pos) <- true)
        fv
    in
    let mark_all_before p = for q = 0 to p - 1 do keep.(q) <- true done in
    (* seed: keep everything except hidden operator/pragma definitions and
       hidden (uncited) facts *)
    for p = 0 to n - 1 do
      (match arr.(p).core with
        | Defn ({core = (Operator _ | Bpragma _)}, _, Hidden, _) -> ()
        | Fact (_, Hidden, _) -> ()
        | _ -> keep.(p) <- true)
    done;
    (* the goal references hypotheses at any depth *)
    mark n (Expr.Collect.fvs sq.active);
    (* close: references point strictly front-ward, so one rear-to-front pass
       reaches the transitive closure *)
    for p = n - 1 downto 0 do
      if keep.(p) then begin
        match arr.(p).core with
          | Defn ({core = Operator (_, e)}, _, _, _)
          | Defn ({core = Bpragma (_, e, _)}, _, _, _) -> mark p (Expr.Collect.fvs e)
          | Fact (e, _, _) -> mark p (Expr.Collect.fvs e)
          | Fresh (_, _, _, Bounded (dom, _)) -> mark p (Expr.Collect.fvs dom)
          | Fresh _ | Flex _ | Defn ({core = Recursive _}, _, _, _) -> ()
          | _ -> mark_all_before p
      end
    done;
    (* rebuild: `bump s` under a kept hypothesis, `scons placeholder s` to drop *)
    let rec fold s i kept cx = match Deque.front cx with
      | None -> (s, kept)
      | Some (h, hs) ->
          if keep.(i) then fold (bump s) (i + 1) (Deque.snoc kept (app_hyp s h)) hs
          else fold (scons (Opaque "__pruned__" @@ h) s) (i + 1) kept hs
    in
    let (s, context) = fold (shift 0) 0 Deque.empty sq.context in
    let active = app_expr s sq.active in
    { ob with obl = { ob.obl with core = { context ; active } } }
  end

(* Cross-obligation prefix cache for the normalization step of
   [normalize_expr], i.e. `Expr.Elab.normalize` followed by
   `Expr.Levels.rm_expr_level` (the stale-level clearing of issue #355),
   same principle as [expand_defs_cached]: consecutive obligations share
   a long physically-identical (==) context prefix, and all three passes
   visit hypotheses left to right with a state that only ever grows (the
   scx of each pass's already-visited prefix), so the visit can resume
   after the shared prefix instead of re-processing all of it.
   Checkpoint [i] stores, after the first [i] hypotheses, the scx of the
   let pass, of the except pass and of the level-clearing pass, and the
   final output hypotheses.

   The except pass runs only when the whole sequent is non-temporal
   (decided on the input sequent, as `Expr.Elab.normalize` does), so
   temporal and non-temporal obligations resume from separate slots:
   one per kind, so that an obligation of one kind does not discard
   the checkpoints of the other (with a single slot, each switch of
   kind recomputed the whole context).

   Equivalence with
   [rm_expr_level cx (Expr.Elab.normalize cx (Sequent sq))], cx empty:
   [normalize] applies the let pass to the whole sequent, then (if
   non-temporal) the except pass to its result; [rm_expr_level] then
   visits the result.  Each visitor's sequent case folds the hypotheses
   through [#hyp], threading its own scx, then visits the active with
   the full scx.  Interleaving the passes per hypothesis is the same
   computation: the input of pass k at position i (the output of pass
   k-1 for hypothesis i) and its scx (pass k's own threaded state over
   [0..i)) do not depend on the interleaving.  The pass order is the
   upstream one (let, then except, then level clearing).  Under
   [--debug noprepcache] the uncached upstream code runs instead. *)
let rm_level_visitor = object
  inherit [unit] Expr.Levels._rm_expr_level
end

let elab_cache :
    (Expr.T.hyp array
     * (Expr.T.hyp Deque.dq * Expr.T.hyp Deque.dq
        * Expr.T.hyp Deque.dq * Expr.T.hyp Deque.dq) array) ref array
  (* index 0: temporal obligations; 1: non-temporal ones *)
  = [| ref ([||], [||]) ; ref ([||], [||]) |]

let elab_normalize_cached ob =
  let sq = ob.obl.core in
  let nte = Expr.Elab.non_temporal (noprops (Expr.T.Sequent sq)) in
  let raw = Array.of_list (Deque.to_list sq.context) in
  let n = Array.length raw in
  let slot = elab_cache.(if nte then 1 else 0) in
  let (craw, cstates) = !slot in
  let m = min n (Array.length craw) in
  let l = ref 0 in
  while !l < m && raw.(!l) == craw.(!l) do incr l done;
  let l = !l in
  let empty4 = (Deque.empty, Deque.empty, Deque.empty, Deque.empty) in
  let states = Array.make (n + 1) empty4 in
  (* when [m = 0], [l = 0] and only the empty checkpoint 0 is used *)
  if m > 0 then Array.blit cstates 0 states 0 (l + 1);
  let rec fold i ((lcx, ecx, rcx, outs) as st) =
    if i = n then st
    else begin
      let ((), lcx), h = Expr.Elab.let_normalize_hyp ((), lcx) raw.(i) in
      let (h, ecx) =
        if nte then
          let ((), ecx), h = Expr.Elab.except_normalize_hyp ((), ecx) h in
          (h, ecx)
        else (h, ecx)
      in
      let ((), rcx), h = rm_level_visitor#hyp ((), rcx) h in
      let st = (lcx, ecx, rcx, Deque.snoc outs h) in
      states.(i + 1) <- st;
      fold (i + 1) st
    end
  in
  let (lcx, ecx, rcx, outs) = fold l states.(l) in
  let active = Expr.Elab.let_normalize ((), lcx) sq.active in
  let active = if nte then Expr.Elab.except_normalize ((), ecx) active
               else active in
  let active = rm_level_visitor#expr ((), rcx) active in
  slot := (raw, states);
  { ob with obl = { ob.obl with core = { context = outs ; active } } }

let normalize_expr ob =
    print_obl_and_msg ob (
        "Proof obligation before `Backend.Prep.expand_defs`:\n");
    let ob =
      if Params.debugging "noprepcache" then expand_defs ?what:None ob
      else if Sys.getenv_opt "TLAPM_CHECK_EXPANDCACHE" <> None then begin
        (* Differential oracle (validation mode only): the cached
           expansion must equal the uncached one. *)
        let cached = expand_defs_cached ob in
        let whole = expand_defs ?what:None ob in
        if not (Expr.Eq.expr (noprops (Expr.T.Sequent cached.obl.core))
                  (noprops (Expr.T.Sequent whole.obl.core))) then begin
          Util.eprintf ~at:ob.obl
            "TLAPM_CHECK_EXPANDCACHE: cached expansion diverges on \
             obligation %d" (Option.default (-1) ob.id);
          failwith "Backend.Prep.expand_defs_cached: oracle mismatch"
        end;
        cached
      end else expand_defs_cached ob
    in
    print_obl_and_msg ob (
        "Proof obligation after `Backend.Prep.expand_defs` and " ^
        "before `Expr.Elab.normalize`:\n");
    let ob =
      if Params.debugging "noprepcache" then begin
        let expr: Expr.T.expr =
            let expr = expr_from_obl ob in
            let cx = Deque.empty in
            let expr = Expr.Elab.normalize cx expr in
            Expr.Levels.rm_expr_level cx expr in
        obl_from_expr expr ob
      end else if Sys.getenv_opt "TLAPM_CHECK_ELABCACHE" <> None then begin
        (* Differential oracle: run BOTH the cached fold and the original
           whole-sequent normalization on every obligation and compare
           the resulting terms structurally (not their print).  Any
           divergence is fatal and locates the obligation.  Validation
           mode only — twice the normalization cost. *)
        let cached = elab_normalize_cached ob in
        let whole =
          let cx = Deque.empty in
          let expr = Expr.Elab.normalize cx (expr_from_obl ob) in
          obl_from_expr (Expr.Levels.rm_expr_level cx expr) ob in
        let eq =
          Expr.Eq.expr
            (noprops (Expr.T.Sequent cached.obl.core))
            (noprops (Expr.T.Sequent whole.obl.core)) in
        (* [Expr.Eq] ignores properties, so compare the level
           annotations separately (issue #355: none may survive). *)
        let count_levels sq =
          let n = ref 0 in
          let tick w = if Expr.Levels.has_level w then incr n in
          let visitor = object
            inherit [unit] Expr.Visit.iter as super
            method! expr scx e = tick e; super#expr scx e
            method! hyp scx h = tick h; super#hyp scx h
            method! defn scx d = tick d; super#defn scx d
          end in
          ignore (visitor#sequent ((), Deque.empty) sq);
          !n in
        let eq = eq && count_levels cached.obl.core
                       = count_levels whole.obl.core in
        if not eq then begin
          Util.eprintf ~at:ob.obl
            "TLAPM_CHECK_ELABCACHE: cached normalization diverges from \
             the whole-sequent one on obligation %d"
            (Option.default (-1) ob.id);
          failwith "Backend.Prep.elab_normalize_cached: oracle mismatch"
        end;
        cached
      end else
        elab_normalize_cached ob
    in
    print_obl_and_msg ob "Proof obligation after `Expr.Elab.normalize`:\n";
    ob


let invert_renaming ob =
    (* Map parameter names in `\E` bounds to variable names. *)
    let expr = expr_from_obl ob in
    let expr =
        let cx = Deque.empty in
        Expr.Action.invert_renaming cx expr in
    let ob = obl_from_expr expr ob in
    ob


let expand_enabled_cdot ob
        ~(expand_enabled:bool)
        ~(expand_cdot:bool)
        ~(autouse: bool)
        ~(apply_lambdify: bool)
        ~(enabled_axioms: bool)
        ~(enabled_rewrites: bool)
        ~(enabled_rules: bool)
        ~(level_comparison: bool)
        ~(used_identifiers: string list Lazy.t) =
    (* Instantiate modules, use de Bruijn indices, expand action operators,
    automatically expand definitions necessary for soundness of expanding
    the operators `ENABLED` and `\cdot`.
    *)
    print_obl_and_msg ob (
        "Proof obligation before `Expr.Action.expand_action_operators`:\n");
    let expr = expr_from_obl ob in
    let expr: Expr.T.expr = begin
        if expand_enabled || expand_cdot then begin
            let cx = Deque.empty in
            Expr.Action.expand_action_operators
            (* Expr.Action_quadratic.expand_action_operators *)
            (* Expr.Action_iter.expand_action_operators *)
                cx expr
                ~expand_enabled:expand_enabled
                ~expand_cdot:expand_cdot
                ~autouse:autouse
                ~used_identifiers:(Lazy.force used_identifiers)
        end
        else if apply_lambdify then begin
            let cx = Deque.empty in
            Expr.Action.lambdify
                cx expr
                ~lambdify_enabled:apply_lambdify
                ~lambdify_cdot:apply_lambdify
                ~autouse:autouse
                ~used_identifiers:(Lazy.force used_identifiers)
        end
        else if level_comparison then begin
            let cx = Deque.empty in
            Expr.LevelComparison.check_level_change
                cx expr
        end
        else if enabled_axioms then begin
            let cx = Deque.empty in
            Expr.Action.enabled_axioms cx expr
        end
        else if enabled_rewrites then begin
            let cx = Deque.empty in
            Expr.Action.enabled_rewrites cx expr
        end
        else if enabled_rules then begin
            (* TODO: rename property to enabledrules *)
            if Expr.T.has_enabledaxioms expr then begin
                (* print_string "expr has ENABLEDrules property ===\n"; *)
                if not (Expr.T.get_enabledaxioms ob.obl) then
                    failwith "ENABLEDrules depends on assumptions of level > 1 \n\n"
                end;
            let cx = Deque.empty in
            Expr.Action.enabled_rules cx expr
        end
        else
            expr
        end in
    let ob = obl_from_expr expr ob in
    print_obl_and_msg ob (
        "Proof obligation after `Expr.Action.expand_action_operators` " ^
        "(expansion of `ENABLED`, `\\cdot`, and definitions for soundness):\n");
    ob


let normalize_expand ob fpout thyout record
        ~(expand_enabled:bool)
        ~(expand_cdot:bool)
        ~(autouse: bool)
        ~(apply_lambdify: bool)
        ~(enabled_axioms: bool)
        ~(enabled_rewrites: bool)
        ~(enabled_rules: bool)
        ~(level_comparison: bool) =
    (* Needed only to pick fresh names when `ENABLED` or `\cdot` are
       expanded or lambdified: computed on demand, as visiting the whole
       sequent was a large part of the preparation of every obligation.
       The input [ob] is immutable, so forcing later gives the same list. *)
    let used_identifiers = lazy begin
        let expr = expr_from_obl ob in
        let cx = Deque.empty in
        let identifiers = Expr.Visit.collect_identifiers cx expr in
        (*
        print_string "Identifiers:\n";
        List.iter (fun v -> print_string v; print_string ", ") identifiers;
        *)
        identifiers end in
    let ob = normalize_expr ob in
    try
        let ob = expand_enabled_cdot
            ob ~expand_enabled ~expand_cdot ~autouse
            ~apply_lambdify ~enabled_axioms ~enabled_rewrites
            ~enabled_rules ~level_comparison
            ~used_identifiers in
        (* NOTE: context pruning happens later, on the backend path only
           (see `frontend_ob` in `ship`): the triviality check consumes this
           function's result and discharges support obligations by finding a
           fact -- hidden ones included -- equal to the goal, so pruning here
           would lose those premises. *)
        (ob, true)
    with Failure msg ->
        (* `msg` is the message from soundness checks,
        which describes which soundness check failed,
        and how the input module could possibly be changed to
        pass the soundness check.
        *)
    begin
        assert (expand_enabled || expand_cdot || apply_lambdify
            || enabled_axioms || enabled_rewrites
            || enabled_rules || level_comparison);
        (* !cleanup (); *)
        (* let warnings: string = Errors.get_warnings () in *)
        let warnings = (msg ^ "\nObligation:\n\n") in
            (* `warnings` is prepended to
            the obligation, within the Toolbox message that is printed by the
            function `Backend.Toolbox.toolbox_print`.

            This assignment results in `msg` appearing in the Toolbox message
            both:

            - in the field `@!!reason:`, and

            - in the field `@!!obl:`, prepended to the obligation.
            *)
        let res_cont =
            (* TODO: consider case of multiple frontends,
            and whether to iterate through all the frontends and
            record the results in the fingerprints file
            *)
            let meth = if expand_enabled then
                            Method.ExpandENABLED
                        else if expand_cdot then begin
                            Method.ExpandCdot
                        end else if apply_lambdify then begin
                            Method.Lambdify
                        end else if enabled_axioms then begin
                            Method.ENABLEDaxioms
                        end else if enabled_rewrites then begin
                            Method.ENABLEDrewrites
                        end else if enabled_rules then begin
                            Method.ENABLEDrules
                        end else begin
                            assert level_comparison;
                            Method.LevelComparison
                        end
                    in
            let save log proof res =
                let r = {
                    Types.final_form = ob;
                    Types.log = [log];
                    Types.proof = proof;
                    Types.results = [res];
                    } in
                save_result fpout thyout record r
                in
            make_res_cont (lazy ob) meth save
            in
        (* let result: Method.result = Method.Proved msg in *)
        let result: Method.result = Method.NotTried msg in
        (* let result: Method.result = Method.Failed "" in *)
        let time_used: float option = None in
        let _ = res_cont warnings result time_used in
        ();
        (* assert false; *)
        (* let schedule: Schedule.computation = Schedule.Immediate false
        in ignore schedule ; *)
        let new_seq =
                {ob.obl.core with active = noprops (Internal Builtin.FALSE)}
            in
        let ob = {ob with obl = {ob.obl with core = new_seq}} in
        (ob, false)
    end


(*
let normalize ob = debug_time "normalize" normalize ob
*)

(*****************************************************************************)

type meth_or_premeth =
  | Meth of Method.t
  | Premeth of (Util.hint * backend_args) list list

let compute_meth def args usept =
  let prover = ref None in
  let prover_loc = ref None in
  let timeout = ref None in
  let rlimit = ref None in
  let tactic = ref None in
  (* A string budget of the form "rN" (e.g. "r5") denotes a deterministic Z3
     `rlimit` budget rather than a wall-clock timeout (see issue #281). N is a
     multiple of a fixed base resource count, so a small readable budget like
     "r5" is meaningful; unlike a timeout the outcome does not depend on the
     machine's speed. *)
  let parse_rlimit at s =
    let bad () =
      Errors.err ~at
        "Invalid SMT budget %S: expected a number of seconds (wall-clock \
         timeout), or a deterministic Z3 rlimit budget of the form \"rN\" \
         (e.g. \"r5\")."
        s;
      raise Exit
    in
    let n = String.length s in
    if n >= 2 && (s.[0] = 'r' || s.[0] = 'R') then
      match float_of_string_opt (String.sub s 1 (n - 1)) with
      | Some f when Float.is_finite f && f > 0. ->
         let scaled =
           Float.min (f *. float_of_int Method.rlimit_base)
                     (float_of_int Method.max_rlimit)
         in
         (* Never let a positive budget truncate to 0: Z3 reads `rlimit 0` as
            "no limit", which would be the opposite of a tiny budget. *)
         let r = int_of_float scaled in
         rlimit := Some (if r < 1 then 1 else r)
      | _ -> bad ()
    else bad ()
  in
  let rec read def args =
    match def with
    | [] ->
       if args <> [] then begin
         Errors.err ~at:usept "Too many arguments";
         raise Exit;
       end;
    | ({core = "prover"} as defpt, a) :: t ->
       begin match a with
       | Bstring s ->
          prover := Some s;
          prover_loc := Some (() @@ defpt);
          read t args;
       | Bdef ->
          begin match args with
          | {core = String s} :: tt ->
             prover := Some s;
             prover_loc := Some (() @@ usept);
             read t tt;
          | x :: tt ->
             Errors.err ~at:x "This argument should be a string (prover name)";
             raise Exit;
          | [] ->
             Errors.err ~at:usept "Some arguments are missing";
             raise Exit;
          end
       | _ ->
          Errors.err ~at:defpt "Argument should be a string or @";
          raise Exit;
       end
    | ({core = "timeout"} as defpt, a) :: t ->
       begin match a with
       | Bfloat f ->
          timeout := Some f;
          read t args;
       | Bstring s ->
          parse_rlimit (() @@ defpt) s;
          read t args;
       | Bdef ->
          begin match args with
          | {core = Num (s1, s2)} :: tt ->
             timeout := Some (float_of_string (Printf.sprintf "%s.%s" s1 s2));
             read t tt;
          | {core = String s} as x :: tt ->
             parse_rlimit x s;
             read t tt;
          | x :: tt ->
             Errors.err ~at:x
               "This argument should be a number of seconds (wall-clock \
                timeout), or a deterministic Z3 rlimit budget of the form \
                \"rN\" (e.g. \"r5\")";
             raise Exit;
          | [] ->
             Errors.err ~at:usept "Some arguments are missing";
             raise Exit;
          end
       end
    | ({core = "tactic"} as defpt, a) :: t ->
       begin match a with
       | Bstring s ->
          tactic := Some s;
          read t args
       | Bdef ->
          begin match args with
          | {core = String s} :: tt ->
             tactic := Some s;
             read t tt;
          | x :: tt ->
             Errors.err ~at:x "This argument should be a string (proof tactic)";
             raise Exit;
          | [] ->
             Errors.err ~at:usept "Some arguments are missing";
             raise Exit;
         end
       | _ ->
          Errors.err ~at:defpt "Argument should be a string or @";
          raise Exit;
       end
    | ({core = kwd} as defpt, a) :: t ->
       Errors.err ~at:defpt
                  "Unknown keyword in proof method definition: %s" kwd;
       raise Exit;
  in
  begin try read def args;
  with Exit -> failwith "error in prover specification"
  end;
  (* When a Z3 `rlimit` budget is given, the wall-clock timeout is disabled
     (set to infinity) so that the deterministic budget alone bounds Z3. *)
  let smt_budget default =
    match !rlimit with
    | Some _ -> (infinity, !rlimit)
    | None -> (Option.default default !timeout, None)
  in
  let meth = match !prover with  (* FIXME should factor with Params.mk_meth *)
  | Some "zenon" ->
     let tmo = Option.default Method.default_zenon_timeout !timeout in
     Method.Zenon tmo
  | Some "isabelle" ->
     let tmo = Option.default Method.default_isabelle_timeout !timeout in
     let tac = Option.default Method.default_isabelle_tactic !tactic in
     Method.Isabelle (tmo, tac)
  | Some "yices" ->
     let tmo = Option.default Method.default_yices_timeout !timeout in
     Method.Yices3 tmo;
  | Some "ls4" ->
     let tmo = Option.default Method.default_ls4_timeout !timeout in
     Method.LS4 tmo;
  | Some "z3" ->
     let (tmo, r) = smt_budget Method.default_z3_timeout in
     Method.Z33 (tmo, r);
  | Some "smt" ->
     let (tmo, r) = smt_budget Method.default_smt_timeout in
     Method.Smt3 (tmo, r);
  | Some "cvc3" ->
     let tmo = Option.default Method.default_cvc3_timeout !timeout in
     Method.Cvc33 tmo;
  | Some "cooper" -> Method.Cooper
  | Some "fail" -> Method.Fail
  | Some "smt2lib" ->
     let (tmo, r) = smt_budget Method.default_smt2_timeout in
     Method.Smt3 (tmo, r)
  | Some "smt2z3" ->
     let (tmo, r) = smt_budget Method.default_smt2_timeout in
     Method.Z33 (tmo, r)
  | Some "smt3" ->
     let (tmo, r) = smt_budget Method.default_smt2_timeout in
     Method.Smt3 (tmo, r)
  | Some "z33" ->
     let (tmo, r) = smt_budget Method.default_smt2_timeout in
     Method.Z33 (tmo, r)
  | Some "cvc33" | Some "cvc5" ->
     let tmo = Option.default Method.default_smt2_timeout !timeout in
     Method.Cvc33 tmo
  | Some "yices3" ->
     let tmo = Option.default Method.default_smt2_timeout !timeout in
     Method.Yices3 tmo
  | Some "verit" ->
     let tmo = Option.default Method.default_smt2_timeout !timeout in
     Method.Verit tmo
  | Some "zipper" ->
     let tmo = Option.default Method.default_zipper_timeout !timeout in
     Method.Zipper tmo
  | Some "spass" ->
     let tmo = Option.default Method.default_spass_timeout !timeout in
     Method.Spass tmo
  | Some "tptp" ->
     let tmo = Option.default Method.default_tptp_timeout !timeout in
     Method.Tptp tmo
  | Some "expandenabled" ->
     Method.ExpandENABLED
  | Some "expandcdot" ->
     Method.ExpandCdot
  | Some "autouse" ->
     Method.AutoUSE
  | Some "lambdify" ->
     Method.Lambdify
  | Some "enabledaxioms" ->
     Method.ENABLEDaxioms
  | Some "enabledrewrites" ->
     Method.ENABLEDrewrites
  | Some "enabledrules" ->
     Method.ENABLEDrules
  | Some "levelcomparison" ->
     Method.LevelComparison
  | Some "trivial" ->
     Method.Trivial
  | Some s ->
     Errors.err ?at:!prover_loc "Unknown prover: %s" s;
     failwith "error in prover specification";
  | None ->
     let defpt =
       match def with
       | [] -> assert false  (* the parser ensures this cannot happen *)
       | (defpt, _) :: _ -> defpt
     in
     Errors.err ~at:defpt "Missing prover name";
     failwith "error in prover specification"
  in
  (* A Z3 `rlimit` budget only makes sense for the Z3-based backends. *)
  if !rlimit <> None && Method.smt_rlimit meth = None then begin
    Errors.err ~at:usept
      "A Z3 rlimit budget (\"rN\") is only supported by the SMT and Z3 \
       backends.";
    failwith "error in prover specification"
  end;
  meth


(* Stabilizer for the two [find_meth] branches that rebuild a hypothesis with
   the properties of the defined operator's NAME node (the historical
   behavior, which downstream code may rely on).  The rebuild is a pure
   per-node function, but a fresh node per obligation would break the
   physical (==) sharing of the context prefix across obligations that the
   preparation caches depend on, so the node rebuilt for the previous
   obligation is reused whenever the input node at the same position is
   physically the same. *)
let find_meth_stable : (hyp array * hyp array) ref = ref ([||], [||])

let find_meth ob =
  match query ob.obl Proof.T.Props.meth with
  | Some _ -> ob
  | None ->
     let meths = ref [] in
     let use_loc = ref Loc.unknown in
     let stack : (meth_or_premeth option) list ref = ref [] in
     let raw = Array.of_list (Deque.to_list ob.obl.core.context) in
     let (cin, cout) = !find_meth_stable in
     let out = Array.copy raw in
     let stable i rebuild =
       let h' =
         if i < Array.length cin && raw.(i) == cin.(i) then cout.(i)
         else rebuild ()
       in
       out.(i) <- h';
       h'
     in
     let f n h =
       match h.core with
       | Fact ({core = With (_, m)}, Visible, _) -> (* FIXME remove *)
          meths := [m] :: !meths ;
          stack := None :: !stack;
          h
       | Defn ({core = Bpragma (nm, _, l)} as def,
                wheredef, visibility, export) ->
           stack := Some (Premeth (l)) :: !stack;
           (* NB: rebuilt with the props of the pragma NAME node, as the
              original (shadowed) code did -- downstream reads them *)
           stable n (fun () ->
             Defn (def, wheredef, visibility, export) @@ nm)
       | Fact ({core = Apply ({core = Ix n}, ll)} as fac, Visible, _) ->
          begin match List.nth !stack (n-1) with
          | None ->
             stack := None :: !stack;
             h
          | Some (Premeth (l)) ->
             if Property.get h Proof.T.Props.use_location != !use_loc then begin
               meths := [];
               use_loc := Property.get h Props.use_location;
             end;
             let f x = compute_meth x ll fac in
             meths := (List.map f l) :: !meths;
             stack := None :: !stack;
             h
          | Some (Meth _) -> assert false  (* FIXME remove *)
          end
       | Defn ({core = Operator (nm, {core = With (_, m)})} as def,
               wheredef, Visible, export) ->  (* FIXME remove *)
          stack := Some (Meth m) :: !stack;
          stable n (fun () ->
            Defn (def, wheredef, Visible, export) @@ nm)
       | Fact ({core = Ix n} as fac, Visible, _) ->
          begin match List.nth !stack (n-1) with
          | None ->
             stack := None :: !stack;
             h
          | Some (Meth m) ->          (* FIXME remove *)
             meths := [m] :: !meths;
             stack := None :: !stack;
             h  (* was `Hidden` *)
          | Some (Premeth (l)) ->
             if Property.get h Proof.T.Props.use_location != !use_loc then begin
               meths := [];
               use_loc := Property.get h Props.use_location;
             end;
             let f x = compute_meth x [] fac in
             meths := (List.map f l) :: !meths;
             stack := None :: !stack;
             h
          end
       | _ ->
          stack := None :: !stack;
          h
     in
     let cx = Deque.map f ob.obl.core.context in
     find_meth_stable := (raw, out);
     let meths =
        match !meths with
        | [] -> !Params.default_method
        | m -> List.flatten (List.rev m)
     in
     let prover_meths = List.filter
         (fun x -> (
             (x <> Method.ExpandENABLED) &&
             (x <> Method.ExpandCdot) &&
             (x <> Method.AutoUSE) &&
             (x <> Method.Lambdify) &&
             (x <> Method.ENABLEDaxioms) &&
             (x <> Method.ENABLEDrewrites) &&
             (x <> Method.ENABLEDrules) &&
             (x <> Method.LevelComparison)
             ))
         meths in
     let meths =
       match prover_meths with
       | [] -> List.append meths !Params.default_method
       | m -> meths
     in
     let sq = { context = cx ; active = ob.obl.core.active } in
     let obl = sq @@ ob.obl in
     let obl = assign obl Proof.T.Props.meth meths in
     { ob with obl = obl }


let really_ship ob org_ob meth fpout thyout record =
  if !Params.printallobs then begin
    let tt = match meth with
    | Method.LS4 _ -> true
    | _ -> false in
    (* FIXME "normalized" not allowed in protocol (?) *)
    Toolbox.toolbox_print (Lazy.force org_ob) ~temp:tt "normalized" None None
                          (Method.timeout meth) None true None "" None;
  end;
  if !Params.noproving then
    Schedule.Immediate false
  else begin
    let ob = Lazy.force ob in
    let ob = if !Params.ob_flatten then flatten ob else ob in
    let save log proof res =
      let r = {
        Types.final_form = ob;
        Types.log = [log];
        Types.proof = proof;
        Types.results = [res];
      } in
      save_result fpout thyout record r
    in
    prove_with ob org_ob meth save
  end


(* TODO: constness visitor also called in frontends *)
let add_constness ob =
  let e = noprops (Expr.T.Sequent ob.obl.core) in
  let visitor = object (self: 'self)
    inherit Expr.Constness.const_visitor
  end in
  match visitor#expr ((), Deque.empty) e with
  | {core = Expr.T.Sequent sq} -> {ob with obl = sq @@ ob.obl}
  | _ -> assert false

let add_expr_level_nocache ob =
    let e = noprops (Expr.T.Sequent ob.obl.core) in
    let cx = Deque.empty in
    let e = Expr.Levels.compute_level cx e in
    match e with
    | {core=Expr.T.Sequent sq} -> {ob with obl = sq @@ ob.obl}
    | _ -> assert false

(* Cross-obligation cache for [add_expr_level], same principle as
   [expand_defs_cached]: [Expr.Levels.level_computation] is a [Visit.map]
   whose [#hyps] fold threads its own scx, so both the annotated form of a
   hypothesis and the scx after it are pure functions of the raw hypothesis
   and of the scx before it.  Checkpoint [i] stores, after the first [i]
   hypotheses, the threaded scx and the annotated output hypotheses (they
   differ: [level_computation#hyp] adjoins the hypothesis *before* tagging
   it with its own level, and returns the tagged one), and the visit
   resumes after the physically shared (==) prefix of the context.

   Equivalence with [add_expr_level_nocache]: that function feeds the sequent
   through [level_computation#expr], whose [Sequent] case is
   [self#sequent] = [#hyps] on the context then [#expr] on the active
   (mirrored here), plus a level annotation on the *outer* sequent node, which
   [add_expr_level_nocache] discards (it keeps only the inner sequent).  The
   per-node level memo ([exprlevel_cache]) is keyed on the physical identity of
   the elements of the context, which are the same objects on both paths.

   Reusing the annotated hypotheses also keeps the context physically shared
   across obligations downstream, which is what makes [expand_defs_cached] and
   [elab_normalize_cached] effective: [level_computation] rebuilds every node,
   so without this cache no two obligations would share a hypothesis. *)
let level_visitor = object
  inherit [unit] Expr.Levels.level_computation
end

let level_cache :
    (Expr.T.hyp array * (Expr.T.hyp Deque.dq * Expr.T.hyp Deque.dq) array) ref
  = ref ([||], [||])

let add_expr_level ob =
  if Params.debugging "noprepcache" then add_expr_level_nocache ob
  else begin
    let sq = ob.obl.core in
    let raw = Array.of_list (Deque.to_list sq.context) in
    let n = Array.length raw in
    let (craw, cstates) = !level_cache in
    let m = min n (Array.length craw) in
    let l = ref 0 in
    while !l < m && raw.(!l) == craw.(!l) do incr l done;
    let l = !l in
    let states = Array.make (n + 1) (Deque.empty, Deque.empty) in
    if m > 0 then Array.blit cstates 0 states 0 (l + 1);
    (* Past the shared prefix, keep reusing the previous obligation's
       results while its hypotheses are the same objects, or differ from
       them only in visibility: `BY DEF X` and `HIDE DEF X` replace the
       definition of X by a copy that keeps its definition body, its
       other fields and its properties ([Proof.Gen.set_defn]), so that
       the contexts of two consecutive obligations often differ only
       there, near the end of the module-level part.  The level
       computation does not read the visibility of a hypothesis
       ([level_computation#hyp] passes it through unchanged and no
       level depends on it), so the annotated hypothesis and the
       adjoined one are those of the previous obligation, with the new
       visibility.  Measured on the first 150 s of a module of 1316
       obligations (about 10 700 hypotheses each): the hypotheses
       recomputed after such differences fall from 677 742 to 12 558. *)
    let vis_only i = match raw.(i).core, craw.(i).core with
      | Defn (d1, w1, _, e1), Defn (d2, w2, _, e2) ->
          d1 == d2 && w1 = w2 && e1 = e2 && raw.(i).props == craw.(i).props
      | _ -> false
    in
    let last q = match Deque.rear q with
      | Some (_, x) -> x
      | None -> assert false
    in
    let revis h vis = match h.core with
      | Defn (d, w, _, e) -> { h with core = Defn (d, w, vis, e) }
      | _ -> assert false
    in
    let rec reuse i ((cx, outs) as st) =
      if i < m && (raw.(i) == craw.(i) || vis_only i) then begin
        let (ocx, oouts) = cstates.(i + 1) in
        let ch = last ocx and oh = last oouts in
        let (ch, oh) =
          if raw.(i) == craw.(i) then (ch, oh)
          else match raw.(i).core with
            | Defn (_, _, vis, _) -> (revis ch vis, revis oh vis)
            | _ -> assert false
        in
        let st = (Deque.snoc cx ch, Deque.snoc outs oh) in
        states.(i + 1) <- st;
        reuse (i + 1) st
      end else (i, st)
    in
    let rec fold i ((cx, outs) as st) =
      if i = n then st
      else begin
        let ((), cx), h = level_visitor#hyp ((), cx) raw.(i) in
        let st = (cx, Deque.snoc outs h) in
        states.(i + 1) <- st;
        fold (i + 1) st
      end
    in
    let (l, st) = reuse l states.(l) in
    let (cx, context) = fold l st in
    let active = level_visitor#expr ((), cx) sq.active in
    level_cache := (raw, states);
    let res = {ob with obl = { context ; active } @@ ob.obl} in
    if Sys.getenv_opt "TLAPM_CHECK_LEVELCACHE" <> None then begin
      (* Differential oracle for this cache, validation mode only: the
         fingerprint reads the level annotations, so equal fingerprints
         (plus structural equality) mean equal annotated obligations. *)
      let whole = add_expr_level_nocache ob in
      (* [Expr.Eq] ignores visibility, which the reuse above sets *)
      let vis h = match h.core with
        | Defn (_, _, v, _) | Fact (_, v, _) -> Some v
        | Fresh (_, _, _, Bounded (_, v)) -> Some v
        | _ -> None
      in
      let viss q = List.map vis (Deque.to_list q) in
      let ok =
        Expr.Eq.expr (noprops (Expr.T.Sequent res.obl.core))
                     (noprops (Expr.T.Sequent whole.obl.core))
        && viss res.obl.core.context = viss whole.obl.core.context
        && Fingerprints.fingerprint res = Fingerprints.fingerprint whole in
      if not ok then begin
        Util.eprintf ~at:ob.obl
          "TLAPM_CHECK_LEVELCACHE: cached level annotation diverges from \
           the uncached one on obligation %d"
          (Option.default (-1) ob.id);
        failwith "Backend.Prep.add_expr_level: oracle mismatch"
      end
    end;
    res
  end

let is_success st =
  match st with
  | Triv -> true  (* FIXME assert false -- trivial results are not in FP *)
  | NTriv (RSucc, _) -> true
  | _ -> false


let is_trivial x =
  try ignore (Lazy.force x); true with Nontrivial -> false


let prepare_obligation_with_effects ob fpout thyout record print =
  if print then begin
    print_obl_and_msg ob "Proof obligation before `find_meth`:\n"
  end;
  let ob = find_meth ob in
  if print then begin
    print_obl_and_msg ob "Proof obligation after `find_meth`:\n";
    Toolbox.print_ob_provers ob
  end;
  let meths = get ob.obl Proof.T.Props.meth in
  let expand_enabled = List.exists
      (fun x -> (x = Method.ExpandENABLED)) meths in
  let expand_cdot = List.exists
      (fun x -> (x = Method.ExpandCdot)) meths in
  let autouse = List.exists
      (fun x -> (x = Method.AutoUSE)) meths in
  let apply_lambdify = List.exists
      (fun x -> (x = Method.Lambdify)) meths in
  let enabled_axioms = List.exists
      (fun x -> (x = Method.ENABLEDaxioms)) meths in
  let enabled_rewrites = List.exists
      (fun x -> (x = Method.ENABLEDrewrites)) meths in
  let enabled_rules = List.exists
      (fun x -> (x = Method.ENABLEDrules)) meths in
  let level_comparison = List.exists
      (fun x -> (x = Method.LevelComparison)) meths in
  let meths = List.filter
      (fun x -> (
          (x <> Method.ExpandENABLED) &&
          (x <> Method.ExpandCdot) &&
          (x <> Method.AutoUSE) &&
          (x <> Method.Lambdify) &&
          (x <> Method.ENABLEDaxioms) &&
          (x <> Method.ENABLEDrewrites) &&
          (x <> Method.ENABLEDrules) &&
          (x <> Method.LevelComparison)
          ))
      meths in
  assert ((List.length meths) > 0);
  (* compute fingerprint:
      The fingerprint is computed before:
          - expanding definitions listed in `BY DEF`
          - normalizing expressions
          - auto-expanding definitions for sound `ENABLED`, `\cdot` expansion
          - replacing `ENABLED` and `\cdot` with rigid quantification
      The fingerprints include both the assertion and `BY` statement
      proof directives.
      *)
  if autouse then begin
    let p =
        lazy (normalize_expand (add_expr_level ob)
            fpout thyout record
            ~expand_enabled
            ~expand_cdot
            ~autouse
            ~apply_lambdify
            ~enabled_axioms
            ~enabled_rewrites
            ~enabled_rules
            ~level_comparison) in
    let (p1, expand_success) = Lazy.force p in
    let fp_ob = Fingerprints.write_fingerprint p1 in
    let p = lazy (fp_ob, expand_success) in
    (lazy fp_ob, p, meths)
  end else begin
    let const_fp_ob =
      lazy begin
        let ob = add_expr_level ob in
        Timing.start Timing.fp_compute ;
        Std.finally Timing.stop
          (Fingerprints.write_fingerprint) ob
      end
    in
    let p = lazy (normalize_expand (Lazy.force const_fp_ob)
            fpout thyout record
            ~expand_enabled
            ~expand_cdot
            ~autouse
            ~apply_lambdify
            ~enabled_axioms
            ~enabled_rewrites
            ~enabled_rules
            ~level_comparison)
    in
    (const_fp_ob, p, meths)
  end

(* This function is used also in the LSP server to get the fingerprint for
   an obligation with the ENABLED and Cdot expanded properly.
*)
let prepare_obligation ob =
  Out_channel.with_open_bin "/dev/null" (fun discard_out ->
  let discard_rec _ _ = () in
  let fp_ob, p, meths = prepare_obligation_with_effects ob discard_out discard_out discard_rec false in
  Lazy.force fp_ob)

(* This function is called on every obligation in the range selected by the
   user. It produces a [Schedule.t] that represents the job of proving this
   obligation.
*)
let ship ob fpout thyout record =
  (* Level-cache cells filled while preparing the previous obligation pin
     that obligation's contexts on shared syntax nodes; empty them so the
     memoization stays bounded to the obligations in flight. *)
  Expr.Levels.reset_caches ();
  vprintf "(* trying obligation %d generated from %s *)\n" (Option.get ob.id)
          (Util.location ~cap:false ob.obl);
  begin try
    let const_fp_ob, p, meths = prepare_obligation_with_effects ob fpout thyout record true in
    let prep_meth m =
      (* the tasks are prepared before any of them runs: empty the level
         cache again when this one runs (see above) *)
      Expr.Levels.reset_caches ();
      let ob = Lazy.force const_fp_ob in
      let m = Method.scale_time m !Params.timeout_stretch in
        (* retrieve results from fingerprints file *)
      let (to_do, to_print) = already_processed ob m in
      assert ((List.length to_print) <= 1);
        (* some method succeeded in proving ? *)
      let has_success = List.exists is_success to_print in
      (*
      let with_enabled_and_fp =
          if (to_do = None) && (not has_success) && expand_enabled then
            begin match List.hd to_print with
            | NTriv ((RFail r), m) ->
                let (normalize_expand_ob, _) = Lazy.force p in
                let ob = normalize_expand_ob in
                let ob = invert_renaming ob in
                let res = List.hd to_print in
                Toolbox.print_old_res ob res true;
                true
            | NTriv (RInt, m) -> false
            | NTriv (RSucc, m) -> assert false
            | Triv -> assert false
            end
          else false
        in
      *)
      (* attempting to prove, or noting that proof obligation is trivial *)
      if has_success then begin
        List.iter (fun st -> Toolbox.print_old_res ob st false) to_print;
        record true ob;
        Schedule.Immediate true
      end else begin
        let (p1, expand_success) = Lazy.force p in
        let normalize_expand_ob = lazy p1 in
        (* Note: triviality check must be done after expanding definitions *)
        let trivial_ob =
            try
                lazy (trivial
                        (Lazy.force normalize_expand_ob))
            with Failure msg ->
                lazy (trivial (Lazy.force const_fp_ob))
            in
        let result = begin
            try
                if is_trivial trivial_ob then begin
                    save_result fpout thyout record (Lazy.force trivial_ob);
                    Some (Schedule.Immediate true)
                end else begin
                    None
                end
            with Failure msg ->
                begin
                record false ob;
                Some (Schedule.Immediate false)
                end
            end
        in
        match result with
        | Some schedule -> schedule  (* is trivial *)
        | None -> (* nontrivial *)
      begin
        List.iter (fun st -> Toolbox.print_old_res ob st true) to_print;
        if to_print <> [] then record has_success ob;
        assert (to_do <> Some Method.ExpandENABLED);
        assert (to_do <> Some Method.ExpandCdot);
        assert (to_do <> Some Method.AutoUSE);
        assert (to_do <> Some Method.Lambdify);
        assert (to_do <> Some Method.ENABLEDaxioms);
        assert (to_do <> Some Method.ENABLEDrewrites);
        assert (to_do <> Some Method.ENABLEDrules);
        assert (to_do <> Some Method.LevelComparison);
        (* try backends only if any expansions of `ENABLED` and `\cdot` that
        have been requested have been completed successfully.
        *)
        if expand_success then
        begin
        match to_do with
        | None -> Schedule.Immediate has_success
        | Some meth ->
           let frontend_ob =
             (* Prune the context only on the backend path: it must happen
                after every expansion (`expand_defs`, `Expr.Elab.normalize`,
                the ENABLED/`\cdot` machinery) has introduced its references,
                and after the triviality check, which can discharge a support
                obligation from a hidden fact equal to the goal. *)
             match meth with
             (* The obligations sent to FOL backends are normalized using the
              * action frontend by default *)
             | Method.LS4 _ ->
                 lazy (Pltl.process_obligation
                           (prune_context
                              (Lazy.force normalize_expand_ob)))
             | _ ->
                 lazy (Action.process_obligation
                           (prune_context
                              (Lazy.force normalize_expand_ob)))
           in
           let tmo = !Params.backend_timeout *. !Params.timeout_stretch in
           print_obl_and_msg
               (Lazy.force frontend_ob)
               "Front-end returns the proof obligation:\n";
            (*
             assert ((not (
                 Expr.Eq.expr (Lazy.force normalize_expand_ob).obl.core.active
                                (noprops (Internal FALSE)) ))
                || (
                    Expr.Eq.expr (Lazy.force frontend_ob).obl.core.active
                                (noprops (Internal FALSE)) ) );
            *)
            let f () = really_ship frontend_ob normalize_expand_ob meth
                                fpout thyout record
            (* let f () = Schedule.Immediate false *)
           in
           begin
           (* When the method carries a deterministic Z3 `rlimit` budget, the
              wall-clock "internal timeout" watchdog is disabled so that the
              outcome depends only on the rlimit and stays reproducible under
              CPU load (see issue #281). Bounding the (deterministic) front-end
              processing by wall-clock time would otherwise reintroduce the very
              load-dependent non-determinism that `rlimit` is meant to remove. *)
           let outcome =
             if Method.smt_rlimit meth <> None
             then Some (f ())
             else Util.run_with_timeout tmo f ()
           in
           match outcome with
           | Some result -> result
           | None ->
                 let msg =
                    "\n\\* internal timeout while processing obligation\n" in
                 let res =
                    NTriv (RFail (Some (Cantwork "internal timeout")), m) in
                 Toolbox.print_new_res ob res msg (Some tmo);
                 record false ob;
                 Schedule.Immediate false
            end
        end else Schedule.Immediate false
      end
      end
    in
    List.map (fun x -> fun () -> prep_meth x) meths
  with Failure msg -> []
  end


let make_task fpout thyout record ob =
  match ob.id with
  | None -> (* FIXME I think this case is impossible -DD *)
     let msg =
       "Obligation (see below) contains forms not supported by Isabelle/TLA+"
     in
     let pr_obl ff =
       ignore (Expr.Fmt.pp_print_sequent (Deque.empty, Ctx.dot) ff ob.obl.core)
     in
     Util.eprintf ~at:ob.obl "%s@\n  @[<b0>%t@]@." msg pr_obl;
     (0, [])
  | Some id -> (id, ship ob fpout thyout record)
