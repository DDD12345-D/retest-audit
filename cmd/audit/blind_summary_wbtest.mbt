///|
test "blind summary identifiers cannot introduce additional Markdown lines" {
  let printed = markdown_identifier("trial`\nsecond\rline\u{2028}tail")
  assert_eq(printed, "`\"trial\\u0060\\nsecond\\rline\\u2028tail\"`")
}
