///|
test "identical normalized value bag still reveals ownership and round errors" {
  let dir = "fixtures/challenge/trial-004"
  let reference = @ledger.parse_table(
    read_utf8(dir + "/reference.tsv"),
    reference=true,
  )
  let answer = @ledger.parse_table(
    read_utf8(dir + "/candidate.tsv"),
    reference=false,
  )
  let expected_values = reference.map(fn(row) { row.mm.unwrap() })
  let actual_values = answer.map(fn(row) { row.mm.unwrap() })
  expected_values.sort()
  actual_values.sort()
  assert_eq(expected_values, actual_values)
  let result = @ledger.evaluate(
    read_utf8(dir + "/source.txt"),
    reference,
    answer,
  )
  assert_eq(result.score.correct_keys, 4)
  assert_eq(result.score.issue_count, 4)
  assert_eq(result.score.unit_equivalent, 4)
  assert_eq(result.report + "\n", read_utf8(dir + "/expected.txt"))
  assert_true(result.interaction is None)
}
