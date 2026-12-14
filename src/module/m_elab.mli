(*
 * module/m_elab.mli --- module elaboration
 *
 *
 * Copyright (C) 2008-2010  INRIA and Microsoft Corporation
 *)
open Deque
open Expr.T
open Expr.Visit

open M_t


val normalize:
    modctx -> Expr.T.ctx -> mule ->
        modctx * mule * summary

val with_sharing: (unit -> 'a) -> 'a
(** [with_sharing f] runs [f] with the elaboration of common unit
    prefixes shared between the modules it elaborates, then releases what
    was recorded for that sharing, also when [f] raises. *)
