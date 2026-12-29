///|
test "evidence checks line bounds, empty lines and literal quote" {
  let header = "part\toperator\trepeat\tvalue\tunit\tsource_line\tsource_quote\n"
  let source = "标题\n\n检验员甲：42 mm\n其他资料"
  let valid = parse_table(header + "P\tA\t1\t42\tmm\t3\t42 mm", reference=true)
  assert_eq(
    show_evidence(source, valid, "P/A/1"),
    "EVIDENCE P/A/1 | line=3 | 检验员甲：42 mm",
  )
  for line in ["2", "4", "9"] {
    let rows = parse_table(
      header + "P\tA\t1\t42\tmm\t" + line + "\t42 mm",
      reference=true,
    )
    let result = Ok(validate_reference(source, rows)) catch {
      error => Err(error)
    }
    assert_true(result is Err(_))
  }
  let result = Ok(show_evidence(source, valid, "P/B/1")) catch {
    error => Err(error)
  }
  assert_true(result is Err(InvalidInput("reference key not found: P/B/1")))
}

///|
test "a Unicode blank cannot serve as a source line or literal quotation" {
  let header = "part\toperator\trepeat\tvalue\tunit\tsource_line"
  let row = "\nP\tA\t1\t42\tmm\t2"
  let plain = parse_table(header + row, reference=true)
  let quoted = header + "\tsource_quote" + row + "\t"
  for pad in ["\u{00A0}", " \u{3000}", "\u{0085}\u{202F}", "\u{205F}"] {
    let line = Ok(validate_reference("title\n" + pad + "\r\n42", plain)) catch {
      e => Err(e)
    }
    assert_true(line is Err(InvalidInput("invalid source line for P/A/1")))
    let quote = Ok(parse_table(quoted + pad, reference=true)) catch {
      e => Err(e)
    }
    assert_true(
      quote is Err(InvalidInput("TSV line 2: expected a nonempty source_quote")),
    )
    let literal = pad + "42" + pad
    let rows = parse_table(quoted + literal, reference=true)
    assert_eq(
      show_evidence("title\n" + literal, rows, "P/A/1"),
      "EVIDENCE P/A/1 | line=2 | " + literal,
    )
    let missing = Ok(validate_reference("title\n42", rows)) catch {
      e => Err(e)
    }
    assert_true(missing is Err(_))
  }
}

///|
test "a leading source BOM cannot make a blank first line evidence" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  let reading = "X\tO\tR\t12\tmm"
  let ref_text = header + "\tsource_line\n" + reading + "\t"
  let first = parse_table(ref_text + "1", reference=true)
  let second = parse_table(ref_text + "2", reference=true)
  let answer = parse_table(header + "\n" + reading, reference=false)
  for blank in ["", "\u{00A0}\u{3000}", " \t"] {
    let source = "\u{FEFF}" + blank + "\r\n12 mm"
    let result = Ok(evaluate(source, first, answer)) catch {
      error => Err(error)
    }
    assert_true(result is Err(InvalidInput("invalid source line for X/O/R")))
    assert_eq(evaluate(source, second, answer).score.correct_keys, 1)
  }
  // A valid line and its literal quote still retain every character.
  let text = "\u{FEFF} 12 mm "
  let quoted = parse_table(
    header + "\tsource_line\tsource_quote\n" + reading + "\t1\t" + text,
    reference=true,
  )
  assert_eq(
    show_evidence(text, quoted, "X/O/R"),
    "EVIDENCE X/O/R | line=1 | " + text,
  )
}

///|
test "quoted evidence preserves trailing whitespace with LF or CRLF" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  let rows = parse_table(
    header + "\tsource_line\tsource_quote\nP\tA\t1\t42\tmm\t2\t42  ",
    reference=true,
  )
  let candidate = parse_table(header + "\nP\tA\t1\t41\tmm", reference=false)
  for ending in ["\n", "\r\n"] {
    let source = "title" + ending + "length was 42  " + ending + "other"
    let result = evaluate(source, rows, candidate)
    assert_eq(result.findings[0].source_text, Some("length was 42  "))
    assert_true(result.report.contains("length was 42  \n"))
    assert_true(
      result.as_json().stringify().contains("\"text\":\"length was 42  \""),
    )
    assert_eq(
      show_evidence(source, rows, "P/A/1"),
      "EVIDENCE P/A/1 | line=2 | length was 42  ",
    )
  }
  assert_eq(
    show_evidence("title\nlength was 42  \r", rows, "P/A/1"),
    "EVIDENCE P/A/1 | line=2 | length was 42  \r",
  )
}
