(* Generic contexts.

Copyright (C) 2008-2010  INRIA and Microsoft Corporation
*)
open Ext


type ident = { rep : string ; salt : int }

let string_of_ident id = match id.salt with
  | 0 -> id.rep
  | _ -> id.rep ^ "_"^ string_of_int id.salt

module M = Map.Make (String)

(* [salts] maps every printed identifier to 0, and the name of an
   identifier printed with a salt to the last salt given to that name. *)
type 'a ctx = {
  linrep : (ident * 'a option) list ;
  salts  : int M.t ;
  length : int ;
  try_print_src : bool
}

let dot = { linrep = [] ;
            salts  = M.empty ;
            length = 0 ;
            try_print_src = false}

let length cx = cx.length

let maybe_adj cx v a =
  let last = ref None in
  let salts =
    M.update v (function None -> Some 0 | s -> last := s; s) cx.salts in
  let (id, salts) = match !last with
    | None -> ({ salt = 0 ; rep = v }, salts)
    | Some salt ->
        let rec find_id salt =
          let id = { salt ; rep = v } in
          if M.mem (string_of_ident id) cx.salts then find_id (salt + 1)
          else id in
        let id = find_id (salt + 1) in
        (id, M.add (string_of_ident id) 0 (M.add v id.salt cx.salts))
  in
  { cx with
    linrep = (id, a) :: cx.linrep ;
    salts ;
    length = cx.length + 1}

let adj cx v a = maybe_adj cx v (Some a)

(* an entry without a name, that nothing prints *)
let bump cx =
  { cx with
    linrep = ({ rep = "" ; salt = 0 }, None) :: cx.linrep ;
    length = cx.length + 1}

let push cx v = adj cx v (length cx)

let to_list cx =
  let rec transfer l = function
    | [] -> l
    | (_, Some x) :: xs -> transfer (x :: l) xs
    | _ -> invalid_arg "to_list"
  in transfer [] cx.linrep

open Format

let index cx n = List.nth cx.linrep (n - 1)

let top cx = match cx.linrep with
  | [] -> failwith "Ctx.top"
  | (id, dat) :: _ -> (id, dat)

let front cx = fst (top cx)

let using cx v a fn =
  let cx = adj cx v a in
  let v = fst (top cx) in
    fn cx v

let pp_print_ident ff id =
  Format.fprintf ff "%s.%d" id.rep id.salt
  (* pp_print_string ff (string_of_ident id) *)

let with_try_print_src cx = { cx with try_print_src = true }
let try_print_src {try_print_src; _} = try_print_src

let pp_print_ctx fmt ff cx =
  let rec pp ff = function
    | [] -> ()
    | [u, None] ->
        fprintf ff "%a"
          pp_print_ident u
    | [u, Some a] ->
        fprintf ff "%a::%a"
          pp_print_ident u fmt a
    | (u, None) :: cx ->
        fprintf ff "%a,@ %a"
          pp cx pp_print_ident u
    | (u, Some a) :: cx ->
        fprintf ff "%a,@ %a::%a"
          pp cx pp_print_ident u fmt a
  in fprintf ff "@[<b0>%a@]" pp cx.linrep

type 'a t = 'a ctx
