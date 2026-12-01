///|
fn Score::line(self : Score, label : String) -> String {
  let distinct = self.bad_reference_keys + self.extra_keys
  "SCORE \{label} correct=\{self.correct_keys}/\{self.reference_keys} issues=\{self.issue_count} bad_keys=\{distinct} bad_reference_keys=\{self.bad_reference_keys} extra_keys=\{self.extra_keys} correct_unmeasured=\{self.correct_unmeasured} correct_true_zero=\{self.correct_true_zero}"
}

///|
pub fn compare_versions(
  source : String,
  reference : Array[Row],
  first : Array[Row],
  second : Array[Row],
) -> String raise AuditError {
  let a = evaluate(source, reference, first)
  let b = evaluate(source, reference, second)
  render_pair(a, b)
}

///|
fn render_pair(a : Evaluation, b : Evaluation) -> String {
  let delta = b.score.correct_keys - a.score.correct_keys
  let output = [
    a.score.line("A"),
    b.score.line("B"),
    "DELTA correct=\{delta} denominator=\{a.score.reference_keys}",
  ]
  let (fixed, regressed) = changes(a, b)
  for key in fixed {
    output.push("FIXED \{key}")
  }
  for key in regressed {
    output.push("REGRESSED \{key}")
  }
  output.push("DETAIL A")
  output.push(a.report)
  output.push("DETAIL B")
  output.push(b.report)
  output.join("\n")
}

///|
fn changes(a : Evaluation, b : Evaluation) -> (Array[String], Array[String]) {
  let a_keys : Map[String, Bool] = Map([])
  let b_keys : Map[String, Bool] = Map([])
  for key in a.bad_keys {
    a_keys[key] = true
  }
  for key in b.bad_keys {
    b_keys[key] = true
  }
  (
    a.bad_keys.filter(fn(key) { b_keys.get(key) is None }),
    b.bad_keys.filter(fn(key) { a_keys.get(key) is None }),
  )
}
