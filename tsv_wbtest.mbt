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

///|
test "TSV accepts CRLF but never silently repairs CR inside a key or unit" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  let body = "P\tQ\t1\t42\tmm"
  let rows = parse_table(header + "\r\n" + body + "\r\n", reference=false)
  assert_eq(rows[0].part, "P")
  for
    text in [
      header + "\n\r" + body,
      header + "\n" + body + "\r",
      header + "\n" + body + "\r\r\n",
      header + "\r\r\n" + body,
    ] {
    let rejected = try {
      ignore(parse_table(text, reference=false))
      false
    } catch {
      InvalidInput(_) => true
    }
    assert_true(rejected)
  }
}

///|
test "a final bare CR in a source quote is evidence, not padding" {
  let header = "part\toperator\trepeat\tvalue\tunit\tsource_line\tsource_quote"
  let text = header + "\r\nP\tQ\t1\t42\tmm\t1\tabc"
  let rows = parse_table(text + "\r", reference=true)
  assert_eq(rows[0].source_quote, Some("abc\r"))
  validate_reference("abc\r", rows)
  validate_reference("abc\n", parse_table(text + "\r\n", reference=true))
  let message = try {
    validate_reference("abc\n", rows)
    abort("quote was shortened")
  } catch {
    InvalidInput(message) => message
  }
  assert_true(message.contains("source quote not found"))
}

///|
test "split declarations reject a bare CR at either end of a row" {
  let header = "trial_id\tsource_group_id\tsplit\tsource\treference\tcandidate\r\n"
  let row = "T1\tG1\tholdout\ts.txt\tr.tsv\tc.tsv"
  ignore(check_splits(header + row + "\r\n"))
  for bad in ["\r" + row, row + "\r"] {
    let diagnostic = try {
      ignore(check_splits(header + bad))
      abort("bare CR in split accepted")
    } catch {
      InvalidInput(message) => message
    }
    assert_true(diagnostic.contains("line 2"))
  }
}

///|
test "reject blank identifiers without trimming meaningful keys" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  for col in 0..<3 {
    let keys = ["P", "Q", "1"]
    for blank in ["", "   ", "\u{00A0}", "\u{3000}", " \u{2009}\u{202F}"] {
      for valid in [false, true] {
        keys[col] = if valid { blank + "甲" + blank } else { blank }
        let body = keys.join("\t") + "\t1\tmm"
        let json = "{\"schema_version\":1,\"records\":[{\"part\":\"\{keys[0]}\",\"operator\":\"\{keys[1]}\",\"repeat\":\"\{keys[2]}\",\"value\":1,\"unit\":\"mm\"}]}"
        for format in 0..<3 {
          let rows = try {
            match format {
              0 =>
                parse_table(
                  "\{header}\tsource_line\n\{body}\t1",
                  reference=true,
                )
              1 => parse_table("\{header}\n\{body}", reference=false)
              _ => parse_json_answer(json)
            }
          } catch {
            InvalidInput(message) => {
              assert_false(valid)
              assert_true(message.contains("invalid key"))
              continue
            }
          }
          assert_true(valid)
          assert_eq(rows.length(), 1)
          assert_eq(rows[0].part, keys[0])
          assert_eq(rows[0].operator, keys[1])
          assert_eq(rows[0].repeat, keys[2])
        }
      }
    }
  }
}
