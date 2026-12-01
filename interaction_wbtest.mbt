///|
test "interaction requires a complete design with the same valid repeat IDs" {
  let text = "part\toperator\trepeat\tvalue\tunit\n1\tA\t1\t9\tmm\n1\tA\t2\t11\tmm\n1\tB\t1\t11\tmm\n1\tB\t2\t13\tmm\n2\tA\t1\t21\tmm\n2\tA\t2\t23\tmm\n2\tB\t1\t15\tmm\n2\tB\t2\t17\tmm\n"
  let rows = parse_table(text, reference=false)
  assert_eq(interaction_ms(rows), Some(32.0))
  for
    tail in [
      "", "2\tB\t2\t未测\tmm\n", "2\tB\t3\t17\tmm\n", "2\tB\t1\t17\tmm\n",
    ] {
    let revised = text.replace_all(old="2\tB\t2\t17\tmm\n", new=tail)
    assert_true(interaction_ms(parse_table(revised, reference=false)) is None)
  }
}

///|
test "invalid units and nonfinite readings are rejected" {
  let header = "part\toperator\trepeat\tvalue\tunit\n"
  for row in ["1\tA\t1\t1\tkg", "1\tA\t1\tnan\tmm"] {
    let result = Ok(parse_table(header + row, reference=false)) catch {
      error => Err(error)
    }
    assert_true(result is Err(_))
  }
}
