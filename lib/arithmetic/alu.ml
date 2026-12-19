open Hardcaml

let data_width = 32

module I = struct
  type 'a t =
    { operand_a : 'a [@bits data_width]
    ; operand_b : 'a [@bits data_width]
    ; operation : 'a [@bits 4]
    ; shift_amount : 'a [@bits 5]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { result : 'a [@bits data_width]
    ; zero : 'a [@bits 1]
    ; negative : 'a [@bits 1]
    ; carry : 'a [@bits 1]
    ; overflow : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

(* Operation codes: 0 ADD, 1 SUB, 2 AND, 3 OR, 4 XOR, 5 NOR,
   6 SLT, 7 SLTU, 8 SLL, 9 SRL, 10 SRA. Codes 11-15 return zero. *)
let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let a = i.operand_a and b = i.operand_b in
  let add_ext = (uresize a (data_width + 1)) +: (uresize b (data_width + 1)) in
  let not_b = ~:b in
  (* Subtraction is A + ~B + 1. Carry is one when no unsigned borrow occurs. *)
  let sub_ext =
    (uresize a (data_width + 1))
    +: (uresize not_b (data_width + 1))
    +: (one (data_width + 1))
  in
  let add_result = select add_ext (data_width - 1) 0 in
  let sub_result = select sub_ext (data_width - 1) 0 in
  let add_carry = select add_ext data_width data_width in
  let sub_carry = select sub_ext data_width data_width in
  let a_sign = msb a and b_sign = msb b in
  let add_overflow = (~:(a_sign ^: b_sign)) &: (a_sign ^: msb add_result) in
  let sub_overflow = (a_sign ^: b_sign) &: (a_sign ^: msb sub_result) in
  let signed_less = Signal.Signed.(to_signal (of_signal a <: of_signal b)) in
  let unsigned_less = Signal.Unsigned.(to_signal (of_signal a <: of_signal b)) in
  let result =
    mux i.operation
      [ add_result
      ; sub_result 
      ; a &: b
      ; a |: b
      ; a ^: b
      ; ~:(a |: b)
      ; uresize signed_less data_width
      ; uresize unsigned_less data_width
      ; log_shift sll a i.shift_amount
      ; log_shift srl a i.shift_amount
      ; log_shift sra a i.shift_amount
      ; log_shift sll b (of_int ~width:5 16)
      ; zero data_width
      ; zero data_width
      ; zero data_width
      ; zero data_width
      ; zero data_width
      ]
  in
  let no_flag = zero 1 in
  let carry =
    mux i.operation
      [ add_carry; sub_carry; no_flag; no_flag; no_flag; no_flag; no_flag; no_flag
      ; no_flag; no_flag; no_flag; no_flag; no_flag; no_flag; no_flag; no_flag
      ]
  in
  let overflow =
    mux i.operation
      [ add_overflow; sub_overflow; no_flag; no_flag; no_flag; no_flag; no_flag; no_flag
      ; no_flag; no_flag; no_flag; no_flag; no_flag; no_flag; no_flag; no_flag
      ]
  in
  { O.result
  ; zero = result ==: zero data_width
  ; negative = msb result
  ; carry
  ; overflow
  }
