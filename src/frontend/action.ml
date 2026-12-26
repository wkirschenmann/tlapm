(*
 * frontend/action.ml
 * The action frontend is responsible on transforming obligations containing
 * actions to purely first-order obligations
 * 1) expend definitions of UNCHANGED, [A]_v and <<A>>_v
 * 2) distribute primes over constant operators
 * 3) for a leibniz non-constant operator op, distribute primes over hash(op) (we
 * treat all non-constant operators right now, see comment below)
 * 4) primed atoms: constant atoms -> a, else -> hash(a)
 * 5) coalesce all non-leibniz operators and primed non-leibniz operators
 * (postponed, see comment below).
 *
 * comment:
 * this will be done only after we integrate the SANY parser to TLAPM as we dont
 * have the leibnizicy information right now in TLAPM.

 * Copyright (C) 2013-2019 INRIA and Microsoft Corporation
 *)

open Ext
open Format
open Tla_parser
open Property

open Expr.T
open Proof.T
open Expr.Subst

open Symbol_commute
open Coalesce

module B = Builtin

type ctx = int Ctx.ctx
let dot : ctx = Ctx.dot
let bump : ctx -> ctx = Ctx.bump
let length : ctx -> int = Ctx.length



let cook x = "is" ^ pickle x

let adj cx v =
  let cx = Ctx.push cx (pickle v.core) in
  (cx, pickle (Ctx.string_of_ident (fst (Ctx.top cx))))

let rec adjs cx = function
  | [] -> (cx, [])
  | v :: vs ->
      let (cx, v) = adj cx v in
      let (cx, vs) = adjs cx vs in
      (cx, v :: vs)

let lookup_id cx n =
  assert (n > 0 && n <= Ctx.length cx) ;
  let id = Ctx.string_of_ident (fst (Ctx.index cx n)) in
  id

let crypthash (cx : ctx) e =
  let s =
    let b = Buffer.create 10 in
    let fmt = Format.formatter_of_buffer b in
    Expr.Fmt.pp_print_expr (Deque.empty, cx) fmt e ;
    Format.pp_print_flush fmt () ;
    Buffer.contents b
  in
  "hash'" ^ Digest.to_hex (Digest.string s)

(* Note: we append "#prime" to get a variable name that is not in the
   space of regular TLA identifers. It will be transcoded by
   [Tla_parser.pickle] into a regular identifier without clash.
*)
let prime_replace str = Opaque (str ^ "#prime")

