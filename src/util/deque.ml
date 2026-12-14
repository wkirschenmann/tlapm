(*
 * deque.ml --- Persistent functional double-ended queues
 *
 *
 * Copyright (C) 2008-2019  INRIA and Microsoft Corporation
 *)

open Ext

type 'a dq = { front : 'a list ; flen : int ;
               rear : 'a list  ; rlen : int }

let empty = { front = [ ] ; flen = 0 ;
              rear  = [ ] ; rlen = 0 }

let size q =
  q.flen + q.rlen

let cons x q =
  { q with front = x :: q.front ; flen = q.flen + 1 }

let snoc q x =
  { q with rear = x :: q.rear ; rlen = q.rlen + 1 }

let front q =
  match q.front with
    | h :: front -> Some (h, { q with front = front ; flen = q.flen - 1 })
    | _ ->
        match q.rear with
          | [] -> None
          | _ ->
              let front = List.rev q.rear in
              Some (List.hd front, { front = List.tl front ;
                                     flen = q.rlen - 1 ;
                                     rear = [] ;
                                     rlen = 0 })

let rear q =
  match q.rear with
    | t :: rear -> Some ({ q with rear = rear ; rlen = q.rlen - 1 }, t)
    | _ ->
        match q.front with
          | [] -> None
          | _ ->
              let rear = List.rev q.front in
              Some ({ front = [] ; flen = 0 ;
                      rear = List.tl rear ; rlen = q.flen - 1 },
                    List.hd rear)

let rev q = { front = q.rear ; flen = q.rlen ;
              rear = q.front ; rlen = q.flen }

let of_list l = { front = l ; flen = List.length l ;
                  rear = [] ; rlen = 0 }

let null q = size q = 0

let append_rl q r =
  let rec spin rear = function
    | [] -> r.rear @ rear
    | x :: rfront ->
        spin (x :: rear) rfront
  in { q with
         rlen = q.rlen + size r ;
         rear = spin q.rear r.front }

let append_lr q r =
  let rec spin front = function
    | [] -> q.front @ front
    | x :: qrear ->
        spin (x :: front) qrear
  in { r with
         flen = r.flen + size q ;
         front = spin r.front q.rear }

let append q r =
  if size q > size r then
    append_rl q r
  else
    append_lr q r

let append_list q l =
  let n = List.length l in
  let rec spin rear = function
    | [] -> rear
    | x :: l -> spin (x :: rear) l
  in { q with
         rear = spin q.rear l ;
         rlen = q.rlen + n }

let prepend_list l q =
  let n = List.length l in
  { q with
      front = l @ q.front ;
      flen = q.flen + n }

let nth ?(backwards=false) q n =
  (* Return item `n` from `q`.

  Define `m == (size q) - 1`.

  Indexing starts from 0, thus `q` contains
  elements indexed with:

    0, 1, ..., m

  If `backwards=true`, then count from the end,
  so the indexing becomes:

    m, m - 1, ..., 0

  Direct list indexing: forward positions [0, flen) live in `front` in
  order; forward position p >= flen lives in `rear` (which is stored
  reversed) at index (size - 1 - p).  This allocates nothing, unlike
  popping with `front` which reverses the whole rear on first use.
  Exception behavior matches the previous popping implementation:
  n >= size gives None, negative n gives Failure. *)
  if n >= size q then None
  else if n < 0 then failwith "Deque.nth: internal error"
  else
    let n = if backwards then size q - 1 - n else n in
    if n < q.flen then Some (List.nth q.front n)
    else Some (List.nth q.rear (size q - 1 - n))

