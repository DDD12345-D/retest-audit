///|
test "missing slots preserve diagnostics without claiming complete usage or links" {
  let root = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(root)
  let dir = root + "/"
  blind_path_test_plan(dir + "set.tsv", "a.json", "b.json")
  let cohort = load_blind_cohort(dir + "splits.tsv", dir + "set.tsv")
  let freeze = dir + "freeze.json"
  let report = dir + "report.json"
  let usage = dir + "usage.tsv"
  let links = dir + "links.tsv"
  write_blind_path_test_file(freeze, cohort.freeze + "\n")
  write_blind_path_test_file(links, "link\tusage\trequest\tmetadata\treceipt\n")
  write_blind_path_test_file(
    usage, "call_id\ttrial_id\tvariant\tstatus\tretry_of\tinput_tokens\toutput_tokens\n",
  )
  let (empty_ledger, ledger_ok) = blind_usage_report(cohort, freeze, usage)
  assert_true(empty_ledger.contains("EMPTY_USAGE_LEDGER"))
  assert_true(ledger_ok)
  for n in 0..<3 {
    if n > 0 {
      let slot = if n == 1 { "a" } else { "b" }
      write_blind_path_test_file(
        dir + slot + ".json",
        read_utf8("fixtures/blind/response-b.json"),
      )
    }
    let (saved, complete) = score_blind_cohort(cohort, freeze, None)
    write_blind_path_test_file(report, saved + "\n")
    assert_eq(complete, n == 2)
    let (text, ok) = blind_usage_report(cohort, freeze, usage, report~)
    assert_eq(ok, complete)
    assert_true(text.contains("\"unpaired\""))
    let (coverage, linked) = blind_link_coverage(
      cohort,
      freeze,
      report,
      links,
      model_declarations=true,
    )
    assert_false(linked)
    assert_eq(coverage.contains("\"not_scored\""), n < 2)
    let (_, summary_ok) = summarize_blind_cohort(cohort, freeze, report)
    assert_eq(summary_ok, complete)
  }
}

///|
test "partial cohort keeps verified attempts, paired usage and missing link counts" {
  let f = "fixtures/blind-set/"
  let cohort = load_blind_cohort(f + "splits.tsv", f + "set.tsv")
  let freeze = f + "freeze.expected.json"
  let report = f + "score.expected.json"
  let usage = f + "usage-simulated.tsv"
  let (data, complete) = blind_usage_report(cohort, freeze, usage, report~)
  assert_false(complete)
  assert_true(data.contains("\"known_total\":\"350\""))
  let root = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(root)
  let dir = root + "/"
  let request = dir + "request"
  write_blind_path_test_file(
    request,
    export_blind_request(cohort, freeze, "trial-005", "a") + "\n",
  )
  let meta = f + "simulated-attempt-meta.tsv"
  let receipt = blind_response_receipt(
    cohort,
    freeze,
    "trial-005",
    "a",
    request,
    meta,
    None,
  )
  write_blind_path_test_file(dir + "receipt.json", receipt.stringify() + "\n")
  let attempt = check_blind_attempt(
    cohort,
    freeze,
    report,
    usage,
    "sim-a3",
    request,
    meta,
    dir + "receipt.json",
    None,
  )
  assert_eq(attempt + "\n", read_utf8(f + "attempt.expected.json"))
  for (file, path) in [("usage", usage), ("meta", meta)] {
    write_blind_path_test_file(dir + file, read_utf8(path))
  }
  write_blind_path_test_file(dir + "attempt", attempt + "\n")
  let header = "link\tusage\trequest\tmetadata\treceipt\n"
  let row = "attempt\tusage\trequest\tmeta\treceipt.json\n"
  let links = dir + "links.tsv"
  write_blind_path_test_file(links, header + row)
  let (coverage, ok) = blind_link_coverage(cohort, freeze, report, links)
  assert_false(ok)
  assert_true(coverage.contains("\"linked_slots\":1"))
  assert_true(coverage.contains("\"missing_links\":1"))
  write_blind_path_test_file(links, header + row + row)
  let err = try {
    ignore(blind_link_coverage(cohort, freeze, report, links))
    abort("duplicate link accepted")
  } catch {
    InvalidAnswer(message) => message
  }
  assert_true(err.contains("line 3"))
}

///|
test "archived holdout and current seal agree and a modified seal fails" {
  let splits = "fixtures/splits.tsv"
  let f = "fixtures/holdout/trial-003/"
  let manifest = f + "answer.tsv"
  let legacy = holdout_seal(splits, manifest, receipt=f + "seal.json")
  let seal = holdout_seal(splits, manifest)
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let receipt = dir + "/seal.json"
  write_blind_path_test_file(receipt, seal)
  assert_eq(holdout_seal(splits, manifest, receipt~), legacy)
  write_blind_path_test_file(
    receipt,
    seal.replace_all(old="issues=0", new="issues=1"),
  )
  let err = try {
    ignore(holdout_seal(splits, manifest, receipt~))
    abort("modified seal accepted")
  } catch {
    InvalidAnswer(message) => message
  }
  assert_true(err.contains("does not match"))
}
