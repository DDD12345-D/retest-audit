///|
test "equal trial-weight rates round once and are independent of trial order" {
  // Both sides score 6/15 by key and 11/32 by trial.
  let trials = [(1, 0, 0), (3, 2, 1), (8, 3, 3), (3, 1, 2)]
  for order in [[0, 1, 2, 3], [0, 3, 2, 1]] {
    let rates = SummaryRates::new()
    for i in order {
      let (keys, a, b) = trials[i]
      rates.add(keys, a, b)
    }
    assert_eq(rates.denominator, 24)
    assert_eq(summary_percent(rates.a, rates.denominator * 4), "34.38%")
    assert_eq(summary_percent(rates.b, rates.denominator * 4), "34.38%")
  }
  assert_eq(summary_percent(0, 1), "0.00%")
  assert_eq(summary_percent(1, 1), "100.00%")
  assert_eq(summary_percent(57, 800), "7.13%")
  assert_eq(summary_percent(1, 20001), "0.00%")
  assert_eq(summary_percent(1, 20000), "0.01%")
}

///|
test "blind summary identifiers cannot introduce additional Markdown lines" {
  let printed = markdown_identifier("trial`\nsecond\rline\u{2028}tail")
  assert_eq(printed, "`\"trial\\u0060\\nsecond\\rline\\u2028tail\"`")
}