let first_n q n =
    (* Return the first `n` elements of the queue `q`. *)
    if (n < 0) then
        failwith (Printf.sprintf "Deque.first_n:  n = %d < 0" n);
    if (n > (size q)) then
        failwith (Printf.sprintf "Deque.first_n:  n = %d > size q = %d" n (size q));
    (* Share structure instead of popping every element (which reversed
       the whole rear into fresh cells and re-consed the result):
       - n <= flen: copy the first n cells of `front`;
       - n > flen: keep `front` as-is and share the suffix of `rear`
         (dropping its first size-n cells, which hold the forward tail
         in reverse), allocating nothing beyond the record. *)
    let rec take k l =
        if k = 0 then []
        else match l with
            | x :: l -> x :: take (k - 1) l
            | [] -> assert false
    in
    let rec drop k l =
        if k = 0 then l
        else match l with
            | _ :: l -> drop (k - 1) l
            | [] -> assert false
    in
    if n <= q.flen then
        { front = take n q.front ; flen = n ; rear = [] ; rlen = 0 }
    else
        { front = q.front ; flen = q.flen ;
          rear = drop (size q - n) q.rear ; rlen = n - q.flen }


let map f q =
  let rec go n q r = match front q with
    | None -> r
    | Some (x, q) ->
        go (n + 1) q (snoc r (f n x))
  in
  go 0 q empty

let iter f q =
  let rec go n q = match front q with
    | None -> ()
    | Some (x, q) ->
        f n x ;
        go (n + 1) q
  in
  go 0 q

let rec fold_left fn acc q = match front q with
  | None -> acc
  | Some (f, q) -> fold_left fn (fn acc f) q

let rec fold_right fn q acc = match rear q with
  | None -> acc
  | Some (q, r) -> fold_right fn q (fn r acc)

let to_list q =
  let rec go l q = match rear q with
    | None -> l
    | Some (q, x) ->
        go (x :: l) q
  in
  go [] q

let find ?(backwards=false) q test =
  let rec spin k f r = match f with
    | [] -> begin match r with
        | [] -> None
        | _ -> spin k (List.rev r) []
      end
    | x :: f ->
        if test x then Some (k, x)
        else spin (k + 1) f r
  in
  if backwards then
    spin 0 q.rear q.front
  else
    spin 0 q.front q.rear

let alter ?(backwards=false) q n alt_fn =
  let n = if backwards then size q - n - 1 else n in
  let newq = ref empty in
  let rec spin k q = match front q with
    | None -> invalid_arg "alter"
    | Some (x, q) ->
        if k = n then
          append !newq (cons (alt_fn x) q)
        else begin
          newq := snoc !newq x ;
          spin (k + 1) q
        end
  in
  spin 0 q

(* Compare deques `q1` and `q2`, using `cmp` to compare their elements. *)
let equal cmp q1 q2 =
  q1 == q2 ||
  let rec diff l1 l2 =
    match l1, l2 with
    | _ when l1 == l2 -> Some []
    | x1 :: ll1, x2 :: ll2 when cmp x1 x2 -> diff ll1 ll2
    | [], _ -> Some l2
    | _, [] -> Some l1
    | _ -> None
  in
  q1.flen + q1.rlen = q2.flen + q2.rlen && begin
    let f = diff q1.front q2.front in
    let r = diff q1.rear q2.rear in
    match f, r with
    | Some lf, Some lr -> List.for_all2 cmp lf (List.rev lr)
    | _, _ -> false
  end


(* Random-access index over a (large) deque [ib], also valid for every
   deque that extends [ib] by sharing its cells physically: same [front]
   list, and a [rear] list that ends with a tail of [ib]'s [rear] (what
   [snoc] and [first_n] produce).  For such a deque, an element or prefix
   at distance [d] from the end is found by walking only the cells not
   shared with [ib], then reading an array, instead of walking [d] list
   cells.  Results are identical to [nth ~backwards:true] and [first_n]:
   the shared cells hold the very same elements. *)
type 'a index = {
  ib : 'a dq ;
  ifront : 'a array ;        (* ifront.(p) = List.nth ib.front p *)
  irear : 'a array ;         (* irear.(j) = List.nth ib.rear j *)
  itails : 'a list array ;   (* itails.(j) = drop j ib.rear, j = 0..rlen *)
}

