///|
test "sparse crossings cannot appear complete after a 32-bit product wraps" {
  // 65282 * 65792 = 2^32 + 66048. Each pair below occurs only once.
  let row = parse_table(
      "part\toperator\trepeat\tvalue\tunit\nP\tQ\t1\t0\tmm",
      reference=false,
    )[0]
  let rows = Array::makei(66048, i => {
    ..row,
    part: (i % 65282).to_string(),
    operator: (i % 65792).to_string(),
  })
  assert_true(analyze_interaction(rows) is Err(MissingCrossing(_, _)))
}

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

///|
test "mixed duplicate readings keep both diagnostics regardless of order" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  let reference = parse_table(
    header + "\tsource_line\nP\tQ\t1\t12\tmm\t1",
    reference=true,
  )
  let measured = "P\tQ\t1\t12\tmm"
  let other = "P\tQ\t1\t13\tmm"
  let missing = "P\tQ\t1\t未测\tmm"
  for
    body in [
      [measured, other, missing],
      [measured, missing, other],
      [missing, other, measured],
    ] {
    let rows = parse_table(header + "\n" + body.join("\n"), reference=false)
    let result = evaluate("12 mm", reference, rows)
    assert_eq(result.score.correct_keys, 0)
    assert_eq(result.score.issue_count, 1)
    assert_eq(result.findings[0].candidate_count, 3)
    let info = explain_interaction("12 mm", reference, rows).stringify()
    assert_true(info.contains("\"code\":\"DUPLICATE_KEY\""))
    assert_true(info.contains("\"code\":\"UNMEASURED\""))
  }
  let both = parse_table(
    header + "\n" + measured + "\n" + other,
    reference=false,
  )
  assert_true(analyze_interaction(both) is Err(DuplicateRepeat(_)))
}

///|
test "interaction cancels large additive effects before averaging" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  for extra in [0, 2] {
    // For two replicates and four cell means, MS = 2 * contrast² / 4.
    let expected = (extra * extra).to_double() / 2.0
    for transpose in [false, true] {
      let body = Array::makei(8, i => {
        let p = i / 4
        let o = i / 2 % 2
        let part = if transpose { o } else { p }
        let operator = if transpose { p } else { o }
        let reading = 4503599627370496.0 * p.to_double() +
          (o + extra * p * o).to_double()
        "\{part}\t\{operator}\t\{i % 2 + 1}\t\{reading}\tmm"
      })
      for order in [body, Array::makei(8, i => body[7 - i])] {
        let rows = parse_table(
          header + "\n" + order.join("\n"),
          reference=false,
        )
        assert_eq(interaction_ms(rows), Some(expected))
      }
    }
  }
}

///|
test "interaction cancels exact large decimal baselines before Double conversion" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  let base = "9007199254740992"
  for
    (corner, expected) in [
      ("9007199254740993", Some(0.5)),
      ("9007199254740993.0", Some(0.5)),
      ("9007199254740992", Some(0.0)),
    ] {
    let body = Array::makei(8, i => {
      let part = i / 4
      let op = i / 2 % 2
      let reading = if part == 1 && op == 1 { corner } else { base }
      "\{part}\t\{op}\t\{i % 2 + 1}\t\{reading}\tmm"
    })
    for ordered in [body, Array::makei(8, i => body[7 - i])] {
      let rows = parse_table(
        header + "\n" + ordered.join("\n"),
        reference=false,
      )
      assert_eq(interaction_ms(rows), expected)
    }
  }
}

///|
test "interaction reports underflow instead of silently returning zero" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  for
    (corner, code) in [
      ("1e-999999999999999999999", "CELL_TOTAL_OUT_OF_RANGE"),
      ("1e-200", "UNDERFLOW_MEAN_SQUARE"),
    ] {
    let body = Array::makei(8, i => {
      let p = i / 4
      let o = i / 2 % 2
      let value = if p == 1 && o == 1 { corner } else { "0" }
      "\{p}\t\{o}\t\{i % 2 + 1}\t\{value}\tmm"
    }).join("\n")
    let rows = parse_table(header + "\n" + body, reference=false)
    let diagnostic = match analyze_interaction(rows) {
      Ok(_) => abort("expected numeric underflow")
      Err(issue) => issue.as_json().stringify()
    }
    assert_true(diagnostic.contains(code))
    if code == "CELL_TOTAL_OUT_OF_RANGE" {
      assert_true(diagnostic.contains("four_cell_contrast_total"))
    }
  }
}

///|
test "subnormal contrasts lost in division are not exact zero" {
  let header = "part\toperator\trepeat\tvalue\tunit\n"
  for corner in ["5e-324", "1e-323"] {
    for first in ["0", "-" + corner] {
      let body = Array::makei(8, i => {
        let reading = if i == 7 { corner } else if i == 6 { first } else { "0" }
        "\{i / 4}\t\{i / 2 % 2}\t\{i % 2 + 1}\t\{reading}\tmm"
      })
      for ordered in [body, Array::makei(8, i => body[7 - i])] {
        let rows = parse_table(header + ordered.join("\n"), reference=false)
        if first == "0" {
          assert_true(analyze_interaction(rows) is Err(UnderflowMeanSquare))
        } else {
          assert_eq(interaction_ms(rows), Some(0.0))
        }
      }
    }
  }
}

