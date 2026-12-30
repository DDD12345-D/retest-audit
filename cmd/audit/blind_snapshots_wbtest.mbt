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
    let calls = LinkCalls::new(["current"])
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

///|
test "verified snapshots reuse only the same bytes inside a coverage run" {
  let fields = "call_id\ttrial_id\tvariant\tstatus\tretry_of\tinput_tokens\toutput_tokens\n"
  let row = "shared\ttrial-005\ta\tsuccess\t\t"
  let f = "fixtures/blind-set/"
  let cohort = load_blind_cohort(f + "splits.tsv", f + "set.tsv")
  let file = fn(text : String) -> SavedFile {
    { content: text, sha256: sha256_utf8(text), }
  }
  let initial = file(fields + row + "100\tunknown\n")
  let extra = file(fields + row + "unknown\t8\n")
  let calls = LinkCalls::new(["current"])
  assert_true(calls.find_snapshot(initial) is None)
  calls.remember("current", UsageSnapshot::parse(cohort, initial))
  assert_true(calls.find_snapshot(initial) is Some(_))
  assert_true(LinkCalls::new(["current"]).find_snapshot(initial) is None)
  let reordered = file(fields + row + "100\tunknown\r\n")
  assert_true(calls.find_snapshot(reordered) is None)
  calls.remember("current", UsageSnapshot::parse(cohort, extra))
  assert_true(calls.find_snapshot(initial) is Some(_))
  assert_true(calls.find_snapshot(extra) is Some(_))
  calls.remember("current", UsageSnapshot::parse(cohort, file(fields)))
  assert_true(calls.find_snapshot(initial) is None)
  assert_eq(calls.recent.length(), 2)
  let changed = UsageSnapshot::parse(cohort, file(fields + row + "101\t8\n"))
  let message = try {
    calls.remember("current", changed)
    abort("forgot a known count after replacing a cached ledger")
  } catch {
    InvalidAnswer(note) => note
  }
  assert_true(message.contains("conflicting input_tokens"))
  assert_true(calls.find_snapshot(changed.file) is None)
}

///|
test "a reused usage file does not stand in for another slot receipt" {
  let root = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(root)
  let dir = root + "/"
  let f = "fixtures/blind-set/"
  let cohort = load_blind_cohort(f + "splits.tsv", f + "set.tsv")
  let header = "link\tusage\trequest\tmetadata\treceipt\n"
  let ledger = "call_id\ttrial_id\tvariant\tstatus\tretry_of\tinput_tokens\toutput_tokens\n" +
    "x\ttrial-005\ta\tsuccess\t\t45\t13\n" +
    "y\ttrial-005\tb\tsuccess\t\t12\t19\n"
  let first = snapshot_link(dir, cohort, "a", "x", ledger)
  let second = snapshot_link(dir, cohort, "b", "y", ledger)
  let list = dir + "links.tsv"
  let good = second.replace_all(old="b.tsv", new="a.tsv")
  let score_path = f + "score.expected.json"
  let frozen = f + "freeze.expected.json"
  write_blind_path_test_file(list, header + first + good)
  let (text, complete) = blind_link_coverage(cohort, frozen, score_path, list)
  assert_false(complete)
  assert_true(text.contains("\"linked_slots\":1"))
  let mismatches = [
    good.replace_all(old="b.receipt", new="a.receipt"),
    good.replace_all(old="b.request", new="a.request"),
    good.replace_all(old="b.meta", new="a.meta"),
    first,
  ]
  for invalid in mismatches {
    assert_true(invalid != good)
    write_blind_path_test_file(list, header + first + invalid)
    let message = try {
      ignore(blind_link_coverage(cohort, frozen, score_path, list))
      abort("a second link passed without its own valid evidence")
    } catch {
      InvalidAnswer(note) => note
    }
    assert_true(message.contains("links TSV line 3"))
  }
  // Same path and same length as the earlier input, but the changed
  // bytes must invalidate the link on the next invocation.
  write_blind_path_test_file(list, header + first + good)
  write_blind_path_test_file(
    dir + "a.tsv",
    ledger.replace_all(old="45", new="46"),
  )
  let message = try {
    ignore(blind_link_coverage(cohort, frozen, score_path, list))
    abort("report replayed against different ledger bytes")
  } catch {
    InvalidAnswer(note) => note
  }
  assert_true(message.contains("does not match"))
}