let make_index q =
  let irear = Array.of_list q.rear in
  let itails = Array.make (q.rlen + 1) [] in
  let rec fill j l =
    itails.(j) <- l ;
    match l with [] -> () | _ :: l -> fill (j + 1) l
  in
  fill 0 q.rear ;
  { ib = q ; ifront = Array.of_list q.front ; irear ; itails }

let index_base ix = ix.ib

(* [Some (m, j)] when the [rear] of [q], after its first [m] cells, is
   physically [ix.itails.(j)] (so [q] = [ix.ib] restricted, then extended
   by those [m] cells), with [m <= maxwalk]. *)
let index_locate ix q maxwalk =
  if q.front != ix.ib.front || q.flen <> ix.ib.flen then None
  else begin
    let rec go m l =
      if m > maxwalk then None
      else begin
        let j = ix.ib.rlen - (q.rlen - m) in
        if j >= 0 && j <= ix.ib.rlen && l == ix.itails.(j) then Some (m, j)
        else match l with
          | [] -> None
          | _ :: l -> go (m + 1) l
      end
    in
    go 0 q.rear
  end

(* [nth_back_ix ix (m, j) q n] = [nth ~backwards:true q n], for a
   location [(m, j)] returned by [index_locate ix q _]. *)
let nth_back_ix ix (m, j) q n =
  if n >= size q then None
  else if n < 0 then failwith "Deque.nth: internal error"
  else if n < m then Some (List.nth q.rear n)
  else begin
    let k = j + (n - m) in
    if k < ix.ib.rlen then Some ix.irear.(k)
    else
      (* in [front]: backwards distance from the end of [front] *)
      Some ix.ifront.(q.flen - 1 - (k - ix.ib.rlen))
  end

(* [first_n_ix ix (m, j) q n] = [first_n q n], same location contract. *)
let first_n_ix ix (m, j) q n =
  if n <= q.flen || n > size q then first_n q n
  else begin
    let d = size q - n in   (* rear cells to drop *)
    let rear =
      if d <= m then begin
        let rec drop k l = if k = 0 then l else match l with
          | _ :: l -> drop (k - 1) l | [] -> assert false in
        drop d q.rear
      end else ix.itails.(j + (d - m))
    in
    { front = q.front ; flen = q.flen ; rear ; rlen = n - q.flen }
  end

(* [extension base q] = [Some xs] (oldest first) when [q] is [base]
   followed by [xs] and shares all of [base]'s cells (same [front] list,
   [base]'s [rear] as a physical tail of [q]'s), [None] otherwise. *)
let extension base q =
  if q.front != base.front || q.flen <> base.flen then None
  else begin
    let m = q.rlen - base.rlen in
    if m < 0 then None
    else begin
      let rec split k l acc =
        if k = 0 then (if l == base.rear then Some acc else None)
        else match l with
          | x :: l -> split (k - 1) l (x :: acc)
          | [] -> None
      in
      split m q.rear []
    end
  end

(* [extension_among bases q maxwalk] = [Some (k, xs)] when [q] is
   [bases.(k)] followed by [xs] (oldest first), as for [extension], with
   at most [maxwalk] cells in [xs]; the base with the fewest such cells
   is chosen.  [None] otherwise.  [q]'s [rear] is walked once, and each
   cell is compared with the [rear] of every base. *)
let extension_among bases q maxwalk =
  let nb = Array.length bases in
  let rec at k l =
    if k = nb then -1
    else match bases.(k) with
      | Some b when b.rear == l && b.front == q.front && b.flen = q.flen
                    && b.rlen <= q.rlen -> k
      | _ -> at (k + 1) l
  in
  let rec go m l acc =
    let k = at 0 l in
    if k >= 0 then Some (k, acc)
    else if m >= maxwalk then None
    else match l with
      | x :: l -> go (m + 1) l (x :: acc)
      | [] -> None
  in
  go 0 q.rear []
