(* Conversion of identifiers to De Bruijn indices.

Copyright (C) 2008-2010  INRIA and Microsoft Corporation
*)
open Property
open E_t
open E_subst

module Elab = E_elab
module Visit = E_visit
module Deref = E_deref
module Eq = E_eq


let ( |> ) x f = f x


(* see also `Expr.T.hyp_name` *)
let hyp_is_named what h = match h.core with
    | Fresh (nm, _, _, _)
    | Flex nm
    | Defn ({core =
              Operator (nm, _)
            | Instance (nm, _)
            | Bpragma(nm,_,_)
            | Recursive (nm, _)},
            _, _, _) ->
        nm.core = what
    | Fact (_, _, _) -> false
    | FreshTuply _ -> assert false  (* unexpected
        case *)


(* Lookup of a hypothesis by name.

   [find_named cx name] = [Deque.find ~backwards:true cx (hyp_is_named name)]
   and [mem_named cx name] = [Deque.find cx (hyp_is_named name) <> None].
   The linear search compares the name with each hypothesis, newest
   first, and goes through the whole context when the name is absent,
   which is the usual case when a module defines a new name.

   For a large context, a persistent map from each name to the position
   of its newest hypothesis answers instead.  The map is built for a
   context [base] and serves every context that extends [base] by
   sharing its cells (see [Deque.extension]), as contexts grow with
   [snoc] and [append_list]: the hypotheses added after [base] are
   searched first, then the map.  A map is extended, without changing
   it, when the context has grown by many hypotheses.  A few maps are
   kept, for the contexts in use at a time.

   A context that holds a [FreshTuply] gets no map: [hyp_is_named]
   fails on it, and the linear search only fails if it reaches it.

   TLAPM_CHECK_NAMEIX=1 compares each answer with the linear search. *)

module SMap = Map.Make (String)

type name_index = {
  nbase : hyp Deque.dq ;
  nmap : (int * hyp) SMap.t ;  (* forward position, hypothesis *)
}

exception No_index

let name_of_hyp h = match h.core with
  | Fresh (nm, _, _, _)
  | Flex nm
  | Defn ({core = Operator (nm, _) | Instance (nm, _)
                 | Bpragma (nm, _, _) | Recursive (nm, _)}, _, _, _) ->
      Some nm.core
  | Fact _ -> None
  | FreshTuply _ -> raise No_index

(* [xs] are the hypotheses at forward positions [p0], [p0 + 1], ... *)
let add_names map p0 xs =
  let rec go p map = function
    | [] -> map
    | h :: xs ->
        let map = match name_of_hyp h with
          | Some nm -> SMap.add nm (p, h) map
          | None -> map
        in
        go (p + 1) map xs
  in
  go p0 map xs

