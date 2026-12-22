(*
 * module/m_elab.ml --- elaborating modules
 *
 *
 * Copyright (C) 2008-2010  INRIA and Microsoft Corporation
 *)
open Ext
open Format
open Fmtutil
open Tla_parser
open Property
open Util.Coll
open Util

open Expr.T
open Expr.Subst
open Proof.T

open M_t


(* let debug = Printf.eprintf *)


(******************************************************************************)


let localize_axioms body =
  let rec spin prefix = function
    | [] -> List.rev prefix
    | mu :: mus ->
        begin match mu.core with
        | Axiom (nm, e) ->
            let (prefix, e) =
                (* [NOTE] e is shifted by 1 and moved into mus, then
                 * mus is shifted by -1 before spinning *)
              match nm with
              | None ->
                  (prefix, app_expr (shift 1) e)
              | Some nm ->
                  ((Definition
                      (Operator (nm, e) @@ mu, Proof Always, Visible, Export)
                    @@ mu)
                   :: prefix,
                   Ix 2 @@ mu)
            in
            let h = Fact (e, Visible, Always) @@ mu in
            let rec insert_ax rinits n = function
              | [] -> List.rev rinits
              | mu :: mus ->
                  begin match mu.core with
                  | Theorem (nm, sq, naxs, prf,prf_orig, summ) ->
                      let h = app_hyp (shift n) h in
                      let sq = app_sequent (shift 1) sq in
                      let sq = { sq with context = Deque.cons h sq.context } in
                      let mu =
                        Theorem (nm, sq, naxs + 1, prf, prf_orig, summ) @@ mu
                      in
                      insert_ax (mu :: rinits)
                                (if nm = None then n + 1 else n + 2)
                                mus
                  | _ ->
                      insert_ax (mu :: rinits) (n + hyp_size mu) mus
                end
            in
            let mus = insert_ax [] 0 mus in
            let (_, mus) = M_subst.app_modunits (shift (-1)) mus in
            spin prefix mus
        | _ ->
            spin (mu :: prefix) mus
        end
  in
  spin [] body

(******************************************************************************)

let salt_counter = ref 0
let salt oname =
  incr salt_counter;
  (oname.core ^ "$" ^ string_of_int !salt_counter) @@ oname


module StringMap = Util.Coll.Sm  (* Map.Make(String) *)
module StringSet = Util.Coll.Ss  (* Set.Make(String) *)

open Util

module HC = struct
  type t = hint
  let compare x y = Stdlib.compare x.core y.core
end

module HintMap = Util.Coll.Hm  (* Map.Make(HC) *)
module HintSet = Util.Coll.Hs  (* Set.Make(HC) *)


let module_parameters (tla_module: M_t.mule):
        StringSet.t =
    (* Return a `StringSet` containing the `VARIABLE` and `CONSTANT`
    identifiers declared in module scope in the module `tla_module`.
    *)
    let rec scan params = function
        | [] -> params
        | module_unit :: module_units ->
            let params = begin match module_unit.core with
                | Constants constants ->
                    let f = fun params (name, _) ->
                                StringSet.add name.core params in
                    List.fold_left f params constants
                | Variables variables ->
                    let f = fun params name ->
                                StringSet.add name.core params in
                    List.fold_left f params variables
                | _ -> params
            end in
            scan params module_units in
      scan StringSet.empty tla_module.core.body


let find_instantiated_module
        (instance: Expr.T.instance wrapped)
        (mcx: M_t.modctx):
            M_t.mule =
    let module_name = instance.core.inst_mod in
    let found_module = StringMap.mem module_name mcx in
    if not found_module then begin
        Errors.err ~at:instance
            "Module %S not found"
            module_name;
        failwith "Module.Elab.is_instance_of_module"
    end else
        let tla_module = StringMap.find module_name mcx in
        tla_module


let instance_substitution_to_map
        (instance: Expr.T.instance wrapped) =
    (* Roll given substitution into a map for efficient lookup *)
    let (instance_substitution: (hint * Expr.T.expr) list) =
        instance.core.inst_sub in
    let f = fun subst (var, expr) -> HintMap.add var expr subst in
    let substitution_map =
        List.fold_left f HintMap.empty instance_substitution in
    substitution_map


let assert_instance_substitutes_declared_identifiers
        substitution_map
        module_parameters
        (module_name: string):
            unit =
    (* Raise error if any instantiated parameter is not declared in the
    instantiated module.
    *)
    let check (op: hint) _ =
        if not (StringSet.mem op.core module_parameters) then begin
            Errors.err ~at:op "%s" (
                "Parameter " ^ op.core ^ " occurs in the statement " ^
                "`INSTANCE " ^ module_name ^ " WITH`, " ^
                "and is not declared in the module " ^ module_name ^ "\n");
            failwith "Module.Elab.instance_substitutes_declared_identifiers"
        end
        in
    HintMap.iter check substitution_map


let extend_context
        (cx: Expr.T.ctx)
        (instance_args: hints):
            Expr.T.ctx =
    (* Extend the context `cx` with the parameters that occur in the
    `WITH` of the statement `INSTANCE ModuleName WITH ...`.

    The parameters are declared as `CONSTANTS` of arity _ ,
    in module scope.
    *)
    let extend cx v =
        let fresh_op = Fresh (v, Shape_expr, Unknown, Unbounded) in
        let decl = fresh_op @@ v in
        Deque.snoc cx decl  (* append to module context *)
    in
    List.fold_left extend cx instance_args


let complete_with_statement_params
        inst
        substitution_map
        (module_parameters: StringSet.t)
        cx
            =
    (* Complete the substitution with the missing parameters *)
    let f s subst =
        if HintMap.mem (s @@ inst) subst then
            subst
        else
            match Expr.Anon.mem_named cx s with
            | false ->
                Errors.err ~at:inst "%s" (
                    "Required parameter " ^ s ^ " for module " ^
                    inst.core.inst_mod ^ " could not be inferred.\n");
                failwith "Module.Elab.complete_with_statement_params"
            | true ->
            HintMap.add (s @@ inst) (Opaque s @@ inst) subst
    in
    StringSet.fold f module_parameters substitution_map


