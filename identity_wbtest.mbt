///|
test "keyed identities normalize exact signed decimal mm but never use tolerance" {
  let header = "part\toperator\trepeat\tvalue\tunit\np\tq\t01\t"
  for
    (left, right, equal) in [
      ("+1.200\tcm", "12e0\tmm", true),
      ("-0.003\tmm", "-3\tum", true),
      ("-0.000\tcm", "0\tum", true),
      ("未测\tmm", "未测\tcm", true),
      ("未测\tmm", "0\tmm", false),
      ("5e-324\tmm", "5e-321\tum", true),
      ("1e-999\tcm", "0\tmm", false),
      ("9007199254740992\tmm", "9007199254740993\tmm", false),
      ("1.20000000000000001\tcm", "12\tmm", false),
    ] {
    let a = parse_table(header + left, reference=false)[0]
    let b = parse_table(header + right, reference=false)[0]
    assert_eq(a.exact_identity() == b.exact_identity(), equal)
  }
}
