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
