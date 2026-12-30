///|
fn interaction_cell(part : String, operator : String) -> Json {
  Json::object({
    "part": Json::string(part),
    "operator": Json::string(operator),
  })
}

///|
fn interaction_row_issue(code : String, row : Row) -> Json {
  Json::object({
    "code": Json::string(code),
    "part": Json::string(row.part),
    "operator": Json::string(row.operator),
    "repeat": Json::string(row.repeat),
    "source_line": if row.source_line > 0 {
      Json::number(row.source_line.to_double())
    } else {
      Json::null()
    },
  })
}

///|
fn InteractionIssue::code(self : InteractionIssue) -> String {
  match self {
    EmptyRows => "EMPTY_ROWS"
    Unmeasured(_) => "UNMEASURED"
    DuplicateRepeat(_) => "DUPLICATE_REPEAT"
    TooFewLevels(_, _) => "TOO_FEW_LEVELS"
    MissingCrossing(_, _) => "MISSING_CROSSING"
    RepeatSetMismatch(_, _, _, _, _) => "REPEAT_SET_MISMATCH"
    TooFewRepeats(_, _) => "TOO_FEW_REPEATS"
    NonfiniteMeanSquare => "NONFINITE_MEAN_SQUARE"
    UnderflowMeanSquare => "UNDERFLOW_MEAN_SQUARE"
    ContrastOutOfRange(_, _, _) => "CONTRAST_OUT_OF_RANGE"
    CellTotalOutOfRange(_, _) => "CELL_TOTAL_OUT_OF_RANGE"
  }
}

///|
// Keep the original wording for structural failures and name numeric
// failures by side. A complete balanced table can still be out of range.
fn interaction_summary(
  reference : Array[Row],
  candidate : Array[Row],
  key_mismatch : Bool,
) -> ((Double, Double)?, String) {
  let unavailable = "INTERACTION_MS unavailable: requires matching keys and complete balanced valid replicates"
  if key_mismatch {
    return (None, unavailable)
  }
  let a = analyze_interaction(reference)
  let b = analyze_interaction(candidate)
  if a is Ok(x) && b is Ok(y) {
    return (
      Some((x, y)),
      "INTERACTION_MS reference=\{x} candidate=\{y} unit=mm^2",
    )
  }
  let issues : Array[String] = []
  let mut numeric = false
  for (side, result) in [("reference", a), ("candidate", b)] {
    if result is Err(issue) {
      match issue {
        NonfiniteMeanSquare
        | UnderflowMeanSquare
        | ContrastOutOfRange(_, _, _)
        | CellTotalOutOfRange(_, _) => numeric = true
        _ => ()
      }
      issues.push("\{side}=\{issue.code()}")
    }
  }
  if numeric {
    (
      None,
      "INTERACTION_MS unavailable: " +
      issues.join(" ") +
      " (see --explain-interaction)",
    )
  } else {
    (None, unavailable)
  }
}

///|
fn InteractionIssue::as_json(self : InteractionIssue) -> Json {
  let code = self.code()
  match self {
    EmptyRows => Json::object({ "code": Json::string(code) })
    Unmeasured(row) => interaction_row_issue(code, row)
    DuplicateRepeat(row) => interaction_row_issue(code, row)
    TooFewLevels(parts, operators) =>
      Json::object({
        "code": Json::string(code),
        "parts": Json::number(parts.to_double()),
        "operators": Json::number(operators.to_double()),
      })
    MissingCrossing(part, operator) =>
      Json::object({
        "code": Json::string(code),
        "cell": interaction_cell(part, operator),
      })
    RepeatSetMismatch(part, operator, template, expected, actual) =>
      Json::object({
        "code": Json::string(code),
        "cell": interaction_cell(part, operator),
        "template_cell": interaction_cell(template.part, template.operator),
        "expected_repeats": Json::array(expected.map(Json::string)),
        "actual_repeats": Json::array(actual.map(Json::string)),
      })
    TooFewRepeats(row, repeats) =>
      Json::object({
        "code": Json::string(code),
        "cell": interaction_cell(row.part, row.operator),
        "repeats": Json::number(repeats.to_double()),
      })
    NonfiniteMeanSquare => Json::object({ "code": Json::string(code) })
    UnderflowMeanSquare => Json::object({ "code": Json::string(code) })
    ContrastOutOfRange(part, operator, repeat) =>
      Json::object({
        "code": Json::string(code),
        "cell": interaction_cell(part, operator),
        "repeat": Json::string(repeat),
      })
    CellTotalOutOfRange(part, operator) =>
      Json::object({
        "code": Json::string(code),
        "cell_scope": Json::string("four_cell_contrast_total"),
        "cell": interaction_cell(part, operator),
      })
  }
}

///|
fn interaction_side(result : Result[Double, InteractionIssue]) -> Json {
  let (value, issue) = match result {
    Ok(value) => (Json::number(value), Json::null())
    Err(issue) => (Json::null(), issue.as_json())
  }
  Json::object({ "mean_square": value, "issue": issue })
}

///|
/// Explain why a pair can or cannot be compared, with each side's first
/// design or numeric blocker and any key mismatches from normal scoring.
pub fn explain_interaction(
  source : String,
  reference : Array[Row],
  candidate : Array[Row],
) -> Json raise AuditError {
  let evaluation = evaluate(source, reference, candidate)
  let key_problems = evaluation.findings.filter(fn(f) {
    f.blocks_interaction_comparison()
  })
  let (a, b) = match evaluation.interaction {
    Some((a, b)) => (Ok(a), Ok(b))
    None => (analyze_interaction(reference), analyze_interaction(candidate))
  }
  Json::object({
    "schema_version": Json::number(1.0),
    "comparable": Json::boolean(evaluation.interaction is Some(_)),
    "unit": Json::string("mm^2"),
    "comparison_issue": if key_problems.is_empty() {
      Json::null()
    } else {
      Json::object({
        "code": Json::string("KEY_MISMATCH"),
        "findings": Json::array(key_problems.map(fn(f) { f.as_json() })),
      })
    },
    "reference": interaction_side(a),
    "candidate": interaction_side(b),
  })
}
