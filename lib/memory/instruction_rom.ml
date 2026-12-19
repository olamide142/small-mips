open Hardcaml

module type Contents = sig
  val words : int32 list
end

module Make (Contents : Contents) = struct
  let word_count = List.length Contents.words

  let () =
    if word_count = 0 then invalid_arg "Instruction_rom.Make requires at least one word"

  let index_width = Signal.address_bits_for word_count

  module I = struct
    type 'a t = { address : 'a [@bits 32] } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { instruction : 'a [@bits 32]
      ; misaligned : 'a [@bits 1]
      ; out_of_range : 'a [@bits 1]
      }
    [@@deriving hardcaml]
  end

  let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    let open Signal in
    let byte_offset = select i.address 1 0 in
    let word_index = select i.address (index_width + 1) 2 in
    let full_word_index = select i.address 31 2 in
    let misaligned = byte_offset <>: zero 2 in
    let in_range =
      List.init word_count (fun index ->
        full_word_index ==: of_int ~width:30 index)
      |> List.fold_left ( |: ) gnd
    in
    let out_of_range = ~:in_range in
    let choices = List.map (of_int32 ~width:32) Contents.words in
    let choices = if List.length choices = 1 then choices @ [ zero 32 ] else choices in
    let selected_word = mux word_index choices in
    let address_valid = in_range &: ~:misaligned in
    { O.instruction = mux2 address_valid selected_word (zero 32)
    ; misaligned
    ; out_of_range
    }
end
