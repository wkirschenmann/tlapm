(*
 * deque.ml --- Persistent functional double-ended queues
 *
 *
 * Copyright (C) 2008-2019  INRIA and Microsoft Corporation
 *)

type 'a dq

val empty : 'a dq
val size  : 'a dq -> int
val cons  : 'a -> 'a dq -> 'a dq
val snoc  : 'a dq -> 'a -> 'a dq
val front : 'a dq -> ('a * 'a dq) option
val rear  : 'a dq -> ('a dq * 'a) option
val rev   : 'a dq -> 'a dq
val null  : 'a dq -> bool
val nth   : ?backwards:bool -> 'a dq -> int -> 'a option
val first_n : 'a dq -> int -> 'a dq
val map   : (int -> 'a -> 'b) -> 'a dq -> 'b dq
val iter  : (int -> 'a -> unit) -> 'a dq -> unit

val find  : ?backwards:bool -> 'a dq -> ('a -> bool) -> (int * 'a) option

val alter : ?backwards:bool -> 'a dq -> int -> ('a -> 'a) -> 'a dq

val fold_left  : ('acc -> 'a -> 'acc) -> 'acc -> 'a dq -> 'acc
val fold_right : ('a -> 'acc -> 'acc) -> 'a dq -> 'acc -> 'acc

val append       : 'a dq -> 'a dq -> 'a dq
val append_list  : 'a dq -> 'a list -> 'a dq
val prepend_list : 'a list -> 'a dq -> 'a dq

val of_list : 'a list -> 'a dq
val to_list : 'a dq -> 'a list

val equal : ('a -> 'a -> bool) -> 'a dq -> 'a dq -> bool

(* Random-access index over deques that share their cells; see
   deque.ml.  Results equal [nth ~backwards:true] and [first_n]. *)
type 'a index
type loc = int * int
val make_index : 'a dq -> 'a index
val index_size : 'a index -> int
val index_locate : 'a index -> 'a dq -> int -> loc option
val index_extend : 'a index -> loc -> 'a dq -> 'a index
val nth_back_ix : 'a index -> loc -> 'a dq -> int -> 'a option
val first_n_ix : 'a index -> loc -> 'a dq -> int -> 'a dq
val extension : 'a dq -> 'a dq -> 'a list option

(** [extension_among bases q maxwalk]: [Some (k, xs)] when [q] extends
    [bases.(k)] by the [xs] (oldest first), sharing its cells, with
    [List.length xs <= maxwalk] and the fewest [xs]; see deque.ml. *)
val extension_among : 'a dq option array -> 'a dq -> int -> (int * 'a list) option
