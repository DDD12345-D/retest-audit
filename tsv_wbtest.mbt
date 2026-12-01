///|
test "TSV accepts a single leading BOM and keeps FEFF inside fields" {
  let source = "P Q 1: 42 mm"
  let reference = "part\toperator\trepeat\tvalue\tunit\tsource_line\tsource_quote\nP\u{FEFF}X\tQ\t1\t42\tmm\t1\t42 mm"
  let candidate = "part\toperator\trepeat\tvalue\tunit\nP\u{FEFF}X\tQ\t1\t42\tmm"
  let ordinary_ref = parse_table(reference, reference=true)
  let ordinary = evaluate(
    source,
    ordinary_ref,
    parse_table(candidate, reference=false),
  )
  let ref_with_bom = parse_table("\u{FEFF}" + reference, reference=true)
  let result = evaluate(
    source,
    ref_with_bom,
    parse_table("\u{FEFF}" + candidate, reference=false),
  )
  assert_eq(ref_with_bom[0].part, "P\u{FEFF}X")
  assert_eq(result.score.correct_keys, 1)
  assert_eq(ordinary.as_json().stringify(), result.as_json().stringify())
  let without_field_mark = parse_table(
    candidate.replace_all(old="\u{FEFF}", new=""),
    reference=false,
  )
  assert_eq(
    evaluate(source, ref_with_bom, without_field_mark).score.correct_keys,
    0,
  )
}

///|
test "a second BOM or a BOM after the start of a TSV header is rejected" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  for
    invalid in [
      "\u{FEFF}\u{FEFF}" + header,
      "part\u{FEFF}\toperator\trepeat\tvalue\tunit",
    ] {
    let diagnostic = try {
      ignore(parse_table(invalid, reference=false))
      abort("invalid TSV header accepted")
    } catch {
      InvalidInput(message) => message
    }
    assert_eq(diagnostic, "unexpected TSV header")
  }
}

///|
test "split declaration checks the same rows with a leading BOM" {
  let splits = "trial_id\tsource_group_id\tsplit\tsource\treference\tcandidate\nT1\tG1\tholdout\ts.txt\tr.tsv\tc.tsv"
  assert_eq(check_splits("\u{FEFF}" + splits), check_splits(splits))
}
