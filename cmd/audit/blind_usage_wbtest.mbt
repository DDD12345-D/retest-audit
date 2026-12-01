///|
test "usage totals keep integers beyond JavaScript number precision" {
  let values = [
    usage_tokens("9007199254740993", "input_tokens", "test"),
    usage_tokens("2", "input_tokens", "test"),
    usage_tokens("", "input_tokens", "test"),
    usage_tokens("0", "input_tokens", "test"),
  ]
  assert_eq(
    token_coverage(values).stringify(),
    "{\"known_calls\":3,\"unknown_calls\":1,\"known_total\":\"9007199254740995\"}",
  )
  assert_eq(
    token_coverage([None]).stringify(),
    "{\"known_calls\":0,\"unknown_calls\":1,\"known_total\":null}",
  )
}

///|
test "usage token counts reject signs, decimals and exponents" {
  for value in ["-1", "+1", "1.5", "1e2", "NaN"] {
    let diagnostic = try {
      ignore(usage_tokens(value, "output_tokens", "usage TSV line 2"))
      abort("invalid token count accepted")
    } catch {
      InvalidAnswer(message) => message
    }
    assert_eq(
      diagnostic, "usage TSV line 2 output_tokens: expected a nonnegative decimal integer or unknown",
    )
  }
}
