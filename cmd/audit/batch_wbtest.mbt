///|
test "batch manifest paths and weighted totals match the reference report" {
  let trials = load_batch("fixtures/batch.tsv")
  assert_eq(trials.map(fn(t) { t.id }), ["trial-001", "trial-002"])
  let report = @ledger.compare_batch(trials)
  assert_eq(
    report + "\n",
    read_utf8("fixtures/batch.expected.txt").replace_all(old="\r\n", new="\n"),
  )
  assert_true(
    report.contains(
      "SCORE A correct=5/12 issues=8 bad_keys=8 bad_reference_keys=7 extra_keys=1",
    ),
  )
  assert_true(report.contains("SCORE B correct=12/12"))
}

///|
test "batch JSON preserves expected scores and structured evidence" {
  let json = @ledger.compare_batch_json(load_batch("fixtures/batch.tsv"))
  assert_eq(
    json.stringify() + "\n",
    read_utf8("fixtures/batch.expected.json").replace_all(old="\r\n", new="\n"),
  )
  let first = @ledger.evaluate(
    read_utf8("fixtures/main.txt"),
    @ledger.parse_table(
      read_utf8("fixtures/main-reference.tsv"),
      reference=true,
    ),
    @ledger.parse_table(read_utf8("fixtures/swapped.tsv"), reference=false),
  )
  assert_eq(first.findings.length(), 4)
  assert_eq(first.findings[0].code, "VALUE_MISMATCH")
  assert_eq(first.findings[0].expected.unwrap().source_line, 8)
  assert_eq(first.findings[0].actual.unwrap().value, Some(15.0))
}

///|
test "preflight accumulates multiple manifest lines and independent input problems" {
  let message = try {
    ignore(load_batch("fixtures/batch-invalid.tsv"))
    abort("invalid manifest unexpectedly passed")
  } catch {
    BadManifest(message) => message
  }
  assert_eq(message + "\n", read_utf8("fixtures/batch-invalid.expected.txt"))
}

///|
test "mixed format batch scores raw JSON without losing duplicate records" {
  let trials = load_batch("fixtures/batch-formats.tsv")
  let second = trials[1]
  let score = @ledger.evaluate(second.source, second.reference, second.first)
  assert_eq(second.first.length(), 4)
  assert_eq(score.score.correct_keys, 1)
  assert_eq(score.score.reference_keys, 4)
  assert_eq(score.findings.map(fn(finding) { finding.code }), [
    "DUPLICATE_KEY", "MISSING_ROW", "UNMEASURED_AS_ZERO",
  ])
  let result = @ledger.compare_batch_json(trials).stringify()
  assert_true(result.contains("\"delta_correct\":7"))
  assert_true(result.contains("\"correct_keys\":12"))
}