///|
test "opposing repeat contrasts are summed exactly before rounding" {
  let header = "part\toperator\trepeat\tvalue\tunit"
  let rows = Array::makei(8, i => {
    let p = i / 4
    let o = i / 2 % 2
    let r = i % 2 + 1
    let reading = if p * o == 0 {
      "0"
    } else if r == 1 {
      "9007199254740993"
    } else {
      "-9007199254740992"
    }
    "\{p}\t\{o}\t\{r}\t\{reading}\tmm"
  })
  for ordered in [rows, Array::makei(8, i => rows[7 - i])] {
    assert_eq(
      interaction_ms(
        parse_table(header + "\n" + ordered.join("\n"), reference=false),
      ),
      Some(0.125),
    )
  }
}

///|
fn one_nonzero_measurement(
  levels : Int32,
  value : String,
  at : Int32,
) -> Array[Row] raise AuditError {
  let records = Array::makei(levels * levels * 2, i => {
    let reading = if i == at { value } else { "0" }
    "\{i / (levels * 2)}\t\{i / 2 % levels}\t\{i % 2}\t\{reading}\tmm"
  })
  parse_table(
    "part\toperator\trepeat\tvalue\tunit\n" + records.join("\n"),
    reference=false,
  )
}

///|
test "interaction divides by its degrees of freedom before restoring large units" {
  // One nonzero observation x in p by q cells with r repeats gives x²/(p*q*r).
  for i in [0, 5, 12, 17] {
    let rows = one_nonzero_measurement(3, "3e154", i)
    guard interaction_ms(rows) is Some(ms) else {
      abort("5e307 is within range")
    }
    assert_true((ms / 1.0e307 - 5.0).abs() < 1.0e-12)
  }
  assert_true(
    analyze_interaction(one_nonzero_measurement(3, "1e156", 17))
    is Err(NonfiniteMeanSquare),
  )
}

///|
test "interaction avoids rounding each tiny squared residual to a subnormal" {
  // Compare in units of the smallest positive binary64 to avoid a loose absolute tolerance.
  let unit = @string.parse_double("5e-324")
  assert_true(unit > 0.0)
  for (value, units) in [("1e-161", 3.0), ("-1.4e-161", 5.0)] {
    for i in [0, 3, 4, 7] {
      let rows = one_nonzero_measurement(2, value, i)
      guard interaction_ms(rows) is Some(ms) else {
        abort("the final mean square is representable")
      }
      assert_eq(ms / unit, units)
    }
  }
}

///|
test "a full score can have a numeric blocker on just one side" {
  let normal = one_nonzero_measurement(2, "0", 0)
  let candidate = one_nonzero_measurement(2, "1e-162", 0)
  let reference = Array::makei(8, i => { ..normal[i], source_line: i + 1, })
  let source = "a\nb\nc\nd\ne\nf\ng\nh"
  let result = evaluate(source, reference, candidate)
  assert_eq(result.score.correct_keys, 8)
  assert_eq(result.score.issue_count, 0)
  assert_eq(result.interaction, None)
  assert_true(
    result.report.contains(
      "INTERACTION_MS unavailable: candidate=UNDERFLOW_MEAN_SQUARE",
    ),
  )
  assert_true(!result.report.contains("requires matching keys"))
  assert_true(result.report.contains("--explain-interaction"))
  let pair = compare_versions(source, reference, normal, candidate)
  assert_true(pair.contains("DELTA correct=0 denominator=8"))
  assert_true(pair.contains("candidate=UNDERFLOW_MEAN_SQUARE"))
  assert_true(!pair.contains("reference=UNDERFLOW_MEAN_SQUARE"))
  let explanation = explain_interaction(source, reference, candidate)
  assert_true(explanation.stringify().contains("UNDERFLOW_MEAN_SQUARE"))
  assert_true(!result.as_json().stringify().contains("--explain-interaction"))
}

///|
test "numeric blockers retain both sides and unchanged structural reports" {
  let tiny = one_nonzero_measurement(2, "1e-400", 1)
  let reference = Array::makei(8, i => { ..tiny[i], source_line: i + 1, })
  let source = "a\nb\nc\nd\ne\nf\ng\nh"
  let large = one_nonzero_measurement(2, "1e160", 0)
  let pair = evaluate(source, reference, large)
  assert_true(
    pair.report.contains(
      "reference=CELL_TOTAL_OUT_OF_RANGE candidate=NONFINITE_MEAN_SQUARE",
    ),
  )
  let normal = one_nonzero_measurement(2, "4", 7)
  let swapped = compare(source, reference, normal)
  assert_true(swapped.contains("reference=CELL_TOTAL_OUT_OF_RANGE"))
  assert_true(!swapped.contains("candidate=NONFINITE_MEAN_SQUARE"))
  let missing = normal.copy()
  ignore(missing.pop())
  let incomplete = compare(source, reference, missing)
  assert_true(
    incomplete.contains(
      "INTERACTION_MS unavailable: requires matching keys and complete balanced valid replicates",
    ),
  )
}
