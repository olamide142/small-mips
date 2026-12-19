type reg = int

type r_operation = RAdd | RAddu | RSub | RSubu | RAnd | ROr | RXor | RNor | RSlt | RSltu
type i_operation = IAddi | IAddiu | IAndi | IOri | ILw | ISw | IBeq | IBne
type j_operation = Jump | Jump_link
type shift_operation = Shift_left | Shift_right | Shift_arithmetic_right

(* Constructors preserve the operand shape of each encoding family. *)
type t =
  | R of { op : r_operation; rd : reg; rs : reg; rt : reg }
  | Shift of { op : shift_operation; rd : reg; rt : reg; amount : int }
  | Jr of { rs : reg }
  | I of { op : i_operation; rs : reg; rt : reg; immediate : int }
  | Lui of { rt : reg; immediate : int }
  | J of { op : j_operation; target : int }

let equal (a : t) (b : t) = a = b
