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
      header + first.replace_all(old="development", new="other"),
      header.replace_all(old="source_group_id\t", new=""),
      header,
    ] {
    let result = Ok(check_splits(manifest)) catch { error => Err(error) }
    assert_true(result is Err(_))
  }
}
