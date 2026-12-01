///|
test "interaction requires a complete design with the same valid repeat IDs" {
  let text = "part\toperator\trepeat\tvalue\tunit\n1\tA\t1\t9\tmm\n1\tA\t2\t11\tmm\n1\tB\t1\t11\tmm\n1\tB\t2\t13\tmm\n2\tA\t1\t21\tmm\n2\tA\t2\t23\tmm\n2\tB\t1\t15\tmm\n2\tB\t2\t17\tmm\n"
  let rows = parse_table(text, reference=false)
  assert_eq(interaction_ms(rows), Some(32.0))
  for
    tail in [
      "", "2\tB\t2\t未测\tmm\n", "2\tB\t3\t17\tmm\n", "2\tB\t1\t17\tmm\n",
    ] {
    let revised = text.replace_all(old="2\tB\t2\t17\tmm\n", new=tail)
    assert_true(interaction_ms(parse_table(revised, reference=false)) is None)
  }
}

///|
test "invalid units and nonfinite readings are rejected" {
  let header = "part\toperator\trepeat\tvalue\tunit\n"
  for row in ["1\tA\t1\t1\tkg", "1\tA\t1\tnan\tmm"] {
    let result = Ok(parse_table(header + row, reference=false)) catch {
      error => Err(error)
    }
    assert_true(result is Err(_))
  }
}

///|
test "interaction explanation distinguishes keys, unmeasured readings, crossing and repeats" {
  let source = "one\ntwo\nthree\nfour\nfive\nsix\nseven\neight"
  let header = "part\toperator\trepeat\tvalue\tunit"
  let body = "1\tA\t1\t9\tmm\n1\tA\t2\t11\tmm\n1\tB\t1\t11\tmm\n1\tB\t2\t13\tmm\n2\tA\t1\t21\tmm\n2\tA\t2\t23\tmm\n2\tB\t1\t15\tmm\n2\tB\t2\t17\tmm"
  let candidate = header + "\n" + body
  let referenced = body
    .split("\n")
    .collect()
    .mapi(fn(i, line) { "\{line}\t\{i + 1}" })
  let reference = header + "\tsource_line\n" + referenced.join("\n")
  let explain = fn(ref_text : String, answer : String) raise {
    explain_interaction(
      source,
      parse_table(ref_text, reference=true),
      parse_table(answer, reference=false),
    ).stringify()
  }
  let full = explain(reference, candidate)
  assert_true(full.contains("\"comparable\":true"))
  assert_true(full.contains("\"mean_square\":32"))
  let missing_key = candidate.replace_all(old="\n2\tB\t2\t17\tmm", new="")
  let mismatch = explain(reference, missing_key)
  assert_true(mismatch.contains("\"code\":\"KEY_MISMATCH\""))
  assert_true(mismatch.contains("\"code\":\"MISSING_ROW\",\"key\":\"2/B/2\""))
  assert_true(
    mismatch.contains(
      "\"expected_repeats\":[\"1\",\"2\"],\"actual_repeats\":[\"1\"]",
    ),
  )
  let unmeasured = explain(
    reference,
    candidate.replace_all(old="2\tB\t2\t17", new="2\tB\t2\t未测"),
  )
  assert_true(unmeasured.contains("\"comparison_issue\":null"))
  assert_true(
    unmeasured.contains(
      "\"code\":\"UNMEASURED\",\"part\":\"2\",\"operator\":\"B\",\"repeat\":\"2\"",
    ),
  )
  let missing_cross = explain(
    reference.replace_all(
      old="\n2\tB\t1\t15\tmm\t7\n2\tB\t2\t17\tmm\t8",
      new="",
    ),
    candidate.replace_all(old="\n2\tB\t1\t15\tmm\n2\tB\t2\t17\tmm", new=""),
  )
  assert_true(missing_cross.contains("\"comparison_issue\":null"))
  assert_true(
    missing_cross.contains(
      "\"reference\":{\"mean_square\":null,\"issue\":{\"code\":\"MISSING_CROSSING\",\"cell\":{\"part\":\"2\",\"operator\":\"B\"}}}",
    ),
  )
  assert_true(
    missing_cross.contains(
      "\"candidate\":{\"mean_square\":null,\"issue\":{\"code\":\"MISSING_CROSSING\"",
    ),
  )
  let unequal_repeats = explain(
    reference.replace_all(old="2\tB\t2\t17", new="2\tB\t3\t17"),
    candidate.replace_all(old="2\tB\t2\t17", new="2\tB\t3\t17"),
  )
  assert_true(unequal_repeats.contains("\"comparison_issue\":null"))
  assert_true(
    unequal_repeats.contains(
      "\"code\":\"REPEAT_SET_MISMATCH\",\"cell\":{\"part\":\"2\",\"operator\":\"B\"}",
    ),
  )
  assert_true(
    unequal_repeats.contains(
      "\"expected_repeats\":[\"1\",\"2\"],\"actual_repeats\":[\"1\",\"3\"]",
    ),
  )
}