let anonymize_substitution anon cx subst =
    HintMap.map (anon#expr ([], cx)) subst


let remove_pf mu =
    (* Erase proofs from module `mu`. *)
    match mu.core with
    | Theorem (nm, sq, naxs, prf, prf_orig, summ) ->
        Theorem (nm, sq, naxs, (Omitted Implicit @@ prf), prf_orig, summ) @@ mu
    | _ -> mu


let lambdify_expr cx expr =
    (* Both `ENABLED` and `\cdot` need to be lambdified for
    soundly performing module instantiation.
    So pass `true` for those options.
    *)
    let lambdify_enabled = true in
    let lambdify_cdot = true in
    let autouse = true in
    let used_identifiers = Expr.Visit.collect_identifiers
        cx expr in
    let expr = Expr.Action.lambdify cx expr
            ~lambdify_enabled:lambdify_enabled
            ~lambdify_cdot:lambdify_cdot
            ~autouse:autouse
            ~used_identifiers:used_identifiers in
        expr


let lambdify_definition cx df =
    let expr = match df.core with
        | Operator (_, expr) -> expr
        | Bpragma (_, expr, _) -> expr
        | _ -> assert false in
    let expr = match expr.core with
        | Lambda _  (* arity < _, ... > *)
        | _ ->  (* arity _ *)
            let expr = lambdify_expr cx expr in
            Expr.Levels.rm_expr_level cx expr
        in
    let core = match df.core with
        | Operator (name, _) -> Operator (name, expr)
        | Bpragma (name, _, backend_args) -> Bpragma (name, expr, backend_args)
        | _ -> assert false in
    let df = core @@ df in
    Expr.Levels.rm_level df


let get_sequent expr = match expr.core with
    | Sequent sq -> sq
    | _ -> assert false


let lambdify_sequent cx (sq: Expr.T.sequent) =
    let sq_expr = noprops (Sequent sq) in
    let expr = lambdify_expr cx sq_expr in
    let expr = Expr.Levels.rm_expr_level cx expr in
    get_sequent expr


let lambdify_enabled_cdot cx mus =
    (* Lambdify `ENABLED` and `\cdot` in theorems and definitions. *)
    let visitor = object (self: 'self)
        inherit M_visit.map as super

        method definition cx df wd visibility e =
            let df = lambdify_definition cx df in
            super#definition cx df wd visibility e

        method theorem cx name sq naxs prf prf_orig summ =
            (* Lambdify `ENABLED` and `\cdot` to ensure
            soundness of instantiation, and of wrapping within
            defined operators.
            *)
            let sq = begin
                try
                    lambdify_sequent cx sq
                with Failure msg ->
                    let msg = (msg ^
                        "\nCould not instantiate the theorem " ^ (
                        match name with
                        | Some s ->
                            "named: " ^ s.core ^ ", "
                        | None -> ""
                        ) ^ "at: " ^ (Expr.T.format_locus sq.active)) in
                    Util.printf ~at:sq.active ~prefix:"[ERROR]" "%s" msg;
                    Backend.Toolbox.print_message msg;
                    {context=Deque.empty; active=(Internal TRUE) @@ sq.active}
                end in
            (* Proofs are not instantiated, so mappings relevant to
            `ENABLED` and `\cdot` are not applied within proofs.
            *)
            super#theorem cx name sq naxs prf prf_orig summ
    end
    in
    let (cx, mus) = visitor#module_units cx mus in
    mus


(* Deep equality of two values, for the validation modes below: same
   structure down to the leaves, with closures and abstract values
   compared physically, and physically equal subvalues not walked. *)
let deep_equal (a : 'a) (b : 'a) =
  let rec eq (x : Obj.t) (y : Obj.t) =
    x == y ||
    (Obj.is_block x && Obj.is_block y && begin
      let tx = Obj.tag x and ty = Obj.tag y in
      tx = ty && Obj.size x = Obj.size y &&
      (if tx = Obj.string_tag || tx = Obj.double_tag
          || tx = Obj.double_array_tag || tx = Obj.custom_tag then
         compare x y = 0
       else if tx >= Obj.no_scan_tag || tx = Obj.closure_tag
               || tx = Obj.infix_tag || tx = Obj.lazy_tag
               || tx = Obj.object_tag || tx = Obj.forward_tag then
         false
       else begin
         let n = Obj.size x in
         let rec fields i =
           i >= n || (eq (Obj.field x i) (Obj.field y i) && fields (i + 1)) in
         fields 0
       end)
    end)
  in
  eq (Obj.repr a) (Obj.repr b)

let check_msubst =
  match Sys.getenv_opt "TLAPM_CHECK_MSUBST" with
  | Some ("" | "0") | None -> false
  | Some _ -> true

(* The substitution of an instance, applied unit by unit (the original
   form): each parameter's substitution is applied to all the units that
   follow it, so the units are rewritten once per parameter. *)
let rec apply_subst_seq body body_len subst = function
    (* Perform the substitution. *)
    | [] -> List.rev body
    | mu :: mus -> begin match mu.core with
        | Constants [nm, _]
        | Variables [nm] ->
            let e = HintMap.find nm subst in
            let e = app_expr (shift body_len) e in
            let (_, mus) = M_subst.app_modunits (scons e (shift 0)) mus in
            apply_subst_seq body body_len subst mus
        | Constants (c :: cs) ->
            apply_subst_seq body body_len subst (
                (Constants [c] @@ mu)
                    :: (Constants cs @@ mu)
                    :: mus)
        | Variables (v :: vs) ->
            apply_subst_seq body body_len subst (
                (Variables [v] @@ mu)
                    :: (Variables vs @@ mu)
                    :: mus)
        | _ ->
            apply_subst_seq (mu :: body) (body_len + hyp_size mu) subst mus
        end


(* The same substitution, with the substitutions of the parameters seen
   so far composed into [pend] and applied to each later unit once, as
   [M_subst.app_modunits] applies one substitution ([None]: no parameter
   seen yet, the units are unchanged). *)
let rec apply_subst_comp body body_len subst pend = function
    | [] -> List.rev body
    | mu :: mus -> begin match mu.core with
        | Constants [nm, _]
        | Variables [nm] ->
            let e = HintMap.find nm subst in
            let e = app_expr (shift body_len) e in
            let s = scons e (shift 0) in
            (* the units that follow had [bump pend] pending *)
            let pend = match pend with
              | None -> s
              | Some p -> compose s (bump p) in
            apply_subst_comp body body_len subst (Some pend) mus
        | Constants (c :: cs) ->
            apply_subst_comp body body_len subst pend (
                (Constants [c] @@ mu)
                    :: (Constants cs @@ mu)
                    :: mus)
        | Variables (v :: vs) ->
            apply_subst_comp body body_len subst pend (
                (Variables [v] @@ mu)
                    :: (Variables vs @@ mu)
                    :: mus)
        | _ ->
            let (pend, mu) = match pend with
              | None -> (None, mu)
              | Some p ->
                  let (p, mu) = M_subst.app_modunit p mu in
                  (Some p, mu) in
            apply_subst_comp (mu :: body) (body_len + hyp_size mu) subst pend mus
        end

let apply_subst body body_len subst mus =
  let r = apply_subst_comp body body_len subst None mus in
  if check_msubst
     && not (deep_equal r (apply_subst_seq body body_len subst mus)) then
    failwith "Module.Elab.apply_subst: composed substitution differs" ;
  r


let tweak iname nm =
    (* Name tweaking. *)
    match iname.core with
    | "" -> nm
    | _ -> (iname.core ^ "!" ^ nm.core) @@ nm


let resub_for n niargs iargs inst =
    (* Tweaking substitution. *)
    (* This function is inefficient because it builds intermediate lists
     * and then iterates over them. It has a conceptual simplicity,
     * but if/when performance becomes an issue, this should be revisited.
     * Performance will degrade linearly with the product of the number
     * of INSTANCEs and the (maximum) size of the instancees
     *
     * This function builds a substitution to be applied to the nth unit
     * occurring in the body of the instancee.
     *
     * Step 1. all non-params (indexes outside 1 .. n + niargs) are unchanged
     *)
    let sub = shift (n + niargs) in
    (* Step 2. instance parameters, which were bound before in cx, are changed
     *         to be bound locally in the defn. Thus, the tail of the subst
     *         (indexes in range n + 1 .. n + niargs) are moved to 1 .. niargs.
     *)
    let sub =
        List.fold_right
            scons
            (List.init niargs (fun k -> Ix (k + 1) @@ inst))
            sub
        in
    (* Step 3. original parameters are now shifted up by niargs to account
     *         for the now localized instance parameters.
     *)
    let sub =
        let l =
            let init k =
                let op = Ix (k + niargs + 1) @@ inst in
                (if (List.length iargs) >= 1 then begin
                    assert ((List.length iargs) >= 1);
                    Apply (op, iargs) @@ inst end
                else begin
                    assert ((List.length iargs) = 0);
                    op end)
                in
            List.init n init
        in
        List.fold_right scons l sub
    in
    sub


let lambdify e inst niargs =
    (* Add additional lambdas if needed. *)
    Expr.Levels.rm_level begin match e.core with
    | Lambda (vs, le) ->
        let ivs = List.map
                    (fun v -> (v, Shape_expr))
                    inst.core.inst_args in
        Lambda (ivs @ vs, le) @@ e
    | _ ->
        if niargs = 0 then
            e
        else begin
            let ivs = List.map
                        (fun v -> (v, Shape_expr))
                        inst.core.inst_args in
            Lambda (ivs, e) @@ e
        end
    end


let rec localize body body_len iname niargs iargs not_complained inst local =
    function
    (* For each definition and fact, resub and lambdify. *)
  | [] -> List.rev body
  | mu :: mus ->
      begin match mu.core with
      | Definition ({core = Operator (nm, e)} as df, wd, vis, ex) ->
          let nm = if ex = Local then salt nm else nm in
          let nm = tweak iname nm in
          let e = app_expr (resub_for body_len niargs iargs inst) e in
          let e = lambdify e inst niargs in
          let wd = if ex = Local then Builtin else wd in
          let ex = if ex = Local then Local else local in
          let mu = Definition (Operator (nm, e) @@ df, wd, vis, ex) @@ mu in
          localize (mu :: body) (body_len + 1) iname niargs iargs
            not_complained inst local mus
      | Definition ({core = Bpragma (nm, e, meth)} as df, wd, vis, ex) ->
          (* This case is almost excaclty a duplicate of the previous one *)
          let nm = if ex = Local then salt nm else nm in
          let nm = tweak iname nm in
          let e = app_expr (resub_for body_len niargs iargs inst) e in
          let e = lambdify e inst niargs in
          let wd = if ex = Local then Builtin else wd in
          let ex = if ex = Local then Local else local in
          let mu =
            Definition (Bpragma (nm, e, meth) @@ df, wd, vis, ex) @@ mu
          in
          localize (mu :: body) (body_len + 1) iname niargs iargs
            not_complained inst local mus
      | Axiom (nm, e) ->
          let nm = Option.map (tweak iname) nm in
          let e = app_expr (resub_for body_len niargs iargs inst) e in
          if niargs > 0 && !not_complained then begin
            Errors.warn ~at:inst
              "%s\n%s@\n(%s)"
              "Instancing produces parametric axioms."
              "Such axioms will be forcibly hidden and cannot be cited."
              "This warning appears at-most once per INSTANCE declaration.";
            not_complained := false;
          end;
          let e = lambdify e inst niargs in
          let mu = Axiom (nm, e) @@ mu in
          localize (mu :: body) (body_len + hyp_size mu) iname niargs iargs
            not_complained inst local mus
      | Theorem (nm, sq, naxs, prf, prf_orig, summ) ->
          let nm = Option.map (tweak iname) nm in
          let e = exprify_sequent sq @@ mu in
          let e = app_expr (resub_for body_len niargs iargs inst) e in
          if niargs > 0 && !not_complained then begin
            Util.eprintf ~at:inst ~prefix:"Warning: "
              "%s@\n%s@\n(%s)"
              "Instancing produces parametric theorems."
              "Such theorems will be forcibly hidden and cannot be cited."
              "This warning appears at-most once per INSTANCE declaration.";
            not_complained := false;
          end;
          let e = lambdify e inst niargs in
          let sq =
            match e.core with
            | Sequent sq -> sq
            | _ -> {context = Deque.empty ; active = e}
          in
          let prf = Omitted (Elsewhere (Util.get_locus mu)) @@ mu in
          let mu = Theorem (nm, sq, naxs, prf, prf_orig, summ) @@ mu in
          localize (mu :: body) (body_len + 1) iname niargs iargs
            not_complained inst local mus
      | Mutate (`Hide, _) ->
          localize body body_len iname niargs iargs not_complained inst local
            mus
      | Mutate (`Use _, us) ->
          let (_, mus) =
            M_subst.app_modunits (shift (- (List.length us.Proof.T.facts))) mus
          in
          localize body body_len iname niargs iargs not_complained inst local
            mus
      | Submod _ ->
          localize body body_len iname niargs iargs not_complained inst local
            mus
      | Constants _
      | Recursives _
      | Variables _
      | Definition _
      | Anoninst _ ->
          (* the instancee has been normalized before, so there
           * should not be any parameters or (unnamed) instances. *)
          Errors.bug ~at:inst "Module.Elab.localize"
    end


(* The following function appears complex, but is actually pretty
 * straightforward. Do not be awed by its length, but instead try to
 * understand it piece by piece. *)

(* Instantiation does not distribute over `-+->`. See Specifying Systems:
Section 10.7 (page 156) introduces the operator, Section 16.2.4 (page 314)
defines it, and Section 17.8 (pages 334--337) gives formula (17.8). Rule 1
on page 337 replaces each `F -+-> G` by (17.8) before the instance
substitution, as for `ENABLED` and `\cdot`. That rewrite is not
implemented. Reject the operator here, once instantiation is about to
substitute without it, rather than while parsing. A `-+->` that is never
instantiated is left unchanged. Proofs have already been erased and are
not substituted. *)
let instantiated_actplus cx body =
    (* The first `-+->` in the body, or nothing if there is none. *)
    let found = ref None in
    let base = Deque.size cx in
    (* Positions, from the start of the context, of the definitions
    already entered through an `Ix`, so a recursive operator is not
    expanded again.  A position names one definition even when the same
    node occurs at two positions, which more sharing of unchanged nodes
    by `Expr.Visit.map` makes possible. *)
    let entered = ref [] in
    (* Follow an `Ix` into the operator it names, including one defined
    in an enclosing module. *)
    let visitor = object (self)
        inherit [unit] Expr.Visit.iter as super
        method expr scx e =
            match !found with
            | Some _ -> ()
            | None -> begin match e.core with
                | Internal Builtin.Actplus
                | Apply ({core = Internal Builtin.Actplus}, _) ->
                    found := Some e
                | Ix n -> begin
                    let cx = snd scx in
                    (* Already visited as a unit of this module. *)
                    if n <= Deque.size cx - base then () else
                    match Deque.nth ~backwards:true cx (n - 1) with
                    | Some {core = Defn ({core =
                            Operator (_, body) | Bpragma (_, body, _)},
                            _, _, _)}
                      when not (List.mem (Deque.size cx - n) !entered) ->
                        entered := (Deque.size cx - n) :: !entered ;
                        self#expr ((), Expr.T.cx_front cx n) body
                    | _ -> ()
                    end
                | _ -> super#expr scx e
                end
    end in
    (* Visit definitions, axioms, theorems, and anonymous instances.
    Skip declarations, submodules, and `USE`/`HIDE`. *)
    let rec units cx mus =
        if !found <> None then ()
        else match mus with
        | [] -> ()
        | mu :: mus ->
            begin match mu.core with
            | Definition (df, _, _, _) ->
                ignore (visitor#defn ((), cx) df)
            | Axiom (_, e) ->
                visitor#expr ((), cx) e
            | Theorem (_, sq, _, _, _, _) ->
                ignore (visitor#sequent ((), cx) sq)
            | Anoninst (inst, _) ->
                visitor#instance ((), cx) inst
            | Constants _ | Recursives _ | Variables _ | Mutate _ | Submod _ ->
                ()
            end ;
            let cx = Deque.append_list cx (M_t.hyps_of_modunit mu) in
            units cx mus
    in
    units cx body ;
    !found


let instantiate
        anon
        (mcx: M_t.modctx)
        cx
        (instance: Expr.T.instance wrapped)
        ~local
        ~iname =
    let tla_module = find_instantiated_module instance mcx in
        let module_name = instance.core.inst_mod in
        (* let mule = tla_module in *)
        let inst = instance in
    (* compute the substitution *)
    let module_parameters = module_parameters tla_module in
        (* let mule_params = module_parameters in *)
    let substitution_map = instance_substitution_to_map instance in
        (* let subst = substitution_map in *)
    assert_instance_substitutes_declared_identifiers
        substitution_map
        module_parameters
        module_name;
    let cx = extend_context cx inst.core.inst_args in
    let subst = complete_with_statement_params
                    instance substitution_map
                    module_parameters cx in
    let subst = anonymize_substitution anon cx subst in
    (* bring mule body to here *)
    let cx_shift = Deque.size cx - tla_module.core.defdepth in
    assert (cx_shift >= 0);
    let body = tla_module.core.body in


    let body = List.map remove_pf body in
    let (_, body) = M_subst.app_modunits (shift cx_shift) body in
    (* lambdify `ENABLED` and `\cdot` *)
    let body = lambdify_enabled_cdot cx body in
    begin match instantiated_actplus cx body with
    | None -> ()
    | Some e ->
        Errors.fatal ~at:e
            "Cannot instantiate module %s because it uses -+-> here. \
             Substituting into -+-> does not preserve its meaning. \
             Specifying Systems, Section 17.8, requires replacing it by \
             formula (17.8) before substitution, and TLAPM does not \
             implement that rewrite. Replace this -+-> by formula (17.8) \
             in the instantiated module, or avoid instantiating a module \
             that uses -+->."
            instance.core.inst_mod
    end ;
    (* apply the substitution *)
    let body = apply_subst [] 0 subst body in
    let niargs = List.length inst.core.inst_args in
    let iargs = List.init niargs (fun k -> Ix (niargs - k) @@ inst) in
    let not_complained = ref true in
    let body = localize [] 0 iname niargs iargs not_complained inst local body
    in
    localize_axioms body


(******************************************************************************)
(* Anonymization (replacement of named variables and constants by
de Bruijn indices).
*)

let anon = object (self : 'self)
  inherit Proof.Anon.anon as super

  val mutable __mcx : modctx = StringMap.empty

  method mexpr mcx scx e =
    __mcx <- mcx ;
    self#expr scx e

  method mproof mcx scx prf =
    __mcx <- mcx ;
    self#proof scx prf

  method musable mcx scx us =
    __mcx <- mcx ;
    self#usable scx us

  method mhyp mcx scx hyp =
    __mcx <- mcx ;
    self#hyp scx hyp

  method msequent mcx scx sq =
    __mcx <- mcx ;
    self#sequent scx sq

  method defns scx dfs =
    match dfs with
    | {core = Instance (nm, inst)} as df :: dfs ->
        if not (StringMap.mem inst.inst_mod __mcx) then begin
          Errors.err ~at:df "Module %S unknown\n%!" inst.inst_mod;
          failwith "Module.Elab.anon#defns"
        end;
        let submus =
          instantiate self __mcx (snd scx) (inst @@ df) ~local:Local ~iname:nm
        in
        let rec make_defs sofar = function
          | [] -> List.rev sofar
          | mu :: mus ->
              begin match mu.core with
              | Definition (df, _, _, _) -> make_defs (df :: sofar) mus
              | Constants _
              | Recursives _
              | Variables _
              | Axiom _
              | Theorem _
              | Submod _
              | Mutate _
              | Anoninst _ ->
                let mu_hyps = M_t.hyps_of_modunit mu in
                let n_hyps = List.length mu_hyps in
                let (_, mus) = M_subst.app_modunits (shift (-n_hyps)) mus in
                make_defs sofar mus
              end
        in
        self#defns scx (make_defs [] submus @ dfs)
    | _ ->
        super#defns scx dfs
end

(******************************************************************************)

(* from `Proof.Gen` *)
let set_defn vis l df =
  let rec doit n l = match n with
    | 0 -> begin
        match Deque.front l with
          | Some ({core = Defn (d, wd, _, ex)} as h, l) -> Deque.cons (Defn (d, wd, vis, ex) @@ h) l
          | Some (e, _) ->
              if !Params.verbose then
                Util.eprintf ~at:df "Indicated point is not a definition, but %t!\n%!"
                  (fun ff -> ignore (Expr.Fmt.pp_print_hyp (l, Ctx.dot) ff e)) ;
              failwith "Proof.Gen.set_defn/doit" ;
          | None -> l
      end
    | n -> begin match Deque.front l with
        | Some (h, l) -> Deque.cons h (doit (n - 1) l)
        | _ -> Errors.bug ~at:df "set_defn for empty context"
      end
  in
    doit
      (match df.core with
            | Dx n -> Deque.size l - n
            | Dvar v ->
                if !Params.verbose then
                  Util.eprintf ~at:df "Unknown definition %S\n" v ;
                failwith "Proof.Gen.set_defn")
      l

(* from `Proof.Gen` *)
let domain_match f hran = match f.core with
  | Apply ({core = Internal Builtin.Mem}, [{core = Ix 0} ; ran])
      when Expr.Eq.expr hran ran ->
      true
  | _ -> false

(* from `Proof.Gen` *)
let set_expr vis f cx =
  let succ = ref false in
  let rec doit f hs = match Deque.front hs with
    | None -> Deque.empty
    | Some (h, hs) ->
        let f = app_expr (shift (-1)) f in
        let h = begin match h.core with
          | Fact (hf, hv, tm) when Expr.Eq.expr hf f ->
              succ := true ;
              Fact (hf, vis, tm)
          | Fresh (hx, shp, hk, Bounded (hran, hv)) when domain_match f hran ->
              succ := true ;
              Fresh (hx, shp, hk, Bounded (hran, vis))
          | h -> h
        end @@ h
        in Deque.cons h (doit f hs)
  in
  let cx = Deque.rev (doit f (Deque.rev cx)) in
    if !succ then cx else begin
      Util.eprintf ~at:f "This expression does not appear in the context and cannot be hidden.\n" ;
      failwith "proof.Gen.set_expr"
    end


(* sequent's context level *)
let rec hyps_level hs =
    match Deque.front hs with
    | None -> 0
    | Some (h, hs) ->
        let h_level = Expr.Levels.get_level h in
        let hs_level = hyps_level hs in
        max h_level hs_level


(*
The entry point below is a call `map_proof(proof, mapping, cx)` with `proof`
the proof of a theorem, `mapping = [x \in {} |-> x]` and `cx` the theorem's
context augmented with the hypotheses from the theorem's sequent.


HypsLevel(sequent) ==
    LET S == {LevelOf(hyp):  hyp \in sequent.hypotheses}
    IN Maximum(S)


procedure map_step(step, mapping, cx) {
    (* Transform a step. *)
    if IsAssertion(step) {
        step, level, mapping, cx := map_assertion(step, mapping, cx)
    } elif IsSUFFICES(step) {
        step, level, mapping, cx := map_suffices(step, mapping, cx)
    } elif ... ;
        (* The other cases are mainly Use, Hide,
        because the tlapm function `Proof.Simplify.simplify`
        has transformed the proof steps. *)
    return <<step, level, mapping, cx>>
}


procedure map_assertion(step, mapping, cx) {
    (* Transform step that is an assertion. *)
    sequent := step.sequent ;  (* get step's sequent *)
    proof := step.proof ;  (* get step's proof *)
    (* compute the level of the sequent,
    where a sequent has expression level equal to the maximum
    expression level over hypotheses and consequent *)
    sequent_level := LevelOf(sequent) ;
    (* compute the maximum level over hypotheses *)
    hyps_level := HypsLevel(sequent) ;
    (* assign to the step the level of its hypotheses
    when computing the step's proof level *)
    mapping := [mapping EXCEPT ![step.name] = hyps_level] ;
    (* compute the level of the step's proof *)
    pf_cx := ... ;  (* update the context *)
    proof, proof_level := map_proof(proof, mapping, pf_cx) ;
    (* assign to the step a level for use outside the step's proof *)
    level := IF proof_level < 2
                THEN proof_level  (* actions can be proved
                    from state-level or constant-level facts *)
                ELSE LET S == {sequent_level, proof_level}
                     IN Minimum(S);
                    (* constants or state predicates can be proved
                    from action-level or temporal-level facts *)
    mapping := [mapping EXCEPT ![step.name] = level] ;
    step := [
        name |-> step.name,
        sequent |-> sequent,
        proof |-> proof] ;
    cx := ... ;  (* update the context *)
    return <<step, level, mapping, cx>>
}


procedure map_suffices(step, mapping, cx) {
    (* Transform steps that are SUFFICES. *)
    sequent = step.sequent ;  (* get step's sequent *)
    proof = step.proof ;  (* get step's proof *)
    (* compute the level of the sequent and of its hypotheses *)
    sequent_level := LevelOf(sequent) ;
    hyps_level := HypsLevel(sequent) ;
    (* assign to the step its level
    when computing the step's proof level *)
    mapping := [mapping EXCEPT ![step.name] = sequent_level] ;
    pf_cx := ... ;  (* update the context *)
    proof, proof_level := map_proof(proof, mapping, pf_cx) ;
    (* assign to the step the level of its hypotheses
    for use outside the step's proof *)
    mapping := [mapping EXCEPT ![step.name] = hyps_level] ;
    step := [
        name |-> step.name,
        sequent |-> sequent,
        proof |-> proof] ;
    cx := ... ;  (* update the context *)
    (* return the SUFFICES proof's level as level for
    the QED of the old goal (enclosing PROOF) *)
    return <<step, proof_level, mapping, cx>>
}


procedure map_proof(proof, mapping, cx) {
    (* at the stage in tlapm where this soundness check is run,
    the proof has been transformed so that all leaf proofs are
    OBVIOUS, i.e., all BY proofs have been converted to
    USE, HIDE, and OBVIOUS *)
    if IsObvious(proof) {
        proof, proof_level := map_obvious_proof(proof, mapping, cx)
    } else {
        proof, proof_level := map_steps_proof(proof, mapping, cx)
    } ;
    return <<proof, proof_level>>
}


procedure map_obvious_proof(proof, mapping, cx) {
    max_level := 0 ;
    ctx := cx ;
    while (Len(ctx) > 0) {
        hyp := Head(ctx) ;
        ctx := Tail(ctx) ;
        if IsVisibleFact(hyp) {
            expr := GetExprOfFact(hyp) ;
            (* This area is more complex in OCaml,
            and is implemented using pattern matching.
            This area contained bugs that have been
            now corrected (I think). *)
            expr_level := LevelOf(expr) ;
            max_level := LET S == {expr_level, max_level}
                         IN Maximum(S)
        }
    } ;
    (* This annotation is used later, when processing each
    proof obligation, to decide whether a step that uses
    `ENABLEDrules` depends on a fact of too high level,
    and fail with a suitable message.
    *)
    if (HasENABLEDrules(cx) /\ (max_level > 1)) {
        proof := Annotate(proof, enabledaxioms_property, FALSE)
    } else {
        proof := Annotate(proof, enabledaxioms_property, TRUE)
    } ;
    return <<proof, max_level>>
}


procedure map_steps_proof(proof, mapping, cx) {
    remaining_steps := proof ;  (* a tuple of steps *)
    steps := << >> ;
    proof_level := None ;
    while (Len(remaining_steps) > 0) {
        step := Head(remaining_steps) ;
        remaining_steps := Tail(remaining_steps) ;
        step, level, mapping, cx := map_step(step, mapping, cx) ;
        steps := Append(steps, step) ;
        (* The level of the entire proof is equal to
        the level of the proof of the first SUFFICES step or to
        the level of the QED step *)
        if  ( (proof_level = None) /\ \/ IsSUFFICES(step)
                                      \/ IsQED(step) ) {
            proof_step := level
        }
    } ;
    return <<steps, proof_level>>
}
*)


let check_enabled_axioms_map = object (self: 'self)
    inherit [int ref * (Proof.T.step * hyp Deque.dq * int) StringMap.t]
        Proof.Visit.map as super

    method proof scx pf = let pf = match pf.core with
      | Omitted _ | Error _ -> pf
      | Obvious ->
          self#check_usable pf scx {facts=[]; defs=[]} false
      | By (usable, onl) ->
          assert false  (* after Proof.Simplify.simplify *)
          (*
          let pf = By (self#usable scx usable, onl) @@ pf in
          self#check_usable pf scx usable onl
          *)
      | Steps (inits, qed) ->
          let (scx, inits) = self#steps scx inits in
          let qed_prf = self#proof scx (get_qed_proof qed) in
          Steps (inits, {qed with core = Qed qed_prf}) @@ pf
      in
      pf

    method step (((level, sm), cx) as scx) st =
        (*
        let step_str = Proof.Fmt.string_of_step cx st in
        print_string step_str;
        print_string "\n";
        *)
        let stepnm = string_of_stepno (Property.get st Props.step) in
        (* print_string stepnm; *)
        assert ((not (StringMap.mem stepnm sm)) ||
            (* unlabeled step *)
            ((String.get stepnm ((String.length stepnm) - 1)) = '>'));
        let sm = if (StringMap.mem stepnm sm) then
            StringMap.remove stepnm sm else sm in
        let adj_step scx =
          Expr.Visit.adj scx (Defn (Operator (
                stepnm @@ st,
                At false @@ nowhere) @@ st, Proof
          Always, Visible, Local) @@ st) in
        match st.core with
        | Forget m ->
            let nfacts = Deque.size cx in
            let cx = Deque.map begin
                         fun n h -> match h.core with
                           | Fact (e, Visible, tm) when m + n < nfacts ->
                               Fact (e, Hidden, tm) @@ h
                           | _ -> h
                       end cx in
            (((level, sm), cx),
                Forget m @@ st)
        | Hide usables ->
            let cx = List.fold_left (set_defn Hidden) cx usables.defs in
            let cx = List.fold_right (set_expr Hidden) usables.facts cx in
            (((level, sm), cx),
                Hide usables @@ st)
        | Use ({defs = []; facts = [f]}, only) ->
            let tm = Always in
            let cx = Deque.snoc cx (Fact (f, Visible, tm) @@ f) in
            let scx = ((level, sm), cx) in
            let use = Use ({defs = []; facts = [f]}, only) @@ st in
            (scx, use)
        | Use ({facts = []} as usables, only) ->
            let usables_ = self#usable scx usables in
            let cx = List.fold_left (set_defn Visible) cx usables.defs in
            let scx = ((level, sm), cx) in
            let use = Use (usables_, only) @@ st in
            (scx, use)
        | Use (usables, only) ->
            Util.eprintf ~at:st "%s"
                ("USE usables with number of facts: " ^
                (string_of_int (List.length usables.facts)) ^
                ", and number of DEFS: " ^
                (string_of_int (List.length usables.defs)));
            assert false  (* after `Proof.Simplify.simplify` *)
        | Assert (sq, prf) ->
            (* ignore (self#sequent scx sq) ; *)
            let sq_expr = Expr.Levels.compute_level cx (noprops (Sequent sq)) in
            let sq = match sq_expr.core with
                | Sequent sq -> sq
                | _ -> assert false
                in
            let proof_level = ref 0 in
            let prf =
                let level_hyps = hyps_level sq.context in
                (* store (assumption) level of sequent context *)
                let sm = StringMap.add stepnm (st, cx, level_hyps) sm in
                let scx = ((proof_level, sm), cx) in
                (* context changes *)
                let scx = Expr.Visit.adjs scx (Deque.to_list sq.context) in
                let scx = Proof.Visit.bump scx 1 in
                let scx = adj_step scx in
                let scx = Proof.Visit.bump scx 1 in
                (* visit proof of assertion *)
                self#proof scx prf in
            (* context changes *)
            let scx = adj_step scx in
            let scx = Proof.Visit.bump scx 1 in
            (* retrieve context *)
            let ((_, sm), cx) = scx in
            (* level computation *)
            let sq_level = Expr.Levels.get_level sq_expr in
            (*
            print_int sq_level;
            print_string "\n";
            print_int !proof_level;
            print_string "\n";
            *)
            level := if !proof_level < 2 then
                !proof_level
            else
                min sq_level !proof_level;
            (*
            print_int !level;
            print_string "\n";
            *)
            (* store (assumption) level of sequent and its proof *)
            let sm = StringMap.add stepnm (st, cx, !level) sm in
            let scx = ((level, sm), cx) in
            let assertion = Assert (sq, prf) @@ st in
            (scx, assertion)
        | Suffices (sq, prf) ->
            (* ignore (self#sequent scx sq) ; *)
            let sq_expr = Expr.Levels.compute_level cx (noprops (Sequent sq)) in
            let sq = match sq_expr.core with
                | Sequent sq -> sq
                | _ -> assert false
                in
            let proof_level = ref 0 in
            let prf =
              let scx = adj_step scx in
              let scx = Proof.Visit.bump scx 1 in
              let ((_, sm), cx) = scx in
              let sq_level = Expr.Levels.get_level sq_expr in
              let sm = StringMap.add stepnm (st, cx, sq_level) sm in
              let scx = ((proof_level, sm), cx) in
              self#proof scx prf
            in
            (* assign to the proof that contains this SUFFICES step
            (`level := `) the level of the proof of the SUFFICES step,
            which is equal to `proof_level` *)
            level := !proof_level;
            let level_hyps = hyps_level sq.context in
            (* store (assumption) level of sequent context *)
            let sm = StringMap.add stepnm (st, cx, level_hyps) sm in
            (* Provide fresh `remaining_steps_level` as `ref` to
            the following steps, because the level of the proof that
            contains this SUFFICES step is equal to the value
            above of `proof_level`.
            *)
            let remaining_steps_level = ref 0 in
            let scx = ((remaining_steps_level, sm), cx) in
            (* context changes *)
            let scx = Expr.Visit.adjs scx (Deque.to_list sq.context) in
            let scx = Proof.Visit.bump scx 1 in
            let scx = adj_step scx in
            let scx = Proof.Visit.bump scx 1 in
            let suffices = Suffices (sq, prf) @@ st in
            (scx, suffices)
        | Pcase _
        | Have _
        | Take _
        | TakeTuply _
        | Witness _
        | Pick _
        | PickTuply _ ->
            assert false  (* after `Proof.Simplify.simplify` *)
        | Define dfs ->
            let (scx, dfs) = self#defns scx dfs in
            (scx, Define dfs @@ st)

    method check_usable pf ((level, sm), cx) usables only =
        (* The context `cx` contains all usable facts,
        because `Proof.Simplify.simplify` has been called.
        *)
        assert (usables.facts = []);
        assert (usables.defs = []);
        (* Also, `usables` is empty, because `Proof.Simplif.simplify`
        has been called.
        *)
        assert (not only);  (* because this is an `Obvious` proof *)
        (* computation of proof's assumption expression level *)
        let max_level = ref 0 in
        let check_fact cx fact =
            begin match fact.core with
            | Ix n -> begin
                let hyp = E_t.get_val_from_id cx n in
                let cx_ = Expr.T.cx_front cx n in
                match hyp.core with
                (* TODO: what form do references to the theorem's own
                assumptions have at this point in proof processing ?
                *)
                | Fact (expr, Visible, _) ->
                    print_string (Expr.Fmt.string_of_expr cx_ expr);
                    assert false
                (* checking referenced steps and visible defined operators *)
                | Defn ({core=Operator (name, e)}, _, Visible, _) ->
                    (*
                    print_string "Step number:\n";
                    print_string name.core;
                    *)
                    let nm = name.core in
                    (* is this a step number ? *)
                    if (String.contains_from nm 0 '<') then begin
                        if (StringMap.mem nm sm) then begin
                            let (step, cx, step_level) =
                                    StringMap.find nm sm in
                            max_level := max step_level !max_level
                        end end
                    else begin
                        let e = Expr.Levels.compute_level cx_ e in
                        let expr_level = Expr.Levels.get_level e in
                        max_level := max expr_level !max_level
                    end
                (* hidden defined operators, which may be used as symbols
                in assumptions *)
                | Defn ({core=Operator (name, e)}, _, Hidden, _) ->
                    let e = Expr.Levels.compute_level cx_ e in
                    let expr_level = Expr.Levels.get_level e in
                    max_level := max expr_level !max_level
                | Defn ({core=Recursive _}, _, _, _) ->
                    assert false  (* not implemented *)
                | Defn ({core=Instance _}, _, _, _) ->
                    assert false  (* INSTANCE expanded
                        at this point. *)
                | Defn ({core=Bpragma _}, _, _, _) ->
                    ()  (* Backend pragmas do not contribute
                        to the proof level, because they are
                        defined as `TRUE`. *)
                | Fact (_, Hidden, _) ->
                    ()  (* Hidden facts are not usable in
                        the proof, so they do not contribute to
                        the proof level. *)
                | Fresh _ | FreshTuply _ | Flex _ ->
                    ()  (* Declarations of operators do not have
                        a notion of being usable in the proof,
                        so they do not contribute to the
                        proof level. *)
                end
            (* checking of expressions in the BY statement *)
            | _ ->
                let fact = Expr.Levels.compute_level cx fact in
                let expr_level = Expr.Levels.get_level fact in
                max_level := max expr_level !max_level
            end
            in
        (* checking assumptions in the step's context *)
        let check_assumptions n hyp =
            match hyp.core with
            | Fact ({core=At _}, _, _) -> ()  (* dummy steps *)
            (* theorems, expressions from assumptions *)
            | Fact (expr, Visible, _) ->
                let cx_ = Expr.T.cx_front cx ((Deque.size cx) - n) in
                (*
                print_string "Fact:\n";
                print_string (Expr.Fmt.string_of_expr cx_ expr);
                print_string "\n";
                *)
                check_fact cx_ expr
            | _ -> ()
            in
        Deque.iter check_assumptions cx;
        level := !max_level;

        (* search for proof directive `ENABLEDrules` in the context *)
        let found = ref false in
        let find_proof_directive n hyp =
            match hyp.core with
            | Fact (expr, Visible, _) ->
                let cx_ = Expr.T.cx_front cx ((Deque.size cx) - n) in
                begin match expr.core with
                | Ix n -> begin
                    let hyp = E_t.get_val_from_id cx_ n in
                    match hyp.core with
                    | Defn ({core=Bpragma (name, _, _)}, _, _, _) ->
                        if (name.core = "ENABLEDrules") then
                            found := true
                    | _ -> ()
                    end
                | _ -> ()
                end
            | _ -> ()
            in
        Deque.iter find_proof_directive cx;
        (*
        if !found then
            print_string "Found ENABLEDrules\n";
        *)
        if (!found && (!max_level > 1)) then
            begin
            Util.eprintf ~at:pf "%s"
                ("ENABLEDrules depends on assumption of expression " ^
                "level > 1");
            (*
            Util.eprintf "%a@" (Proof.Fmt.pp_print_proof (cx, Ctx.dot)) pf
            *)
            assign pf enabledaxioms false
            end
        else
            assign pf enabledaxioms true
end


let check_enabled_axioms_usage = object (self: 'self)
    inherit [unit]
        Proof.Visit.iter as super

    val mutable found_enabled_axioms: bool = false

    method find_enabled_axioms cx pf =
        found_enabled_axioms <- false;
        let scx = ((), cx) in
        self#proof scx pf;
        found_enabled_axioms

    method proof ((_, cx) as scx) pf = match pf.core with
        | Omitted _ | Error _ -> ()
        | Obvious ->
            self#check_usable pf scx {facts=[]; defs=[]} false
        | By (usable, onl) ->
            self#check_usable pf scx usable onl
        | Steps (inits, qed) ->
            let scx = self#steps scx inits in
            self#proof scx (get_qed_proof qed);

    method step ((_, cx) as scx) st =
        let stepnm = string_of_stepno (Property.get st Props.step) in
        let adj_step scx =
          Expr.Visit.adj scx (Defn (Operator (
                stepnm @@ st,
                At false @@ nowhere) @@ st, Proof
          Always, Visible, Local) @@ st) in
        match st.core with
        | Forget m ->
            let nfacts = Deque.size cx in
            let cx = Deque.map begin
                         fun n h -> match h.core with
                           | Fact (e, Visible, tm) when m + n < nfacts ->
                               Fact (e, Hidden, tm) @@ h
                           | _ -> h
                       end cx in
            ((), cx)
        | Hide usables ->
            let cx = List.fold_left (set_defn Hidden) cx usables.defs in
            let cx = List.fold_right (set_expr Hidden) usables.facts cx in
            ((), cx)
        | Use ({defs = []; facts = [f]}, only) ->
            let tm = Always in
            let cx = Deque.snoc cx (Fact (f, Visible, tm) @@ f) in
            ((), cx)
        | Assert (sq, prf) ->
            let () =
                (* context changes *)
                let scx = Expr.Visit.adjs ((), cx) (Deque.to_list sq.context) in
                let scx = Proof.Visit.bump scx 1 in
                let scx = adj_step scx in
                let scx = Proof.Visit.bump scx 1 in
                self#proof scx prf in
            let scx = adj_step scx in
            let scx = Proof.Visit.bump scx 1 in
            let (_, cx) = scx in
            ((), cx)
        | Suffices (sq, prf) ->
            let () =
              let scx = adj_step scx in
              let scx = Proof.Visit.bump scx 1 in
              let (_, cx) = scx in
              self#proof ((), cx) prf
            in
            let scx = ((), cx) in
            let scx = Expr.Visit.adjs scx (Deque.to_list sq.context) in
            let scx = Proof.Visit.bump scx 1 in
            let scx = adj_step scx in
            let scx = Proof.Visit.bump scx 1 in
            scx
        | Pcase _
        | Have _
        | Take _
        | Witness _
        | Pick _ ->
            assert false  (* after `Proof.Simplify.simplify` *)
        | _ ->
            let scx = ((), cx) in
            super#step scx st

    method check_usable pf (_, cx) usables only =
        (* Set `found_enabled_axioms` if some fact in the context refers to the
           `ENABLEDrules` pragma.  In the context (a telescope whose front,
           as visited by `Deque.iter`, is the outermost binder), the fact at
           front-index `fi` whose body is `Ix k` refers to the hypothesis at
           front-index `fi - k`.  This equals the original
           `get_val_from_id (cx_front cx (size - fi)) k`, but is computed in two
           linear passes instead of recomputing `cx_front` (O(context)) for
           every fact.  The previous O(context * #facts) scan ran for every
           `BY`/`OBVIOUS` and dominated elaboration on `INSTANCE`-heavy modules,
           whose contexts carry hundreds of imported facts. *)
        let size = Deque.size cx in
        let is_pragma = Array.make (size + 1) false in
        Deque.iter begin fun fi h -> match h.core with
          | Defn ({core = Bpragma (name, _, _)}, _, _, _)
            when name.core = "ENABLEDrules" -> is_pragma.(fi) <- true
          | _ -> ()
        end cx;
        let found = ref false in
        Deque.iter begin fun fi h -> match h.core with
          | Fact ({core = Ix k}, _, _) ->
              let t = fi - k in
              (* as in `E_t.get_val_from_id`, an index past the front of
                 the context is an error *)
              if t < 0 then failwith "unknown bound variable";
              if is_pragma.(t) then found := true
          | _ -> ()
        end cx;
        if !found then begin
            found_enabled_axioms <- true;
            end
end

(******************************************************************************)

let assert_module_exists name mcx mu =
    if not (StringMap.mem name mcx) then begin
      Errors.err ~at:mu "Module %S unknown\n%!" name;
      failwith "Module.Elab.normalize";
    end


(* Sharing the elaboration of common prefixes between modules.

   Flattening copies the exported units of the extended modules into every
   extending module, so modules that extend the same base (directly, or
   through a diamond of EXTENDS, which flattening resolves by including
   each extendee once) all start with the same units, and `normalize`
   elaborated that common prefix again for each of them.  `spin` is
   deterministic in its input units, its context, the modules of [mcx] it
   instantiates (normalized once per run) and the global counters it
   reads; so the state of a previous top-level module before its flat
   unit [k] (emitted units, context) is the state the current module
   reaches before its unit [k] when their first [k] flat units are
   equivalent (`unit_equiv`: the same parsed components, as flattening
   produces them), up to the numbering of LOCAL definitions (below).  The
   elaboration resumes from that state.

   - Top-level modules only (empty initial context); no `Submod` in the
     shared units (submodules extend [mcx]); no merged duplicate
     definition in them (merging rewrites the remaining units).
   - [salt_counter] numbers the LOCAL definitions of instantiated modules
     (`Op$n`).  It is global and only grows, so the numbers drawn while a
     module elaborated its units [0, k) are exactly the interval
     (salt0, saltk] of its counter values, and the full elaboration of the
     current module would draw the same sequence from its own start value
     c0.  Reusing renumbers n to n - salt0 + c0 in that interval (unit and
     hypothesis names, replayed text), and sets the counter to
     c0 + saltk - salt0, as the full elaboration leaves it.
   - [Std.unique] (step names) and the printers that cannot be replayed
     ([Util.output_epoch]: [Errors], toolbox messages) must not have moved
     over the shared units.
   - The text printed through the [Util] formatters while elaborating the
     shared units (e.g. `[INFO]: Auto-expanding ...`) is recorded and
     replayed at the same point (these printers end their messages with
     a flush, so nothing is pending in a formatter between two units).
   - When the two modules differ in importance (the important module also
     simplifies the proofs of its theorems), only theorems with omitted
     proofs that are not renamed as redundant are shared: simplification
     and the ENABLED-axioms check leave omitted proofs unchanged.
   Enabled by the command-line driver ([sharing]); off under any --debug
   flag (`--debug noelabshare` to compare). *)
type share_event =
  | Share_err of string | Share_err_flush
  | Share_std of string | Share_std_flush

(* state before a flat unit *)
type share_snap = {
  sn_pre : modunit Deque.dq ;          (* emitted units *)
  sn_cx : hyp Deque.dq ;               (* context *)
  sn_log : share_event array ref ;     (* log of the run that made it *)
  sn_nlog : int ;                      (* events of [sn_log] before it *)
  sn_salt0 : int ;                     (* counter at the start of that run *)
  sn_salt : int ;                      (* counter at this point *)
}

type share_run = {
  sr_units : modunit array ;
  sr_snaps : share_snap array ;        (* [sr_snaps.(k)]: before unit k *)
  sr_important : bool ;
}

let sharing = ref false
let share_runs : share_run list ref = ref []

let proof_equiv p1 p2 =
  p1 == p2 || (p1.props == p2.props && match p1.core, p2.core with
    | Omitted o1, Omitted o2 -> o1 = o2
    | _ -> false)

let unit_equiv a b =
  (match a.core with Submod _ -> false | _ -> true)
  && (a == b || (a.props == b.props && match a.core, b.core with
    | Constants l1, Constants l2 -> l1 == l2
    | Recursives l1, Recursives l2 -> l1 == l2
    | Variables l1, Variables l2 -> l1 == l2
    | Definition (d1, w1, v1, e1), Definition (d2, w2, v2, e2) ->
        d1 == d2 && w1 = w2 && v1 = v2 && e1 = e2
    | Axiom (n1, e1), Axiom (n2, e2) -> n1 == n2 && e1 == e2
    | Theorem (n1, s1, x1, p1, o1, u1), Theorem (n2, s2, x2, p2, o2, u2) ->
        n1 == n2 && s1 == s2 && x1 = x2 && o1 == o2 && u1 == u2
        && proof_equiv p1 p2
    | Mutate (h1, u1), Mutate (h2, u2) -> h1 = h2 && u1 == u2
    | Anoninst (i1, e1), Anoninst (i2, e2) -> i1 == i2 && e1 = e2
    | _ -> false))

(* unit [u] elaborates the same in an important and an unimportant module,
   in context [cx] *)
let importance_insensitive cx u =
  match u.core with
  | Theorem (nm, _, _, pf, _, _) ->
      (match pf.core with Omitted _ -> true | _ -> false)
      && (match nm with
          | None -> true
          | Some nm ->
              not (Expr.Anon.mem_named cx nm.core))
  | _ -> true

(* [renumber lo hi d str]: every "$n" of [str] with lo < n <= hi becomes
   "$(n+d)" ([salt] appends "$n"; TLA+ identifiers contain no '$') *)
let renumber lo hi d str =
  if d = 0 || lo >= hi || not (String.contains str '$') then str
  else begin
    let b = Buffer.create (String.length str + 8) in
    let len = String.length str in
    let i = ref 0 in
    while !i < len do
      let c = str.[!i] in
      Buffer.add_char b c ;
      incr i ;
      if c = '$' then begin
        let j = ref !i in
        while !j < len && str.[!j] >= '0' && str.[!j] <= '9' do incr j done ;
        if !j > !i && !j - !i <= 9 then begin
          let n = int_of_string (String.sub str !i (!j - !i)) in
          if lo < n && n <= hi then Buffer.add_string b (string_of_int (n + d))
          else Buffer.add_string b (String.sub str !i (!j - !i)) ;
          i := !j
        end
      end
    done ;
    Buffer.contents b
  end

(* renumber the names of the definitions in [pre] and [cx] *)
let renumber_state lo hi d pre cx =
  if d = 0 || lo >= hi then (pre, cx)
  else begin
    let done_ = Hashtbl.create 64 in    (* name -> (old df, new df) list *)
    let rn_df df =
      let nm = match df.core with
        | Operator (nm, _) | Bpragma (nm, _, _) | Instance (nm, _)
        | Recursive (nm, _) -> nm in
      let nm' = renumber lo hi d nm.core in
      if nm' == nm.core then df
      else begin
        let prev = try Hashtbl.find done_ nm.core with Not_found -> [] in
        match List.find_opt (fun (o, _) -> o == df) prev with
        | Some (_, n) -> n
        | None ->
            let nm' = nm' @@ nm in
            let df' = (match df.core with
              | Operator (_, e) -> Operator (nm', e)
              | Bpragma (_, e, m) -> Bpragma (nm', e, m)
              | Instance (_, i) -> Instance (nm', i)
              | Recursive (_, s) -> Recursive (nm', s)) @@ df in
            Hashtbl.replace done_ nm.core ((df, df') :: prev) ;
            df'
      end in
    let rn_unit mu = match mu.core with
      | Definition (df, wd, vis, ex) ->
          let df' = rn_df df in
          if df' == df then mu else Definition (df', wd, vis, ex) @@ mu
      | _ -> mu in
    let rn_hyp h = match h.core with
      | Defn (df, wd, vis, ex) ->
          let df' = rn_df df in
          if df' == df then h else Defn (df', wd, vis, ex) @@ h
      | _ -> h in
    (Deque.map (fun _ mu -> rn_unit mu) pre, Deque.map (fun _ h -> rn_hyp h) cx)
  end

(* replay the first [n] events of [log], renumbered *)
let share_replay lo hi d log n out_log =
  let oe = Format.pp_get_formatter_out_functions !Util.err_formatter () in
  let os = Format.pp_get_formatter_out_functions !Util.std_formatter () in
  let pend = Buffer.create 256 and pend_err = ref true in
  let push e = out_log e in
  let flush_pend () =
    if Buffer.length pend > 0 then begin
      let s = renumber lo hi d (Buffer.contents pend) in
      Buffer.clear pend ;
      if !pend_err then begin
        oe.Format.out_string s 0 (String.length s) ; push (Share_err s)
      end else begin
        os.Format.out_string s 0 (String.length s) ; push (Share_std s)
      end
    end in
  for i = 0 to n - 1 do
    match log.(i) with
    | Share_err s ->
        if not !pend_err then flush_pend () ;
        pend_err := true ; Buffer.add_string pend s
    | Share_std s ->
        if !pend_err then flush_pend () ;
        pend_err := false ; Buffer.add_string pend s
    | Share_err_flush -> flush_pend () ; oe.Format.out_flush () ; push Share_err_flush
    | Share_std_flush -> flush_pend () ; os.Format.out_flush () ; push Share_std_flush
  done ;
  flush_pend ()

(* is_anon = false => not yet anonymised *)
let rec normalize mcx cx m =
  let lvmark = Expr.Levels.cache_mark () in
  let origbody = m.core.body in
  let prefix = ref Deque.empty in
  let emit mu = prefix := Deque.snoc !prefix mu in
  let gencx = cx in
  (* prefix sharing (see [share_run]) *)
  let share_top = !sharing && Deque.size cx = 0
                  && not (Params.any_debugging ()) in
  let units = Array.of_list origbody in
  let nunits = Array.length units in
  let zbody = List.map (fun x -> x, false) origbody in
  let cells = Array.make (nunits + 1) [] in
  let rec fill k l =
    cells.(k) <- l ;
    match l with [] -> () | _ :: l -> fill (k + 1) l in
  fill 0 zbody ;
  let recording = ref share_top in
  let snaps = ref [] and nsnaps = ref 0 in
  let log = ref [] and nlog = ref 0 in
  let log_final = ref [||] in
  let salt0 = !salt_counter in
  let guard () = (Std.unique_count (), !Util.output_epoch) in
  let guard0 = guard () in
  let snapshot_at l cx =
    if !recording && !nsnaps <= nunits && l == cells.(!nsnaps) then begin
      if guard () <> guard0 then recording := false
      else begin
        snaps := { sn_pre = !prefix ; sn_cx = cx ; sn_log = log_final ;
                   sn_nlog = !nlog ; sn_salt0 = salt0 ;
                   sn_salt = !salt_counter } :: !snaps ;
        incr nsnaps
      end
    end in
  (* let submod_obs: Proof.T.obligation list ref = ref [] in *)
  let rec spin mcx cx l =
    snapshot_at l cx ;
    match l with
    | [] -> cx
    | (mu, is_anon) :: mus ->
      begin
        let print cx mu s =
            let hs = hyps_of_modunit mu in
            let pr_mu ff =
                ignore (M_fmt.pp_print_modunit (cx, Ctx.dot) ff mu) in
            let pr_seq ff =
                ignore (Expr.Fmt.pp_print_sequent (cx, Ctx.dot) ff
                               {context = Deque.of_list hs;
                                active = (At false) @@ mu}) in
            Util.eprintf ~debug:"inst" ~at:mu
                         "((%s)) modunit = %thyps = %t@." s
                         pr_mu pr_seq
            in
        let continue mcx cx mu s =
            emit mu;
            print cx mu s;
            let cx = Deque.append_list cx (hyps_of_modunit mu) in
            spin mcx cx mus
        in
        let const_visitor =
            object inherit Expr.Constness.const_visitor end in
        let redundant nm = match nm with
            | None -> false
            | Some nm ->
                Expr.Anon.mem_named cx nm.core
        in
        let map_proof cx nm sq pf mu m = begin
        (* add a definition for the theorem if it is named,
        to the context `cx` within the theorem's proof
        *)
            let (cx, sq) =
                match nm with
                    | Some nm ->
                        let op_sq = exprify_sequent sq @@ nm in
                        let op = Operator (nm, op_sq) @@ mu in
                        (Deque.snoc
                            cx
                            (Defn (op, Proof Always, Visible, Export) @@ mu),
                            app_sequent (shift 1) sq)
                    | None ->
                        (cx, sq)
                    in
            (* compute level of sequent *)
            let sq_expr = Expr.Levels.compute_level cx (noprops (Sequent sq)) in
            let sq = match sq_expr.core with
                | Sequent sq -> sq
                | _ -> assert false
                in
            (* add the theorem's hypotheses to the context `cx` within
            the theorem's proof
            *)
            let cx = Deque.append cx sq.context in
            let time_flag = Expr.Temporal_props.check_time_change
                sq.context Always in
            Util.eprintf ~debug:"simplify" ~at:mu
                "@[<v0>Simplifying:@,  THEOREM %a@,  %a@]"
                    (Expr.Fmt.pp_print_expr (Deque.empty, Ctx.dot))
                    (exprify_sequent sq @@ mu)
                    (Proof.Fmt.pp_print_proof (cx, Ctx.dot))
                    pf;
            (*let pf =
            let visitor1 = object
            inherit [unit] Proof.Visit.map as proofer
            inherit Expr.Constness.const_visitor
            method proof scx pf = proofer#proof scx pf
            end
            in
            visitor1#proof ((),cx) pf in*)
            let pf = anon#mproof mcx ([], cx) pf in
            (* comment this condition check to generate proofs for
            all modules, including submodules, even when the parser
            marks submodules as not important.
            *)
            if m.core.important then begin
                let pf = Proof.Simplify.simplify cx sq.active pf time_flag in
                    (* ((ref 0, StringMap.empty), cx) pf; *)
                let has = check_enabled_axioms_usage#find_enabled_axioms
                    cx pf in
                let pf = if has then begin
                    check_enabled_axioms_map#proof
                        ((ref 0, StringMap.empty), cx) pf
                    end else pf in
                pf
                end
            else
                pf
            end
            in
        let create_instance inst mcx cx mu ~local ~iname =
            assert_module_exists inst.inst_mod mcx mu;
            Util.eprintf ~debug:"inst" ~at:mu
                "Instantiating: %t@."
                (fun ff -> ignore (M_fmt.pp_print_modunit (cx, Ctx.dot) ff mu));
            let submus =
                instantiate anon mcx cx (inst @@ mu)
                    ~local:local ~iname:iname in
            (* iterate over the list of statements introduced by `INSTANCE`,
            concatenated with the remaining module units (the list `mus`).
            *)
            let is_anon = true in
            let same x = (x, is_anon) in
            let submus = List.map same submus in
            spin mcx cx (submus @ mus)
            in
        match mu.core with
        | Anoninst (inst, loc) ->
            create_instance inst mcx cx mu ~local:loc ~iname:("" @@ mu)
        | Definition ({core = Instance (nm, inst)}, _, _, ex) ->
            create_instance inst mcx cx mu ~local:ex ~iname:nm
        | Definition ({core = Operator (nm, _)} as df, wd, vis, ex)
            (* treat pragma definitions as usual operator definitions *)
        | Definition ({core = Bpragma (nm, _, _)} as df, wd, vis, ex) ->
          begin
            let df = if is_anon then df else anon#defn ([], cx) df in
            let df = const_visitor#defn ((), cx) df in
            let mu = Definition (df, wd, vis, ex) @@ mu in
            (* merge identical operator definitions *)
            let h = Defn (df, wd, vis, ex) @@ mu in
            match Expr.Anon.find_named cx nm.core with
            | Some (x, ({core = Defn (d, _, _, _)} as oh)) ->
                let oh = app_hyp (shift (x + 1)) oh in
                let eq =
                  match d.core with
                  | Recursive _ -> true
                  | _ -> Expr.Eq.hyp oh h
                in
                if eq then begin
                  (* the remaining units are rewritten: stop recording *)
                  recording := false ;
                  let mus,flags = List.split mus in
                  let (_, mus) =
                    M_subst.app_modunits (scons (Ix (x + 1) @@ h) (shift 0)) (mus) in
                  let mus = List.combine mus flags in
                    spin mcx cx mus
                end else begin
                  continue mcx cx mu "Definition1"
                end
            | _ ->
                continue mcx cx mu "Definition2"
          end
        | Recursives _
        | Definition ({core = Recursive _}, _, _, _)
            (* FIXME eliminate redundant definitions here too *)
        | Constants _
        | Variables _ -> continue mcx cx mu "Variables"
        | Axiom (nm, e) ->
            if redundant nm then begin
              spin mcx cx mus
            end else begin
              let e = anon#mexpr mcx ([], cx) e in
              let e = const_visitor#expr ((), cx) e in
              (* an assumption holds at all times, so it must be constant *)
              if Expr.Levels.get_level (Expr.Levels.compute_level cx e) > 0
              then begin
                Errors.err ~at:e "Assumptions must be level 0 (Constant).";
                failwith "Module.Elab.normalize"
              end;
              let mu = Axiom (nm, e) @@ mu in
              continue mcx cx mu "Axiom"
            end
        | Theorem (nm, sq, naxs, pf, pf_orig, summ) ->
            let (nm, pf, pf_orig) =
              if redundant nm then begin
                let name =
                  match nm with
                  | Some n -> ("(redundant)" ^ n.core) @@ n
                  | _ -> assert false
                in
                (Some name, Obvious @@ pf, Obvious @@ pf_orig)
              end else (nm, pf, pf_orig)
            in
            begin
              let (_, sq) = anon#msequent mcx ([], cx) sq in
              let (_, sq) = const_visitor#sequent ((),cx) sq in
              let pf = map_proof cx nm sq pf mu m in
              (* we apply it later to obligations so we can skip the proofs
               * themselves *)
              (*
                let pf =
                let visitor = object
                  inherit [unit] Proof.Visit.map as proofer
                  inherit Expr.Constness.const_visitor
                  method proof scx pf = proofer#proof scx pf
                end
                in
                visitor#proof ((),cx) pf in
              let pf =
                let visitor = object
                  inherit [unit] Proof.Visit.map as proofer
                  inherit Expr.Leibniz.leibniz_visitor
                  method proof scx pf = proofer#proof scx pf
                end
                in
                visitor#proof ((),cx) pf in *)
              let mu = Theorem (nm, sq, naxs, pf, pf_orig, summ) @@ mu in
              continue mcx cx mu "Theorem"
            end
        | Mutate (uh, us) ->
            let us = anon#musable mcx ([], cx) us in
            let mu = Mutate (uh, us) @@ mu in
            continue mcx cx mu "Mutate"
        | Submod m ->
            let (mcx, m, _) = normalize mcx cx m in
            (* let (m, obs, summ) = M_gen.generate gencx m in
            submod_obs := List.append !submod_obs obs; *)
            let mu = Submod m @@ mu in
            continue mcx cx mu "Submod"
        end
  in
  let start =
    if not share_top then None
    else
      let consider (best, bk) r =
        let lim = min (Array.length r.sr_snaps - 1) nunits in
        let same_imp = (r.sr_important = m.core.important) in
        let k = ref 0 in
        while !k < lim
              && unit_equiv r.sr_units.(!k) units.(!k)
              && (same_imp
                  || importance_insensitive r.sr_snaps.(!k).sn_cx units.(!k))
        do incr k done ;
        if !k > bk then (Some r, !k) else (best, bk) in
      match List.fold_left consider (None, 0) !share_runs with
      | (Some r, k) -> Some (r, k)
      | (None, _) -> None
  in
  let (start_cx, start_list) = match start with
    | None -> (cx, zbody)
    | Some (r, k) ->
        let sn = r.sr_snaps.(k) in
        let lo = sn.sn_salt0 and hi = sn.sn_salt and d = salt0 - sn.sn_salt0 in
        let (pre, cxk) = renumber_state lo hi d sn.sn_pre sn.sn_cx in
        share_replay lo hi d !(sn.sn_log) sn.sn_nlog
          (fun e -> log := e :: !log ; incr nlog) ;
        salt_counter := salt0 + (hi - lo) ;
        prefix := pre ;
        (* this module's states before units 0..k-1 are those of [r]
           (in its numbering); its own start here *)
        snaps := List.rev (Array.to_list (Array.sub r.sr_snaps 0 k)) ;
        nsnaps := k ;
        (cxk, cells.(k))
  in
  (* record the text printed through the [Util] formatters *)
  let tap ff mk mkflush =
    let o = Format.pp_get_formatter_out_functions ff () in
    Format.pp_set_formatter_out_functions ff { o with
      Format.out_string = (fun s p n ->
        o.Format.out_string s p n ;
        if !recording then begin
          log := mk (String.sub s p n) :: !log ; incr nlog
        end) ;
      Format.out_flush = (fun () ->
        o.Format.out_flush () ;
        if !recording then begin log := mkflush :: !log ; incr nlog end) } ;
    (ff, o) in
  let taps =
    if not share_top then []
    else
      let te = tap !Util.err_formatter (fun s -> Share_err s) Share_err_flush in
      if !Util.std_formatter == !Util.err_formatter then [te]
      else [te ; tap !Util.std_formatter (fun s -> Share_std s) Share_std_flush]
  in
  let untap () =
    List.iter (fun (ff, o) -> Format.pp_set_formatter_out_functions ff o) taps in
  let _cx =
    Fun.protect ~finally:untap (fun () -> spin mcx start_cx start_list) in
  if share_top then begin
    log_final := Array.of_list (List.rev !log) ;
    share_runs := {
      sr_units = units ;
      sr_snaps = Array.of_list (List.rev !snaps) ;
      sr_important = m.core.important ;
    } :: !share_runs
  end ;
  (* The level-cache cells filled while elaborating this module each pin
     the context of their query (whole module contexts here), and nothing
     reads them once the module is elaborated; release them so that they
     do not accumulate across the modules of a run. *)
  Expr.Levels.cache_release lvmark ;
    Util.eprintf ~debug:"noprinting" "%a"
        (fun fmt cx -> ignore (
            Expr.Fmt.pp_print_sequent (Deque.empty, Ctx.dot) fmt cx))
        ({context = _cx ; active = Ix(1) @@ m});
  let prefix = Deque.to_list !prefix in
  let maybe_salt mu =
    if has mu salt_prop then begin
      let mu = match mu.core with
        | Definition ({core = Operator (nm, e)} as df, wd, vis, ex) ->
            Definition (Operator (salt nm, e) @@ df, wd, vis, ex) @@ mu
        | Definition ({core = Instance (nm, ins)} as df, wd, vis, ex) ->
            Definition (Instance (salt nm, ins) @@ df, wd, vis, ex) @@ mu
        | _ ->
            Errors.bug ~at:mu "Module.Elab.normalize: has salt_prop"
      in remove mu salt_prop
    end else mu
  in
  let prefix = List.map maybe_salt prefix in
  let m = { m.core with body = prefix } @@ m in
  let (m, obs, summ) =
    if m.core.important then begin
      Timing.start Timing.gen ;
      Std.finally Timing.stop (M_gen.generate gencx) m
    end
    else (m, [], {
            sum_total = 0 ;
            sum_absent = 0, [] ;
            sum_omitted = 0, [] ;
            sum_suppressed = 0, []
          })
  in
  (* let all_obs = List.append obs !submod_obs in *)
  let m = match m.core.stage with
    | Special -> m
    | Flat ->
        let stage = Final { final_named  = origbody
                          (* ; final_obs    = Array.of_list all_obs *)
                          ; final_obs    = Array.of_list obs
                          ; final_status = (Unchecked, summ)
                          }
        in { m.core with stage = stage } @@ m
    | Parsed ->
        Errors.bug ~at:m "Elaborating an unflattened module"
    | Final _ ->
        Errors.bug ~at:m "Elaborating a final module"
  in
  let m = { m.core with defdepth = Deque.size gencx } @@ m in
  let mcx = StringMap.add m.core.name.core m mcx in
  (mcx, m, summ)
