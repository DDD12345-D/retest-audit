///|
test "raw JSON scores match existing diagnostics without a normalized table" {
  for
    (name, source) in [
      ("swapped", "main"),
      ("missing", "incomplete"),
      ("converted", "main"),
    ] {
    let expected = read_utf8("fixtures/\{name}.expected.txt")
    let reference = @ledger.parse_table(
      read_utf8("fixtures/\{source}-reference.tsv"),
      reference=true,
    )
    let candidate = @ledger.parse_json_answer(
      read_utf8("fixtures/raw-json/\{name}.json"),
    )
    assert_eq(
      @ledger.compare(read_utf8("fixtures/\{source}.txt"), reference, candidate) +
      "\n",
      expected,
    )
  }
  let reference = @ledger.parse_table(
    read_utf8("fixtures/incomplete-reference.tsv"),
    reference=true,
  )
  let candidate = @ledger.parse_json_answer(
    read_utf8("fixtures/raw-json/explicit-unmeasured.json"),
  )
  let score = @ledger.evaluate(
      read_utf8("fixtures/incomplete.txt"),
      reference,
      candidate,
    ).score
  assert_eq(score.correct_keys, 4)
  assert_eq(score.correct_unmeasured, 1)
}
