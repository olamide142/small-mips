type t = (string, int) Hashtbl.t

exception Symbol_error of int * string

let build lines =
  let table = Hashtbl.create 32 in
  let pc = ref 0 in
  List.iter
    (fun (line : Ast.line) ->
      (match line.label with
       | None -> ()
       | Some label ->
           if Hashtbl.mem table label
           then raise (Symbol_error (line.line_number, "duplicate label " ^ label));
           Hashtbl.add table label !pc);
      match line.instruction with None -> () | Some _ -> pc := !pc + 4)
    lines;
  table

let find table line_number name =
  match Hashtbl.find_opt table name with
  | Some address -> address
  | None -> raise (Symbol_error (line_number, "unknown label " ^ name))
