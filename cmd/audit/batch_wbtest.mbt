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
