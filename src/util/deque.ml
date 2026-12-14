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


(* Random-access index over deques that share their cells.

   An index holds the elements of a [front] list in an array, and the
   suffixes of [rear] lists by length: [tails.arr.(l)] is a suffix of
   length [l] of the [rear] of an indexed deque, for [l <= valid].  It
   serves every deque [q] with the same [front] list whose [rear] has,
   as a physical suffix, the indexed suffix of the same length: [snoc]
   and [append_list] add cells on top of [rear] and [first_n] drops cells
   from it, so they all keep this sharing.  Locating [q] walks only the
   cells of [q] above the shared suffix.

   The array of suffixes is shared by successive versions of an index.
   A version that extends another one writes the suffixes above [valid]
   in place when no other version has written there, so an index grows
   with the deque in linear total time; otherwise it copies the shared
   part.  A version only reads the slots up to its own [valid], which no
   version changes once written.

   Results are identical to [nth ~backwards:true] and [first_n]: the
   shared cells hold the very same elements. *)
type 'a tails = {
  mutable arr : 'a list array ;
  mutable filled : int ;     (* slots 0..filled are written *)
}

type 'a index = {
  ifront : 'a list ;         (* physically, the [front] of indexed deques *)
  iflen : int ;
  farr : 'a array ;          (* farr.(p) = List.nth ifront p *)
  tails : 'a tails ;
  valid : int ;              (* tails.arr.(l) is valid for l <= valid *)
}

(* a location of [q] in an index: [(d, len)] when the [rear] of [q] is
   [d] cells on top of the indexed suffix of length [len] *)
type loc = int * int

let make_index q =
  let arr = Array.make (q.rlen + 1) [] in
  let rec fill l cells =
    arr.(l) <- cells ;
    match cells with [] -> () | _ :: cells -> fill (l - 1) cells
  in
  fill q.rlen q.rear ;
  { ifront = q.front ; iflen = q.flen ; farr = Array.of_list q.front ;
    tails = { arr ; filled = q.rlen } ; valid = q.rlen }

let index_size ix = ix.iflen + ix.valid

let index_locate ix q maxwalk =
  if q.front != ix.ifront || q.flen <> ix.iflen then None
  else begin
    let arr = ix.tails.arr in
    let rec go d len cells =
      if len <= ix.valid && arr.(len) == cells then Some (d, len)
      else if d >= maxwalk then None
      else match cells with
        | [] -> None
        | _ :: cells -> go (d + 1) (len - 1) cells
    in
    go 0 q.rlen q.rear
  end

(* a version of [ix] that also indexes the [d] cells of [q] above the
   shared suffix, for a location [(d, len)] of [q] in [ix] *)
let index_extend ix (d, len) q =
  let t =
    if ix.tails.filled = len then ix.tails
    else begin
      (* other versions wrote above [len]: copy the shared part *)
      let arr = Array.make (max 16 (2 * (len + d) + 1)) [] in
      Array.blit ix.tails.arr 0 arr 0 (len + 1) ;
      { arr ; filled = len }
    end
  in
  let need = len + d + 1 in
  if Array.length t.arr < need then begin
    let arr = Array.make (max need (2 * Array.length t.arr)) [] in
    Array.blit t.arr 0 arr 0 (t.filled + 1) ;
    t.arr <- arr
  end ;
  let rec fill k l cells =
    if k > 0 then begin
      t.arr.(l) <- cells ;
      match cells with
      | _ :: cells -> fill (k - 1) (l - 1) cells
      | [] -> assert false
    end
  in
  fill d q.rlen q.rear ;
  t.filled <- len + d ;
  { ix with tails = t ; valid = len + d }

(* [nth_back_ix ix loc q n] = [nth ~backwards:true q n], for a location
   [loc] of [q] in [ix] *)
let nth_back_ix ix (d, _) q n =
  if n >= size q then None
  else if n < 0 then failwith "Deque.nth: internal error"
  else if n < d then Some (List.nth q.rear n)
  else begin
    let p = size q - 1 - n in           (* forward position *)
    if p < q.flen then Some ix.farr.(p)
    else match ix.tails.arr.(p - q.flen + 1) with
      | x :: _ -> Some x
      | [] -> assert false
  end

(* [first_n_ix ix loc q n] = [first_n q n], same location contract *)
let first_n_ix ix (d, len) q n =
  if n <= q.flen || n > size q then first_n q n
  else begin
    let r = n - q.flen in               (* rear cells kept *)
    if r <= len then
      { front = q.front ; flen = q.flen ; rear = ix.tails.arr.(r) ; rlen = r }
    else first_n q n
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
