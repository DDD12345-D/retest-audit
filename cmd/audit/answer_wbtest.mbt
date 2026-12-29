///|
test "saved provenance round-trips the same per-key report" {
  for (fixture, expected) in [("manual", "swapped"), ("model-sim", "correct")] {
    let base = "fixtures/provenance/\{fixture}"
    let manifest = base + ".tsv"
    let receipt = base + ".receipt.json"
    assert_eq(import_answer(manifest) + "\n", read_utf8(receipt))
    assert_eq(
      replay_answer(manifest, receipt) + "\n",
      read_utf8("fixtures/\{expected}.expected.txt"),
    )
  }
}

///|
test "missing bytes and a receipt from another answer block replay" {
  let missing = Ok(import_answer("fixtures/provenance/missing-raw.tsv")) catch {
    error => Err(error)
  }
  assert_true(
    missing is Err(InvalidAnswer("cannot read raw_answer as UTF-8 (ENOENT)")),
  )
  let mismatch = Ok(
    replay_answer(
      "fixtures/provenance/manual.tsv", "fixtures/provenance/model-sim.receipt.json",
    ),
  ) catch {
    error => Err(error)
  }
  assert_true(
    mismatch
    is Err(
      InvalidAnswer(
        "answer receipt does not match manifest and input file hashes",
      ),
    ),
  )
}

///|
test "missing version declaration is distinct from explicit unknown" {
  let text = read_utf8("fixtures/provenance/model-sim.tsv")
  let unknown = text.replace_all(
    old="model_version\tsim-v2",
    new="model_version\tunknown",
  )
  assert_eq(parse_answer_manifest(unknown)["model_version"], "unknown")
  for value in ["\u{00A0}", "v\u{3000}", "\u{2009}v"] {
    let padded = text.replace_all(
      old="model_version\tsim-v2",
      new="model_version\t" + value,
    )
    let invalid = Ok(parse_answer_manifest(padded)) catch { e => Err(e) }
    assert_true(invalid is Err(InvalidAnswer(_)))
  }
  let missing = unknown.replace_all(old="model_version\tunknown\n", new="")
  let result = Ok(parse_answer_manifest(missing)) catch { error => Err(error) }
  assert_true(
    result is Err(InvalidAnswer("missing answer manifest field: model_version")),
  )
}
