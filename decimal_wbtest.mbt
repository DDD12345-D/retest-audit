///|
test "decimal scoring agrees for TSV and raw JSON at tolerance boundaries" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  let cases = [
    ("1", "1.000000001", "mm", None),
    ("1", "1.0000000009999999999999", "mm", None),
    ("1", "1.0000000010000000000001", "mm", Some("VALUE_MISMATCH")),
    ("10000000.03", "1000000.003", "cm", None),
    ("0.001", "1E+0", "um", None),
    ("9007199254740992", "9007199254740993", "mm", Some("VALUE_MISMATCH")),
    ("-1e-9", "1e-99999999999999999999999", "mm", Some("VALUE_MISMATCH")),
    ("未测", "1e-99999999999999999999999", "mm", Some("INVENTED_MEASUREMENT")),
    ("未测", "-0", "mm", Some("UNMEASURED_AS_ZERO")),
    ("1", "null", "mm", Some("MISSING_MEASUREMENT")),
    ("未测", "null", "mm", None),
  ]
  for (expected, actual, unit, diagnostic) in cases {
    let reference = parse_table(
      header + "\tsource_line\nP\tA\t1\t\{expected}\tmm\t1",
      reference=true,
    )
    let value = if actual == "null" { "未测" } else { actual }
    let tsv = parse_table(
      header + "\nP\tA\t1\t\{value}\t\{unit}",
      reference=false,
    )
    let json = parse_json_answer(
      "{\"schema_version\":1,\"records\":[{\"part\":\"P\",\"operator\":\"A\",\"repeat\":\"1\",\"value\":\{actual},\"unit\":\"\{unit}\"}]}",
    )
    assert_eq(value_difference(reference[0], tsv[0]), diagnostic)
    assert_eq(value_difference(reference[0], json[0]), diagnostic)
    let result = evaluate("verified", reference, json)
    if actual == "9007199254740993" {
      assert_true(
        result
        .as_json()
        .stringify()
        .contains("\"actual\":{\"value\":9007199254740993"),
      )
      assert_true(result.report.contains("got=9007199254740993 mm"))
    }
  }
}

///|
test "tiny nonzero readings never count as true zero" {
  let reference = parse_table(
    "part\toperator\trepeat\tvalue\tunit\tsource_line\nP\tA\t1\t0\tmm\t1",
    reference=true,
  )
  let answer = parse_table(
    "part\toperator\trepeat\tvalue\tunit\nP\tA\t1\t1e-500\tmm",
    reference=false,
  )
  let result = evaluate("zero", reference, answer)
  assert_eq(result.score.correct_keys, 1)
  assert_eq(result.score.correct_true_zero, 0)
}
