///|
/// Bind each test link to the exact ledger bytes used to create it. Both
/// attempts pass in isolation, including when their shared facts disagree.
fn snapshot_link(
  dir : String,
  cohort : BlindCohort,
  variant : String,
  id : String,
  data : String,
) -> String raise AnswerError {
  let frozen = "fixtures/blind-set/freeze.expected.json"
  let scored = "fixtures/blind-set/score.expected.json"
  let prefix = dir + variant
  write_blind_path_test_file(prefix + ".tsv", data)
  write_blind_path_test_file(
    prefix + ".request",
    export_blind_request(cohort, frozen, "trial-005", variant) + "\n",
  )
  write_blind_path_test_file(
    prefix + ".meta",
    "provider\tmodel\tmodel_version\tcall_id\nmanual\tlocal\tnot_applicable\t\{id}\n",
  )
  let receipt = blind_response_receipt(
    cohort,
    frozen,
    "trial-005",
    variant,
    prefix + ".request",
    prefix + ".meta",
    None,
  )
  write_blind_path_test_file(prefix + ".receipt", receipt.stringify() + "\n")
  let result = check_blind_attempt(
    cohort,
    frozen,
    scored,
    prefix + ".tsv",
    id,
    prefix + ".request",
    prefix + ".meta",
    prefix + ".receipt",
    None,
  )
  write_blind_path_test_file(prefix + ".link", result + "\n")
  "\{variant}.link\t\{variant}.tsv\t\{variant}.request\t\{variant}.meta\t\{variant}.receipt\n"
}

///|
test "link coverage rejects inconsistent snapshots even when each receipt replays" {
  let root = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(root)
  let dir = root + "/"
  let f = "fixtures/blind-set/"
  let cohort = load_blind_cohort(f + "splits.tsv", f + "set.tsv")
  let usage = "call_id\ttrial_id\tvariant\tstatus\tretry_of\tinput_tokens\toutput_tokens\n"
  let a = "x\ttrial-005\ta\tsuccess\t\t45\tunknown\n"
  let b = "y\ttrial-005\tb\tsuccess\t\t0\t19\n"
  let link_a = snapshot_link(dir, cohort, "a", "x", usage + a)
  let header = "link\tusage\trequest\tmetadata\treceipt\n"
  let list = dir + "links.tsv"
  for
    (row, conflict) in [
      ("", false),
      (a, false),
      ("x\ttrial-005\ta\tsuccess\t\t045\t20\n", false),
      ("x\ttrial-005\ta\tfailure\t\t45\tunknown\n", true),
      ("x\ttrial-005\ta\tsuccess\t\t46\tunknown\n", true),
    ] {
    let link_b = snapshot_link(dir, cohort, "b", "y", usage + row + b)
    for pair in [link_a + link_b, link_b + link_a] {
      write_blind_path_test_file(list, header + pair)
      let diagnostic = try {
        let (_, complete) = blind_link_coverage(
          cohort,
          f + "freeze.expected.json",
          f + "score.expected.json",
          list,
        )
        // The fixture has another unscored trial.
        assert_false(complete)
        ""
      } catch {
        InvalidAnswer(message) => message
        err => raise err
      }
      if conflict {
        assert_true(diagnostic.contains("links TSV line 3:"))
        assert_true(diagnostic.contains("conflicting"))
      } else {
        assert_eq(diagnostic, "")
      }
    }
  }
}

///|
test "unknown usage cannot mask disagreements in a later snapshot" {
  let large = usage_tokens("9007199254740993", "input_tokens", "row")
  let adjacent = usage_tokens("9007199254740992", "input_tokens", "row")
  let zero = usage_tokens("0", "output_tokens", "row")
  let row : UsageCall = {
    id: "x",
    trial: "first",
    variant: "a",
    status: "success",
    retry_of: None,
    input_tokens: None,
    output_tokens: None,
    line: 2,
  }
  let input = { ..row, input_tokens: large, line: 3, }
  let output = { ..row, output_tokens: zero, line: 4, }
  for snapshots in [[row, input, output, row], [output, row, input, row]] {
    let calls : LinkCalls = { selected: Map([]), facts: Map([]), }
    for item in snapshots {
      calls.include_snapshot([item])
    }
    assert_eq(calls.facts["x"].input_tokens, large)
    assert_eq(calls.facts["x"].output_tokens, zero)
    for
      (edit, field) in [
        ({ ..row, trial: "other", }, "trial_id"),
        ({ ..row, variant: "b", }, "variant"),
        ({ ..row, status: "failure", }, "status"),
        ({ ..row, retry_of: Some("earlier"), }, "retry_of"),
        ({ ..row, input_tokens: adjacent, }, "input_tokens"),
        ({ ..row, output_tokens: large, }, "output_tokens"),
      ] {
      let message = try {
        calls.include_snapshot([edit])
        ""
      } catch {
        InvalidAnswer(text) => text
      }
      assert_true(message.contains("conflicting " + field))
    }
  }
}
