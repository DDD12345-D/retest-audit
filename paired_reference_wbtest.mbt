///|
test "interaction diagnostics keep slash-delimited key order and leave input untouched" {
  let rows = parse_table(
    "part\toperator\trepeat\tvalue\tunit\nP\tAZ\t1\t未测\tmm\nP!\tA\t1\t未测\tmm\nP!\tA\t1\t8\tmm",
    reference=false,
  )
  // The full keys have equal length, so '!' sorts before '/'. For P!,
  // report the missing value even when the measured duplicate comes first.
  for input in [rows, rows.rev()] {
    let before = input.map(fn(row) { (row.key(), row.value) })
    guard analyze_interaction(input) is Err(Unmeasured(row)) else {
      abort("expected a missing reading")
    }
    assert_eq(row.key(), "P!/A/1")
    assert_eq(input.map(fn(row) { (row.key(), row.value) }), before)
  }
}

///|
test "a paired comparison shares no state across trials or answers" {
  let header = "part\toperator\trepeat\tvalue\tunit\tsource_line\n"
  let table = fn(n : Int32) {
    header +
    "P\tX\t1\t\{n}\tmm\t1\nP\tX\t2\t0\tmm\t1\nP\tY\t1\t0\tmm\t1\nP\tY\t2\t0\tmm\t1\n" +
    "Q\tX\t1\t0\tmm\t1\nQ\tX\t2\t0\tmm\t1\nQ\tY\t1\t0\tmm\t1\nQ\tY\t2\t0\tmm\t1"
  }
  let small = parse_table(table(8), reference=true)
  let large = parse_table(table(16), reference=true)
  let missing = [small[0]]
  let t = Trial::{
    id: "one",
    source: "first evidence",
    reference: small,
    first: missing,
    second: large,
  }
  let u = Trial::{
    id: "two",
    source: "second evidence",
    reference: large,
    first: small,
    second: large,
  }
  for trials in [[t, u], [u, t]] {
    let (scores, _, _) = evaluate_batch(trials)
    for (id, a, b) in scores {
      if id == "one" {
        assert_true(a.interaction is None)
        assert_eq(b.interaction, Some((8.0, 32.0)))
        assert_eq(b.findings[0].source_text, Some("first evidence"))
      } else {
        assert_eq(a.interaction, Some((32.0, 8.0)))
        assert_eq(b.interaction, Some((32.0, 32.0)))
        assert_eq(a.findings[0].source_text, Some("second evidence"))
      }
    }
  }
}
