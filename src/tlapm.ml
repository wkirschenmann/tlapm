let main fs =
    Tlapm_lib.main fs;

exception Stacktrace;;

(* A larger minor heap than the default 256k words lets more of the
   short-lived data die before it is copied to the major heap, which
   lowers the work of the major GC.  The value is 24M words, 192 MB on a
   64-bit machine.  A size set with OCAMLRUNPARAM (or CAMLRUNPARAM) has
   precedence. *)
let minor_heap_words = 24 * 1024 * 1024

let set_minor_heap () =
  let sets_minor_heap var = match Sys.getenv_opt var with
    | None -> false
    | Some v ->
        List.exists
          (fun f -> String.length f >= 2 && String.sub f 0 2 = "s=")
          (String.split_on_char ',' v)
  in
  if not (sets_minor_heap "OCAMLRUNPARAM" || sets_minor_heap "CAMLRUNPARAM")
  then Gc.set { (Gc.get ()) with Gc.minor_heap_size = minor_heap_words }

let () =
  set_minor_heap ();
  Sys.set_signal
    Sys.sigusr1
    (Sys.Signal_handle (fun _ -> raise Stacktrace));
  Tlapm_lib.init ();
