///|
test "key accuracy separates finding count, extra keys and missing values" {
  let prefix = "part\toperator\trepeat\tvalue\tunit"
  let reference = parse_table(
    prefix +
    "\tsource_line\nP\tA\t1\t0\tmm\t1\nP\tA\t2\t未测\tmm\t2\nP\tA\t3\t4\tmm\t3\nP\tA\t4\t5\tmm\t4\nP\tA\t5\t未测\tmm\t5\nP\tA\t6\t0\tmm\t6\nP\tA\t7\t未测\tmm\t7\n",
    reference=true,
  )
  let source = "true zero\nunmeasured\nmissing\nduplicate\nunmeasured\ntrue zero\nunmeasured"
  let answer = parse_table(
    prefix +
    "\nP\tA\t1\t未测\tmm\nP\tA\t2\t0\tmm\nP\tA\t4\t5\tmm\nP\tA\t4\t5\tmm\nP\tA\t5\t未测\tmm\nP\tA\t6\t0\tcm\nP\tA\t7\t1\tmm\nP\tA\t8\t2\tmm\nP\tA\t8\t3\tmm\n",
    reference=false,
  )
  let checked = evaluate(source, reference, answer)
  assert_eq(checked.score.reference_keys, 7)
  assert_eq(checked.score.correct_keys, 2)
  assert_eq(checked.score.issue_count, 7)
  assert_eq(checked.bad_keys, [
    "P/A/1", "P/A/2", "P/A/3", "P/A/4", "P/A/7", "P/A/8",
  ])
  assert_eq(checked.score.bad_reference_keys, 5)
  assert_eq(checked.score.extra_keys, 1)
  assert_eq(checked.score.correct_true_zero, 1)
  assert_eq(checked.score.correct_unmeasured, 1)
  assert_eq(checked.score.unit_equivalent, 1)
  assert_true(checked.report.contains("MISSING_MEASUREMENT P/A/1"))
  assert_true(checked.report.contains("UNMEASURED_AS_ZERO P/A/2"))
  assert_true(checked.report.contains("INVENTED_MEASUREMENT P/A/7"))
  let worse = compare_versions(source, reference, reference, answer)
  assert_true(worse.contains("EXTRA_ADDED P/A/8"))
  assert_false(worse.contains("REGRESSED P/A/8"))
  let better = compare_versions(source, reference, answer, reference)
  assert_true(better.contains("EXTRA_REMOVED P/A/8"))
  assert_false(better.contains("FIXED P/A/8"))
  assert_true(better.contains("FIXED P/A/1"))
}
