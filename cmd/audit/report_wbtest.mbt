///|
test "leading dashes in CLI identifiers do not weaken option checks" {
  let rejected = fn(args) {
    cli_has_unexpected_option(["node", "audit"] + args)
  }
  for
    args in [
      ["--show-evidence", "source", "ref", "-P/Q/1"],
      ["--export-blind-request", "s", "set", "freeze", "-T", "a"],
      [
        "--record-blind-response", "s", "set", "freeze", "-T", "b", "req", "meta",
      ],
      [
        "--verify-blind-response", "s", "set", "freeze", "-T", "b", "req", "meta",
        "receipt",
      ],
      [
        "--check-blind-attempt", "s", "set", "freeze", "score", "usage", "-C", "req",
        "meta", "receipt",
      ],
      ["--batch", "manifest", "--json"],
      ["--", "-source", "-ref", "-answer"],
    ] {
    assert_false(rejected(args))
  }
  for
    args in [
      ["--show-evidence", "-source", "ref", "-P/Q/1"],
      ["--export-blind-request", "s", "set", "freeze", "-T", "--bad"],
      [
        "--check-blind-attempt", "s", "set", "freeze", "score", "-usage", "-C", "req",
        "meta", "receipt",
      ],
      ["--batch", "manifest", "--bad"],
      ["source", "ref", "--bad"],
    ] {
    assert_true(rejected(args))
  }
}

///|
test "sample files match the CLI report contract" {
  for
    (source, name) in [
      ("main", "correct"),
      ("main", "swapped"),
      ("main", "converted"),
      ("incomplete", "missing"),
    ] {
    let reference = @ledger.parse_table(
      read_utf8("fixtures/\{source}-reference.tsv"),
      reference=true,
    )
    let candidate = @ledger.parse_table(
      read_utf8("fixtures/\{name}.tsv"),
      reference=false,
    )
    let text = read_utf8("fixtures/\{source}.txt")
    let output = @ledger.compare(text, reference, candidate)
    assert_eq(
      output + "\n",
      read_utf8("fixtures/\{name}.expected.txt").replace_all(
        old="\r\n",
        new="\n",
      ),
    )
    let reordered = Array::makei(candidate.length(), i => {
      candidate[candidate.length() - 1 - i]
    })
    assert_eq(output, @ledger.compare(text, reference, reordered))
  }
}

///|
test "historical A and B are 8 and 0 using an independent contrast" {
  for
    (name, means, expected) in [
      ("a", [10.0, 12.0, 16.0, 22.0], 8.0),
      ("b", [9.0, 13.0, 17.0, 21.0], 0.0),
    ] {
    let contrast = means[0] - means[1] - means[2] + means[3]
    let estimate = contrast * contrast / 2.0
    let rows = @ledger.parse_table(
      read_utf8("fixtures/historical-\{name}.tsv"),
      reference=false,
    )
    assert_eq(estimate, expected)
    assert_eq(@ledger.interaction_ms(rows), Some(expected))
  }
}

///|
test "paired CLI report preserves the single-answer details" {
  let source = read_utf8("fixtures/main.txt")
  let reference = @ledger.parse_table(
    read_utf8("fixtures/main-reference.tsv"),
    reference=true,
  )
  let first = @ledger.parse_table(
    read_utf8("fixtures/swapped.tsv"),
    reference=false,
  )
  let second = @ledger.parse_table(
    read_utf8("fixtures/correct.tsv"),
    reference=false,
  )
  let result = @ledger.compare_versions(source, reference, first, second)
  assert_eq(
    result + "\n",
    read_utf8("fixtures/pair.expected.txt").replace_all(old="\r\n", new="\n"),
  )
}

///|
test "trial grouping and independent 3 by 2 interaction contrast" {
  let text = read_utf8("fixtures/splits.tsv")
  assert_eq(
    @ledger.check_splits(text),
    "SPLITS OK rows=8 trials=4 source_groups=4",
  )
  let splits = text.split("\n").collect()
  for i in 1..<splits.length() {
    let line = splits[i].trim().to_owned()
    if line == "" {
      continue
    }
    let fields = line.split("\t").map(fn(s) { s.to_owned() }).collect()
    for column in 3..<6 {
      assert_true(!read_utf8("fixtures/\{fields[column]}").is_empty())
    }
  }
  let dir = "fixtures/holdout/trial-003"
  let ref_rows = @ledger.parse_table(
    read_utf8(dir + "/reference.tsv"),
    reference=true,
  )
  let candidate = @ledger.parse_table(
    read_utf8(dir + "/candidate.tsv"),
    reference=false,
  )
  // Operator gaps are 2, 4 and 6. With two repeats and two operators,
  // interaction SS equals the sum of squared deviations of those gaps.
  let expected = ((2.0 - 4.0) * (2.0 - 4.0) + (6.0 - 4.0) * (6.0 - 4.0)) / 2.0
  assert_eq(expected, 4.0)
  assert_eq(@ledger.interaction_ms(ref_rows), Some(expected))
  assert_eq(@ledger.interaction_ms(candidate), Some(expected))
  let checked = @ledger.evaluate(
    read_utf8(dir + "/source.txt"),
    ref_rows,
    candidate,
  )
  assert_eq(checked.score.correct_keys, 12)
  assert_eq(checked.score.correct_true_zero, 1)
}

///|
extern "js" fn read_utf8(path : String) -> String =
  #| (path) => require("node:fs").readFileSync(path, "utf8")
