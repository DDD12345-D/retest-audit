///|
fn Score::as_json(self : Score) -> Json {
  Json::object({
    "reference_keys": Json::number(self.reference_keys.to_double()),
    "correct_keys": Json::number(self.correct_keys.to_double()),
    "issue_count": Json::number(self.issue_count.to_double()),
    "bad_reference_keys": Json::number(self.bad_reference_keys.to_double()),
    "bad_key_count": Json::number(
      (self.bad_reference_keys + self.extra_keys).to_double(),
    ),
    "extra_keys": Json::number(self.extra_keys.to_double()),
    "correct_unmeasured": Json::number(self.correct_unmeasured.to_double()),
    "correct_true_zero": Json::number(self.correct_true_zero.to_double()),
    "unit_equivalent": Json::number(self.unit_equivalent.to_double()),
  })
}

///|
fn reading_json(row : Row?) -> Json {
  match row {
    None => Json::null()
    Some(row) =>
      Json::object({
        "value": row.value
        .map(fn(value) { Json::number(value, repr?=row.reading_repr) })
        .unwrap_or(Json::null()),
        "unit": Json::string(row.unit),
      })
  }
}

///|
fn Finding::as_json(self : Finding) -> Json {
  let evidence = match (self.expected, self.source_text) {
    (Some(row), Some(text)) =>
      Json::object({
        "line": Json::number(row.source_line.to_double()),
        "text": Json::string(text),
      })
    _ => Json::null()
  }
  Json::object({
    "code": Json::string(self.code),
    "key": Json::string(self.key),
    "evidence": evidence,
    "candidate_count": Json::number(self.candidate_count.to_double()),
    "expected": reading_json(self.expected),
    "actual": reading_json(self.actual),
  })
}

///|
pub fn Evaluation::as_json(self : Evaluation) -> Json {
  let interaction = match self.interaction {
    Some((a, b)) =>
      Json::object({
        "reference": Json::number(a),
        "candidate": Json::number(b),
        "unit": Json::string("mm^2"),
      })
    None => Json::null()
  }
  Json::object({
    "score": self.score.as_json(),
    "candidate_rows": Json::number(self.candidate_rows.to_double()),
    "bad_keys": Json::array(self.bad_keys.map(Json::string)),
    "findings": Json::array(self.findings.map(fn(f) { f.as_json() })),
    "interaction_ms": interaction,
  })
}

///|
fn Evaluation::findings_by_key(
  self : Evaluation,
) -> Map[String, Array[Finding]] {
  let indexed : Map[String, Array[Finding]] = Map([])
  for finding in self.findings {
    match indexed.get(finding.key) {
      Some(items) => items.push(finding)
      None => indexed[finding.key] = [finding]
    }
  }
  indexed
}

///|
fn key_has_reference(
  indexed : Map[String, Array[Finding]],
  key : String,
) -> Bool {
  indexed[key][0].expected is Some(_)
}

///|
/// Compare two evaluations of the same reference. Report changes to reference
/// keys separately from extra keys, with the original finding evidence.
pub fn Evaluation::pair_key_changes_json(
  a : Evaluation,
  b : Evaluation,
) -> Json {
  let (fixed, regressed, _, _) = changes(a, b)
  let a_findings = a.findings_by_key()
  let b_findings = b.findings_by_key()
  let describe = fn(key : String) {
    Json::object({
      "key": Json::string(key),
      "a_findings": Json::array(
        a_findings.get(key).unwrap_or([]).map(fn(f) { f.as_json() }),
      ),
      "b_findings": Json::array(
        b_findings.get(key).unwrap_or([]).map(fn(f) { f.as_json() }),
      ),
    })
  }
  let a_extra = a.bad_keys.filter(fn(key) {
    !key_has_reference(a_findings, key)
  })
  let b_extra = b.bad_keys.filter(fn(key) {
    !key_has_reference(b_findings, key)
  })
  Json::object({
    "fixed_keys": Json::array(
      fixed.filter(fn(key) { key_has_reference(a_findings, key) }).map(describe),
    ),
    "regressed_keys": Json::array(
      regressed
      .filter(fn(key) { key_has_reference(b_findings, key) })
      .map(describe),
    ),
    "extra_keys": Json::object({
      "a": Json::array(a_extra.map(describe)),
      "b": Json::array(b_extra.map(describe)),
    }),
  })
}

///|
pub fn compare_batch_json(trials : Array[Trial]) -> Json raise AuditError {
  let (results, a_total, b_total) = evaluate_batch(trials)
  let entries = results.map(fn(result) {
    let (id, a, b) = result
    let (fixed, regressed, removed, added) = changes(a, b)
    Json::object({
      "trial_id": Json::string(id),
      "a": a.as_json(),
      "b": b.as_json(),
      "delta_correct": Json::number(
        (b.score.correct_keys - a.score.correct_keys).to_double(),
      ),
      "fixed_keys": Json::array(fixed.map(Json::string)),
      "regressed_keys": Json::array(regressed.map(Json::string)),
      "extra_removed": Json::array(removed.map(Json::string)),
      "extra_added": Json::array(added.map(Json::string)),
    })
  })
  Json::object({
    "schema_version": Json::number(1.0),
    "denominator": Json::string("sum_reference_keys"),
    "trials": Json::array(entries),
    "totals": Json::object({
      "a": a_total.as_json(),
      "b": b_total.as_json(),
      "delta_correct": Json::number(
        (b_total.correct_keys - a_total.correct_keys).to_double(),
      ),
    }),
  })
}
