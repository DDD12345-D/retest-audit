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
