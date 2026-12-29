///|
test "an accepted difference is distinct from an exact unit conversion" {
  let columns = "part\toperator\trepeat\tvalue\tunit"
  let reference = parse_table(
    columns + "\tsource_line\nP1\tA\t1\t12\tmm\t1",
    reference=true,
  )
  for
    (reading, expected, exact) in [
      ("1.2", 1, 1),
      ("1.1999999999", 1, 0),
      ("1.2000000001", 1, 0),
      ("1.1999999998", 0, 0),
      ("1.2000000002", 0, 0),
    ] {
    let tsv = parse_table(
      columns + "\nP1\tA\t1\t\{reading}\tcm",
      reference=false,
    )
    let json = parse_json_answer(
      "{\"schema_version\":1,\"records\":[{\"part\":\"P1\",\"operator\":\"A\",\"repeat\":\"1\",\"value\":\{reading},\"unit\":\"cm\"}]}",
    )
    for answer in [tsv, json] {
      let result = evaluate("12 mm", reference, answer)
      assert_eq(result.score.correct_keys, expected)
      assert_eq(result.score.unit_equivalent, exact)
      assert_eq(result.score.issue_count, 1 - expected)
      assert_eq(result.report.contains("VALUE_MISMATCH"), expected == 0)
    }
  }
}

///|
test "decimal scoring agrees for TSV and raw JSON at tolerance boundaries" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  let cases = [
    ("1", "1.000000001", "mm", None),
    ("1", "1.0000000009999999999999", "mm", None),
    ("1", "1.0000000010000000000001", "mm", Some("VALUE_MISMATCH")),
    ("1.5e-9", "1.5e-10", "mm", Some("VALUE_MISMATCH")),
    ("1.5e-10", "1.5e-9", "mm", Some("VALUE_MISMATCH")),
    ("1.11e-9", "2e-10", "mm", None),
    ("2e-10", "1.11e-9", "mm", None),
    ("-1.5e-9", "-1.5e-7", "um", Some("VALUE_MISMATCH")),
    ("-1.11e-9", "-2e-11", "cm", None),
    ("1.1500e-9", "1.5e-10", "mm", None),
    ("1.15000000000000000001e-9", "1.5e-10", "mm", Some("VALUE_MISMATCH")),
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
test "decimal tolerance matches integer distances at a scale of 1e-12 mm" {
  // One tick is 1e-12 mm, so a distance of exactly 1000 ticks still scores.
  let ticks = [
    -1500, -1110, -1000, -200, -150, -1, 0, 1, 150, 200, 1000, 1110, 1500,
  ]
  for x in ticks {
    let a = parse_decimal_reading("\{x}e-12")
    for y in ticks {
      let b = parse_decimal_reading("\{y}e-12")
      assert_eq(exceeds_mm_tolerance(a, b), (x - y).abs() > 1000)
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