let nameix_small = 64      (* below this size, search linearly *)
let nameix_walk = 32       (* hypotheses searched before the map *)
let nameix_reach = 1024    (* longest extension of a map's context *)
let nameix_slots = 16
let nameix : name_index option array = Array.make nameix_slots None
let nameix_bases : hyp Deque.dq option array = Array.make nameix_slots None
let nameix_next = ref 0

let nameix_check =
  match Sys.getenv_opt "TLAPM_CHECK_NAMEIX" with
  | Some ("" | "0") | None -> false
  | Some _ -> true

let nameix_store ix =
  nameix.(!nameix_next) <- Some ix ;
  nameix_bases.(!nameix_next) <- Some ix.nbase ;
  nameix_next := (!nameix_next + 1) mod nameix_slots

(* the map for [cx], with the hypotheses of [cx] that it lacks, newest
   first; or [raise No_index] *)
let nameix_for cx =
  match Deque.extension_among nameix_bases cx nameix_reach with
  | Some (k, xs) ->
      let ix = Option.get nameix.(k) in
      if Deque.size cx - Deque.size ix.nbase <= nameix_walk then
        (ix, List.rev xs)
      else begin
        let ix = { nbase = cx ;
                   nmap = add_names ix.nmap (Deque.size ix.nbase) xs } in
        nameix_store ix ;
        (ix, [])
      end
  | None ->
      let ix = { nbase = cx ;
                 nmap = add_names SMap.empty 0 (Deque.to_list cx) } in
      nameix_store ix ;
      (ix, [])

let find_named_ix cx name =
  let (ix, recent) = nameix_for cx in
  (* a [FreshTuply] among the recent hypotheses: let the linear search,
     in its own direction, decide whether it is reached *)
  if List.exists (fun h -> match h.core with
      | FreshTuply _ -> true | _ -> false) recent
  then raise No_index ;
  let rec search k = function
    | h :: hs -> if hyp_is_named name h then Some (k, h) else search (k + 1) hs
    | [] -> begin match SMap.find_opt name ix.nmap with
        | Some (p, h) -> Some (Deque.size cx - 1 - p, h)
        | None -> None
      end
  in
  search 0 recent

let find_named cx name =
  if Deque.size cx < nameix_small then
    Deque.find ~backwards:true cx (hyp_is_named name)
  else match find_named_ix cx name with
    | exception No_index -> Deque.find ~backwards:true cx (hyp_is_named name)
    | r ->
        if nameix_check then begin
          let l = Deque.find ~backwards:true cx (hyp_is_named name) in
          let same = match r, l with
            | None, None -> true
            | Some (k, h), Some (k', h') -> k = k' && h == h'
            | _ -> false in
          if not same then failwith ("Expr.Anon: name index mismatch on " ^ name)
        end ;
        r

let mem_named cx name =
  if Deque.size cx < nameix_small then
    Deque.find cx (hyp_is_named name) <> None
  else match find_named_ix cx name with
    | exception No_index -> Deque.find cx (hyp_is_named name) <> None
    | r ->
        let r = r <> None in
        if nameix_check && r <> (Deque.find cx (hyp_is_named name) <> None)
        then failwith ("Expr.Anon: name index mismatch on " ^ name) ;
        r


let%test "mem_named on a context ending with a FreshTuply" =
  let base = Deque.of_list (List.init 120 (fun i ->
      noprops (Flex (noprops ("v" ^ string_of_int i))))) in
  ignore (mem_named base "v0") ;
  let cx = Deque.snoc base
      (noprops (FreshTuply ([noprops "t"], Unbounded))) in
  mem_named cx "v3"


let anon_apply index op args =
    let ix = Ix index @@ op in
    match args with
    | [] -> ix
    | _ -> Apply (ix, args) @@ op


let standard_form
        ~cx ~index ~wd op args =
    match wd with
    | Builtin -> begin
        let ix = app_expr
            (shift index) op in
        match args with
        | [] -> ix.core @@ op
        | _ ->
            let e = normalize
                ~cx:cx ix args in
            e @@ op
        end
    | _ ->
        anon_apply index op args


class anon_sg = object (self: 'self)
  inherit [string list] Visit.map
        as super

  method expr scx e =
    match e.core with
    | Bang (
            {core=Apply (
                {core = Opaque op},
                args)},
            sels) -> begin
        let sels = List.map
            (self#sel scx) sels in
        let args = List.map
            (self#expr scx) args in
        let scx = ([], snd scx) in
        (* check the operator without the
        "use <1>1 in proof of <1>1" warning *)
        let rec check
                (pfx, pargs)
                sels
                is_inst =
            begin
            let hyp = find_named (snd scx) pfx in
            match hyp with
            | None -> begin
                match sels with
                | Sel_lab (sfx, sargs) :: sels ->
                    let sargs = List.map
                        (self#expr scx) sargs in
                    check
                        (pfx ^ "!" ^ sfx,
                         pargs @ sargs)
                        sels true
                (* a enlever *)
                | (Sel_num n) :: sels ->
                    Util.eprintf ~at:e
                        "Operator \"%s\" not found" pfx;
                    Errors.set
                        e (Printf.sprintf
                            "Operator \"%s\" not found" pfx);
                    failwith "Expr.Anon: 1NUM"
                | (Sel_down) :: sels ->
                    Util.eprintf ~at:e
                        "Operator \"%s\" not found" pfx;
                    Errors.set
                        e (Printf.sprintf
                            "Operator \"%s\" not found" pfx);
                    failwith "Expr.Anon: 1DOWN"
                | (Sel_at) :: sels ->
                    Util.eprintf ~at:e
                        "Operator \"%s\" not found" pfx;
                    Errors.set
                        e (Printf.sprintf
                            "Operator \"%s\" not found" pfx);
                    failwith "Expr.Anon: 1AT"
                | (Sel_inst _) :: sels ->
                    Util.eprintf ~at:e
                        "Operator \"%s\" not found" pfx;
                    Errors.set
                        e (Printf.sprintf
                            "Operator \"%s\" not found" pfx);
                    failwith "Expr.Anon: 1INST"
                | [] ->
                    Util.eprintf ~at:e
                        "Operator \"%s\" not found" pfx;
                    Errors.set
                        e (Printf.sprintf
                            "Operator \"%s\" not found" pfx);
                    failwith "Expr.Anon: 1EMPTY"
                | _ ->
                    Util.eprintf ~at:e
                        "Operator \"%s\" not found" pfx;
                    Errors.set
                        e (Printf.sprintf
                            "Operator \"%s\" not found" pfx);
                    failwith "Expr.Anon: 1"
              end
            | Some (dep,
                    {core=Defn ({core=(
                        Operator (_, op)
                        | Bpragma (_, op, _)
                    )}, wd, _, _)}) ->
                begin match sels with
                  | [] when is_inst -> begin
                      let ix = Ix (dep + 1) @@ e in
                      match pargs with
                        | [] -> ix
                        | pargs ->
                            standard_form ~cx:(snd scx) ~index:(dep + 1) ~wd:wd
                              (op.core @@ e) pargs
                    end
                  | _ -> begin
                      let op = app_expr (shift (dep + 1)) op in
                      let op = Util.set_locus op (Util.get_locus e) in
                      let se = Deref.resolve_bang (snd scx) op pargs sels in
                      if Deref.is_badexp se then begin
                        Util.eprintf ~at:e "Could not resolve subexpression reference" ;
                        Errors.set e (Printf.sprintf "Could not resolve subexpression reference");
                        failwith "Expr.Anon: 2"
                      end ;
                      Util.set_locus se (Util.get_locus e)
                    end
                end
            | Some _ ->
                let cx = snd scx in
                let expr_str = E_fmt.string_of_expr cx e in
                Util.eprintf ~at:e "%s"
                    ("invalid subexpression reference in:  " ^ expr_str) ;
                 Errors.set e (Printf.sprintf "invalid subexpression reference");
                 failwith "Expr.Anon: 3"
        end in
        check (op, args) sels false
      end
    | Bang (b, sels) ->
        self#expr scx (Bang (Apply (b, []) @@ b, sels) @@ e)
    | Apply ({core = Opaque name}, args) ->
      begin
        if List.mem name (fst scx) then
            begin
                Errors.err ~at:e
                    "Warning: %s does not introduce any assumptions. \
                     It does not make sense to use it here.\n" name;
                Internal (Builtin.TRUE) @@ e
            end
        else
            begin
                let args = List.map (self#expr scx) args in
                let cx = snd scx in
                let pair = find_named cx name in
                match pair with  (* Replace operator application with the
                    de Bruijn index of the operator.
                    Defined operators are not expanded. *)

                    (* defined or builtin operator *)
                    | Some (depth, {core=Defn (defn, wd, _, _)}) ->
                        begin
                        match defn.core with
                        | Operator (_, op) ->
                            let cx = snd scx in
                            (* An increment by 1 is needed
                            to convert the 0-based depth to
                            a 1-based De Bruijn index.
                            *)
                            let index = depth + 1 in
                            let op = op.core @@ e $$ defn in
                            (* does not expand defined operators *)
                            standard_form
                                ~cx:cx ~index:index ~wd:wd op args
                        | Instance _
                        | Bpragma _ ->
                            let index = depth + 1 in
                            let op = e $$ defn in
                            anon_apply index op args
                        | Recursive _ ->
                            Errors.set defn "Recursive operators not supported by TLAPS";
                            failwith "Expr.Anon: Recursive"
                        end
                    (* declared operator *)
                    | Some (depth, ({core=Fresh _} as decl)) ->
                        let index = depth + 1 in
                        let op = e $$ decl in
                        anon_apply index op args
                    | Some (depth, ({core=Flex _} as decl)) ->
                        assert ((List.length args) = 0);
                        let index = depth + 1 in
                        let op = e $$ decl in
                        Ix index @@ op
                    (* unexpected cases *)
                    | Some (_, {core=Fact _ | FreshTuply _}) ->
                        assert false
                    | None ->
                         (* TODO? allow builtin operators here ?
                         possibly passing a context with builtin operators
                         present as the starting context. *)
                         Util.eprintf ~at:e "Operator \"%s\" not found" name ;
                         Errors.set e (Printf.sprintf "Operator \"%s\" not found" name);
                         failwith "Expr.Anon: 4"
            end
      end
    | Opaque _ -> self#expr scx (Apply (e, []) @@ e)
        (* remove parentheses that appear in the source text *)
    | Parens (e, {core = Syntax}) -> self#expr scx e
    | _ -> super#expr scx e

  method hyp scx h = match h.core with
    | Fact (e, vis, NotSet) ->
      let adj (s, cx) h =
        (s, Deque.snoc cx h) in
        let e = self#expr scx e in
        let h = Fact (e, vis, E_temporal_props.compute_time (snd scx) e) @@ h in
        (adj scx h, h)
    | Fact (e, vis, ts) ->
      let adj (s, cx) h =
        (s, Deque.snoc cx h) in
        let e = self#expr scx e in
        let h = Fact (e, vis, ts) @@ h in
        (adj scx h, h)
    | _ -> super#hyp scx h

  method pform scx pf = match pf.core with
    | Nlabel (l, ns) ->
        let xs = List.map begin
          fun n -> match find_named (snd scx) n.core with
            | None ->
                Util.eprintf ~at:pf "Identifier \"%s\" in label parameters not found" n.core ;
                Errors.set pf (Printf.sprintf "Identifier \"%s\" in label parameters not found" n.core);
              failwith "Expr.Anon"
            | Some (dep, _) ->
                (n, dep + 1)
        end ns in
        Xlabel (l, xs) @@ pf
    | _ -> super#pform scx pf

  method defn scx df = match df.core with
    | Operator (nm, op) ->
        let op = match op.core with
          | Fcn _ ->
              let nscx = Visit.adj scx (Fresh (nm, Shape_expr, Constant, Unbounded) @@ nm) in
              (* [op] is visited under the binder of [nm], so the de Bruijn
                 indices that it already contains are shifted past that
                 binder.  They are absent the first time (the body is
                 still named), but `Expr.Action` runs this visitor again
                 on elaborated sequents, whose hidden definitions are
                 already indexed: unshifted, their references were taken
                 for [nm].  Local fix: an upstream fix that takes another
                 approach replaces it. *)
              let op = self#expr nscx (app_expr (shift 1) op) in
              let mk x = { op with core = x } in
              let occurs op =
                let op' = (app_expr (scons (Opaque "%%%" |> mk) (shift 1)) op) in
                not (Eq.expr op' op)
              in
                if occurs op then begin
                    let e = Apply (Internal Builtin.Eq |> mk, [
                             Ix 1 |> mk ;
                             op
                           ]) |> mk in
                    let choose = E_t.From_hint.make_choose nm e in
                    choose.core |> mk
                    end
                else
                  app_expr (shift (-1)) op

          | _ ->
              self#expr scx op
        in
        Operator (nm, op) @@ df
    | _ ->
        super#defn scx df
end


class anon = object (self : 'self)
  inherit anon_sg as super
  method expr scx e =
    E_levels.newcache (Elab.desugar self#expr super#expr scx e)
end


let anon = new anon
