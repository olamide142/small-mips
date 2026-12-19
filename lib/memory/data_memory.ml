open Hardcaml

module type Configuration = sig
  val word_count : int
end

(* A small register-based RAM model: reads are combinational, writes occur on
   the active clock edge. This suits the initial single-cycle CPU model. *)
module Make (Config : Configuration) = struct
  let word_count = Config.word_count

  let () =
    if word_count <= 0 then invalid_arg "Data_memory.Make requires word_count > 0"

  let address_width = Signal.address_bits_for word_count

  module I = struct
    type 'a t =
      { clock : 'a [@bits 1]
      ; reset : 'a [@bits 1]
      ; address : 'a [@bits 32]
      ; write_data : 'a [@bits 32]
      ; write_enable : 'a [@bits 1]
      ; read_enable : 'a [@bits 1]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { read_data : 'a [@bits 32]
      ; misaligned : 'a [@bits 1]
      ; out_of_range : 'a [@bits 1]
      ; fault : 'a [@bits 1]
      }
    [@@deriving hardcaml]
  end

  let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    let open Signal in
    let byte_offset = select i.address 1 0 in
    let full_word_index = select i.address 31 2 in
    let word_index = select i.address (address_width + 1) 2 in
    let misaligned = byte_offset <>: zero 2 in
    let in_range =
      List.init word_count (fun index ->
        full_word_index ==: of_int ~width:30 index)
      |> List.fold_left ( |: ) gnd
    in
    let out_of_range = ~:in_range in
    let valid_address = in_range &: ~:misaligned in
    let spec = Reg_spec.create ~clock:i.clock ~clear:i.reset () in
    let words =
      List.init word_count (fun index ->
        let selected = full_word_index ==: of_int ~width:30 index in
        let write_word = i.write_enable &: valid_address &: selected in
        reg spec ~enable:write_word i.write_data)
    in
    let padded_words =
      words @ List.init ((1 lsl address_width) - word_count) (fun _ -> zero 32)
    in
    let selected_word = mux word_index padded_words in
    let valid_read = i.read_enable &: valid_address in
    let read_data = mux2 valid_read selected_word (zero 32) in
    let access_requested = i.read_enable |: i.write_enable in
    let fault = access_requested &: (misaligned |: out_of_range) in
    { O.read_data; misaligned; out_of_range; fault }
end
