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
  let prepared = prepare_reference(source, reference)
  render_pair(prepared.evaluate(first), prepared.evaluate(second))
}

///|
fn render_pair(a : Evaluation, b : Evaluation) -> String {
  let delta = b.score.correct_keys - a.score.correct_keys
  let output = [
    a.score.line("A"),
    b.score.line("B"),
    "DELTA correct=\{delta} denominator=\{a.score.reference_keys}",
  ]
  let (fixed, regressed, removed, added) = changes(a, b)
  for key in fixed {
    output.push("FIXED \{key}")
  }
  for key in regressed {
    output.push("REGRESSED \{key}")
  }
  for key in removed {
    output.push("EXTRA_REMOVED \{key}")
  }
  for key in added {
    output.push("EXTRA_ADDED \{key}")
  }
  output.push("DETAIL A")
  output.push(a.report)
  output.push("DETAIL B")
  output.push(b.report)
  output.join("\n")
}

///|
fn changes(
  a : Evaluation,
  b : Evaluation,
) -> (Array[String], Array[String], Array[String], Array[String]) {
  let a_keys : Map[String, Bool] = Map([])
  let b_keys : Map[String, Bool] = Map([])
  for key in a.bad_keys {
    a_keys[key] = true
  }
  for key in b.bad_keys {
    b_keys[key] = true
  }
  let extras : Map[String, Bool] = Map([])
  for f in a.findings {
    if f.expected is None {
      extras[f.key] = true
    }
  }
  for f in b.findings {
    if f.expected is None {
      extras[f.key] = true
    }
  }
  let gone = a.bad_keys.filter(fn(key) { b_keys.get(key) is None })
  let new_errors = b.bad_keys.filter(fn(key) { a_keys.get(key) is None })
  (
    gone.filter(fn(key) { extras.get(key) is None }),
    new_errors.filter(fn(key) { extras.get(key) is None }),
    gone.filter(fn(key) { extras.get(key) is Some(_) }),
    new_errors.filter(fn(key) { extras.get(key) is Some(_) }),
  )
}
