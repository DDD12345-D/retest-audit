///|
test "batch rejects empty and duplicated trial IDs" {
  let ref_rows = parse_table(
    "part\toperator\trepeat\tvalue\tunit\tsource_line\nP\tA\t1\t2\tmm\t1",
    reference=true,
  )
  let trial = Trial::{
    id: "test-001",
    source: "P A 1 = 2 mm",
    reference: ref_rows,
    first: ref_rows,
    second: ref_rows,
  }
  for trials in [[], [trial, trial]] {
    let result = Ok(compare_batch(trials)) catch { e => Err(e) }
    assert_true(result is Err(_))
  }
  let report = compare_batch([trial, { ..trial, id: "test-002", }])
  assert_true(report.contains("SCORE A correct=2/2"))
}

///|
test "batch ids reject control delimiters and blank IDs" {
  validate_batch_trial_id("trial entry")
  validate_batch_trial_id("\u{3000}trial entry\u{00A0}")
  for
    id in [
      "", " ", "\u{00A0}", " \u{3000}\u{2002}", "trial\rentry", "\rtrial", "trial\nentry",
      "trial\tentry",
    ] {
    let diagnostic = try {
      validate_batch_trial_id(id)
      abort("invalid batch id accepted")
    } catch {
      InvalidInput(message) => message
    }
    assert_eq(diagnostic, "invalid batch trial ID")
  }
}
