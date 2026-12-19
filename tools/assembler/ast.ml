type operand =
  | Register of int
  | Number of int
  | Symbol of string
  | Memory of { base : int; offset : int }

type instruction =
  { mnemonic : string
  ; operands : operand list
  ; line_number : int
  }

type line =
  { label : string option
  ; instruction : instruction option
  ; line_number : int
  }