///|
test "only repeated ledger paths are candidates for retaining parsed calls" {
  let lines = [
      "link\tusage\trequest\tmetadata\treceipt", "l\tusage\tq\tm\tr", "l\tfirst\tq\tm\tr",
      "incomplete", "l\tunique\tq\tm\tr", "l\tfirst\tq\tm\tr", "l\tfirst\tq\tm\tr",
      "l\tsecond\tq\tm\tr", "l\tthird\tq\tm\tr", "l\tsecond\tq\tm\tr", "l\tthird\tq\tm\tr",
    ]
    .join("\n")
    .split("\n")
    .collect()
  let retained = repeated_ledger_paths(lines)
  assert_eq(retained, ["first", "second"])
  let calls = LinkCalls::new(retained)
  let file = { content: "", sha256: sha256_utf8(""), }
  calls.remember("unique", { file, calls: [], })
  assert_true(calls.find_snapshot(file) is None)
  calls.remember("first", { file, calls: [], })
  assert_true(calls.find_snapshot(file) is Some(_))
  // A path hint cannot authorize reusing a different representation.
  assert_true(calls.find_snapshot({ ..file, content: "\n", }) is None)
}

///|
test "a receipt and its score must refer to the same freeze bytes" {
  let root = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(root)
  let f = "fixtures/blind-set/"
  let cohort = load_blind_cohort(f + "splits.tsv", f + "set.tsv")
  let frozen = root + "/freeze"
  let report = root + "/score"
  let request = root + "/request"
  let metadata = f + "simulated-attempt-meta.tsv"
  let receipt_path = root + "/receipt"
  let usage = UsageSnapshot::parse(
    cohort,
    read_saved_file(f + "usage-simulated.tsv", "usage TSV"),
  )
  for (initial, replacement) in [("", "\n"), ("\n", ""), ("\n", "\r\n")] {
    write_blind_path_test_file(frozen, cohort.freeze + initial)
    let (a, _) = score_blind_cohort(cohort, frozen, None)
    write_blind_path_test_file(report, a)
    let earlier = read_verified_blind_score(cohort, frozen, report)
    write_blind_path_test_file(
      request,
      export_blind_request(cohort, frozen, "trial-005", "a") + "\n",
    )
    // Model a file replacement between score and receipt verification.
    // Both representations are valid when used consistently.
    write_blind_path_test_file(frozen, cohort.freeze + replacement)
    let receipt = blind_response_receipt(
      cohort,
      frozen,
      "trial-005",
      "a",
      request,
      metadata,
      None,
    )
    write_blind_path_test_file(receipt_path, receipt.stringify())
    let (b, _) = score_blind_cohort(cohort, frozen, None)
    write_blind_path_test_file(report, b)
    let current = read_verified_blind_score(cohort, frozen, report)
    assert_true(current.freeze_sha256 != earlier.freeze_sha256)
    let link = fn(
      score : VerifiedBlindScore,
      replay : SavedFile?,
    ) -> String raise AnswerError {
      verify_blind_attempt(
        cohort, frozen, score, usage, "sim-a3", request, metadata, receipt_path,
        replay,
      )
    }
    let good = link(current, None)
    let saved = { content: good, sha256: sha256_utf8(good), }
    assert_eq(link(current, Some(saved)), good)
    for replay in [None, Some(saved)] {
      let why = try {
        ignore(link(earlier, replay))
        abort("accepted a receipt from a different freeze")
      } catch {
        InvalidAnswer(message) => message
      }
      assert_eq(why, "response receipt belongs to another freeze")
    }
  }
}
