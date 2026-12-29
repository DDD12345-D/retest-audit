///|
test "only declared groups impose cross-trial partition constraints" {
  let header = "trial_id\tsource_group_id\tsplit\tsource\treference\tcandidate\n"
  let first = "trial-1\toriginal\tdevelopment\tsource.txt\tref.tsv\ta.tsv\n"
  let rephrased = "trial-2\toriginal\tdevelopment\talt.txt\tref.tsv\tb.tsv\n"
  let held = "trial-3\tindependent\tholdout\tsource.txt\tref.tsv\ta.tsv\n"
  assert_eq(
    check_splits(header + first + rephrased + held),
    "SPLITS OK rows=3 trials=3 source_groups=2",
  )
  let cross = rephrased.replace_all(old="development", new="holdout")
  let result = Ok(check_splits(header + first + cross)) catch {
    error => Err(error)
  }
  assert_true(
    result
    is Err(
      InvalidInput(
        "source group original crosses development/holdout at lines 2 and 3",
      ),
    ),
  )
}

///|
test "inconsistent trial declarations and missing provenance are errors" {
  let header = "trial_id\tsource_group_id\tsplit\tsource\treference\tcandidate\n"
  let first = "trial-1\toriginal\tdevelopment\tsource.txt\tref.tsv\ta.tsv\n"
  let altered = first.replace_all(old="original", new="different")
  for
    manifest in [
      header + first + altered,
      header + first.replace_all(old="original", new=""),
      header + first.replace_all(old="original", new="\u{00A0}"),
      header + first.replace_all(old="trial-1", new="trial-1\u{3000}"),
      header + first.replace_all(old="original", new="\u{2009}original"),
      header + first.replace_all(old="development", new="other"),
      header.replace_all(old="source_group_id\t", new=""),
      header,
    ] {
    let result = Ok(check_splits(manifest)) catch { error => Err(error) }
    assert_true(result is Err(_))
  }
}

///|
test "source-byte checks recognize copied sources without relying on names" {
  let header = "trial_id\tsource_group_id\tsplit\tsource\treference\tcandidate\n"
  let first = "T1\tG1\tdevelopment\ta.txt\tref.tsv\tone.tsv\n"
  let repeated = "T1\tG1\tdevelopment\ta.txt\tref.tsv\ttwo.tsv\n"
  let cross = "T2\tG2\tholdout\tb.txt\tref.tsv\tthree.tsv\n"
  let mut reads = 0
  let digest = fn(_path) {
    reads += 1
    Some("same digest")
  }
  assert_eq(
    check_split_sources(header + first + repeated, digest),
    "SPLITS SOURCE BYTES OK rows=2 trials=1 source_groups=1 unique_sources=1",
  )
  assert_eq(reads, 1)
  let result = Ok(
    check_split_sources(header + first + repeated + cross, digest),
  ) catch {
    InvalidInput(message) => Err(message)
  }
  assert_eq(
    result,
    Err(
      "identical source bytes cross splits: line 2 trial=\"T1\" group=\"G1\" split=development; line 4 trial=\"T2\" group=\"G2\" split=holdout",
    ),
  )
}
