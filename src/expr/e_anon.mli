(*
 * expr/anon.mli --- expressions (anonymization)
 *
 *
 * Copyright (C) 2008-2010  INRIA and Microsoft Corporation
 *)

open E_t

val hyp_is_named: string -> hyp -> bool

(** [find_named cx name] = [Deque.find ~backwards:true cx (hyp_is_named name)] *)
val find_named: hyp Deque.dq -> string -> (int * hyp) option

(** [mem_named cx name] = [Deque.find cx (hyp_is_named name) <> None] *)
val mem_named: hyp Deque.dq -> string -> bool

class anon: [string list] E_visit.map

val anon: anon