let eliminate_primes =
  let visitor = object (self : 'self)
    inherit [unit] Expr.Visit.map_visible_hyp as super
    method expr scx e = match e.core with
      | Apply ({ core = (Internal B.Prime | Internal B.StrongPrime) }, args) ->
          let e2 = List.hd args in begin
        match args with
          | [{core = Ix n}] -> begin
            match Deque.nth ~backwards:true (snd scx) (n - 1) with
            | Some {core = Fresh (name,_,_,_)} -> {e2 with core = prime_replace
            name.core}
            | Some {core = Flex {core = name}} -> {e2 with core = prime_replace  name}
            | Some {core = Defn ({core = Operator (name,_)},_,_,_)} -> {e2 with core =
              prime_replace name.core }
            | _ -> failwith "Action.eliminate_primes: cannot find DB index"
          end
            (* TODO:
            since we cannot distinguish between leibniz and non-leibniz
            operators, we treat all of them as leibniz and we cannot obtain a
            primed application. We need to change distribute_primes to check for
            leibnizity and in case of non-leibniz, instead of prime-distribute,
            we jst need to return the primed application. In the prime
            elimination we need to coalesce the application
            *)
          | [{ core = Apply (op, args)}] -> failwith "Action.eliminate_primes: \
            should be impossible for now, see comment in code"
          | _ -> failwith "Action.eliminate_primes: unknown arguments for Prime"
      end
      | _ -> super#expr scx e

  end in
  fun scx e ->
    let ret = try visitor#expr scx e with
    | Failure msg ->
        Util.eprintf ~at:e
          "@[<v2>offending expr =@,%t@]@."
          (fun ff -> Expr.Fmt.pp_print_expr ((snd scx), Ctx.dot) ff e) ;
          prerr_string "Message: "; prerr_string msg;
        failwith msg
    in
    ret

let expand_prime_defs scx ob =
  let ob = Expr.Tla_norm.expand_action scx ob in
  let ob = Expr.Tla_norm.expand_unchanged scx ob in
  ob

let coalesce_non_leibniz ob = ob

(** Aux functions for commuting symbols **)

(* all symbols must be idempotent? *)

(* Prime commuter:
  * prime should be always commutted over applications since there is an
  * assumption that SANY will prevent applying a non-leibniz operator.
  * prime should not commute over other structures like sequents, etc.
  * Note1: we assume that all primed expressions must be leibniz and that
  * this is determined by SANY!
  * *)
let prime_commuter =
  let prime e = Apply (Internal Builtin.Prime @@ e, [e]) @@ e in
  object (self)
    inherit [int] Expr.Visit.map_visible_hyp as super
(*    method expr scx e =
      (* all constant expression cancel the modality *)
      if (Expr.Constness.is_const e) then e
      else match e.core with
      (* atoms, whether definitios, variables, constants, etc, are assumed here
       * to be non-constant and therefpre prime cannot be further commuted *)
      | Ix n -> prime e
      (* we cannot commute primes over this symbols *)
      |  Opaque _ | Sequent _ | Let _ | Tquant _ | Tsub _ |
        Fair _  -> prime e
      (* for the rest, we just commute the prime one step down the structure of
       * the expression *)
      | _ -> super#expr scx e*)
    method expr ((base_depth, cx) as scx) e =
      match e.core with
       | Ix n -> begin
           let bound_here = n <= Deque.size cx - base_depth in
           match (get_val_from_id cx n).core with
           | Fresh (_, _, Constant, _) -> e
           | Fresh (_, _, Unknown, _) when bound_here -> e
           | Defn ({core = Operator (_,op)}, _, _, _) when
           ((Expr.Levels.get_level op) = 0) -> e
           | _ -> prime e
         end
       | Apply ({core=Internal ENABLED; _}, _)
       | Opaque _ | Sequent _ | Let _ ->
          prime e
       | Apply ({core=Internal
              (UNCHANGED | Cdot |
               Leadsto | Actplus | Box _ | Diamond); _}, _)
       | Tquant _ | Sub _ | Tsub _ | Fair _ ->
          assert false
       | _ -> super#expr scx e
  end

(* Box commuter:
  * Box commutes with conjunctions and universal quantifiers with constant-level domains
  * Box should be cancelled over constant expressions
  * *)
let box_commuter =
  let box e = Apply (Internal (Builtin.Box true) @@ e, [e]) @@ e in
  object (self)
    inherit [int] Expr.Visit.map_visible_hyp as super
    method expr scx e =
      (* all constant expression cancel the modality *)
      if ((Expr.Levels.get_level e) = 0) then e
      else match e.core with
      (* Conjunctions *)
      | Apply ({core = Internal Builtin.Conj}, _)
      | Tquant (Forall, _,_) ->
          super#expr scx e
      (* The generic visitor also visits domains. Keep the whole quantifier
         boxed if a domain is not constant-level, rather than applying [] to it. *)
      | Quant (Forall, bounds, _) when List.for_all (function
          | _, _, Domain dom -> Expr.Levels.get_level dom = 0
          | _, _, (No_domain | Ditto) -> true) bounds ->
          super#expr scx e
      | _ -> box e
  end

(* Diamond commuter:
  * Diamond commutes with disjunctions and existential quantifiers with constant-level domains
  * Dia should be cancelled over constant expressions
  * *)
let dia_commuter =
  let dia e = Apply (Internal Builtin.Diamond @@ e, [e]) @@ e in
  object (self)
    inherit [int] Expr.Visit.map_visible_hyp as super
    method expr scx e =
      (* all constant expression cancel the modality *)
      if ((Expr.Levels.get_level e) = 0) then e
      else match e.core with
      (* Disjunctions *)
      | Apply ({core = Internal Builtin.Disj}, _)
      | Tquant (Exists, _,_) ->
          super#expr scx e
      (* As with [], only descend when all domains are constant-level. *)
      | Quant (Exists, bounds, _) when List.for_all (function
          | _, _, Domain dom -> Expr.Levels.get_level dom = 0
          | _, _, (No_domain | Ditto) -> true) bounds ->
          super#expr scx e
      | _ -> dia e
  end

(* general functions for commuting symbols
 * *)
let apply_stripper = function
  | {core = Apply(_,[e])} -> e
  | _ -> failwith "apply_stripper can be applied only to mondaic applications"


let mymap =
  let m = SymbolMap.empty in
  let m = SymbolMap.add (noprops (Apply (noprops (Internal Builtin.Prime), [])))
  (prime_commuter, apply_stripper) m in
  let m = SymbolMap.add (noprops (Apply (noprops (Internal (Builtin.Box true)), [])))
  (box_commuter, apply_stripper) m in
  let m = SymbolMap.add (noprops (Apply (noprops (Internal Builtin.Diamond), [])))
  (dia_commuter, apply_stripper) m in
  m

(* END of aux functions section *)


(* Of a hidden definition, the later passes read only the level at the top
   of its body, which [expand_prime_defs] and [symbol_commute] keep unless
   they rewrite that top node itself, and the backends do not read its body
   (except the SMT encoding with smarter_types): replace the rest of a
   leveled body by TRUE. *)
let blank_hidden_defns _ e = match e.core with
  | Sequent sq when not (Params.debugging "smarter_types") ->
      let blank h = match h.core with
        | Defn ({ core = Operator (nm, b) } as df, wd, Hidden, ex)
          when Expr.Levels.has_level b && (match b.core with
            | Sub _ | Tsub _ | Apply ({ core = Internal
                (B.UNCHANGED | B.Prime | B.Box _ | B.Diamond) }, _) -> false
            | _ -> true) ->
            let tt = noprops (Internal B.TRUE) in
            let b = match b.core with
              | Lambda (xs, _) -> Lambda (xs, tt) @@ b
              | _ -> Internal B.TRUE @@ b in
            Defn (Operator (nm, b) @@ df, wd, Hidden, ex) @@ h
        | _ -> h in
      Sequent { sq with context = Deque.map (fun _ h -> blank h) sq.context } @@ e
  | _ -> e

let passes = [
  Expr.Levels.compute_level;
  Expr.SubstOp.compute_subst;
  blank_hidden_defns;
  (fun cx -> expand_prime_defs ((), cx));
  (fun cx -> symbol_commute mymap ~cx);
  coalesce_modal ]

(* Each pass maps hypothesis [i] from its own results on [0..i-1].  For
   the context prefix physically equal (==) to the previous obligation's,
   these are the results kept from it, and the passes visit only the rest
   of the context, given the kept results as the context they start in. *)
let last = ref ([||], List.map (fun _ -> [||]) passes)

let process_obligation ob =
  let dq a = Deque.of_list (Array.to_list a) in
  let raw = Array.of_list (Deque.to_list ob.obl.core.context) in
  let (old, outs) = !last in
  let n = min (Array.length raw) (Array.length old) in
  let rec common i = if i < n && raw.(i) == old.(i) then common (i + 1) else i in
  let k = common 0 in
  (* No backend reads the body of a hidden fact: replace it by TRUE. *)
  let blank h = match h.core with
    | Fact (_, Hidden, tm) -> Fact (noprops (Internal Builtin.TRUE), Hidden, tm) @@ h
    | _ -> h in
  let rest = dq (Array.map blank (Array.sub raw k (Array.length raw - k))) in
  let step (e, outs) pass out =
    let pre = Array.sub out 0 k in
    match pass (dq pre) e with
    | { core = Sequent sq } as e ->
        (e, Array.append pre (Array.of_list (Deque.to_list sq.context)) :: outs)
    | _ -> failwith "Proof_prep.normalize" in
  let e = noprops (Sequent { ob.obl.core with context = rest }) in
  let (e, outs) = List.fold_left2 step (e, []) passes outs in
  last := (raw, List.rev outs);
  match e.core, outs with
  | Sequent sq, out :: _ ->
      { ob with obl = { ob.obl with core = { sq with context = dq out } } }
  | _ -> failwith "Proof_prep.normalize"
