let strip_comment line =
  match String.index_opt line '#' with
  | None -> line
  | Some index -> String.sub line 0 index

let trim = String.trim

let is_label_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '.' | '$' -> true
  | _ -> false

let split_label line =
  let line = strip_comment line |> trim in
  match String.index_opt line ':' with
  | None -> None, line
  | Some index ->
      let label = String.sub line 0 index |> trim in
      if label = "" || not (String.for_all is_label_char label)
      then invalid_arg ("invalid label: " ^ label);
      let rest = String.sub line (index + 1) (String.length line - index - 1) |> trim in
      Some label, rest

let tokens line =
  let line =
    String.map
      (function ',' | '(' | ')' | '\t' -> ' ' | c -> c)
      line
  in
  String.split_on_char ' ' line |> List.filter (fun token -> token <> "")
