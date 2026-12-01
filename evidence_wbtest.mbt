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
