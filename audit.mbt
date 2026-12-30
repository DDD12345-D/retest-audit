///|
pub suberror AuditError {
  InvalidInput(String)
}

///|
pub struct Row {
  part : String
  operator : String
  repeat : String
  value : Double?
  unit : String
  mm : Double?
  source_line : Int32
  source_quote : String?
  priv exact_mm : DecimalReading?
  priv reading_repr : String?
}

///|
fn Row::key(self : Row) -> String {
  "\{self.part}/\{self.operator}/\{self.repeat}"
}

///|
/// Exact keyed identity in mm for grouping and disclosure checks.
/// No tolerance or Double rounding. The three key fields exclude tabs and LF.
pub fn Row::exact_identity(self : Row) -> String {
  let value = match self.exact_mm {
    None => "missing"
    Some(x) if x.coefficient.is_zero() => "0"
    Some(x) => {
      let digits = x.coefficient.to_string()
      let significant = digits.trim_end(char_set="0").to_owned()
      let exp = x.exponent +
        @bigint.BigInt::from_int(digits.length() - significant.length())
      "\{significant}e\{exp}"
    }
  }
  "\{self.part}\t\{self.operator}\t\{self.repeat}\t\{value}\tmm"
}

///|
fn make_row(
  part : String,
  operator : String,
  repeat : String,
  reading : (Double, String)?,
  unit : String,
  source_line : Int32,
  location : String,
) -> Row raise AuditError {
  for key in [part, operator, repeat] {
    if key.iter().all(Char::is_whitespace) ||
      key.contains("/") ||
      key.contains("|") ||
      key.contains("\r") ||
      key.contains("\n") ||
      key.contains("\t") {
      raise InvalidInput("\{location}: invalid key")
    }
  }
  let (factor, scale) = match unit {
    "mm" => (1.0, 0)
    "cm" => (10.0, 1)
    "um" => (0.001, -3)
    _ => raise InvalidInput("\{location}: unsupported length unit")
  }
  let value = reading.map(fn(pair) { pair.0 })
  let (exact_mm, reading_repr) = match reading {
    None => (None, None)
    Some((v, lexeme)) => {
      if !v.is_finite() || !(v * factor).is_finite() {
        raise InvalidInput("\{location}: nonfinite reading")
      }
      let exact = parse_decimal_reading(lexeme) catch {
        _ => raise InvalidInput("\{location}: invalid decimal reading")
      }
      let rendered = Json::number(v).stringify()
      let displayed = parse_decimal_reading(rendered) catch {
        _ => raise InvalidInput("\{location}: invalid decimal rendering")
      }
      let repr = if decimal_pair_sign(exact, displayed.opposite()) == 0 {
        None
      } else {
        Some(
          if exact.exponent.is_zero() {
            exact.coefficient.to_string()
          } else {
            "\{exact.coefficient}e\{exact.exponent}"
          },
        )
      }
      (
        Some({
          ..exact,
          exponent: exact.exponent + @bigint.BigInt::from_int(scale),
        }),
        repr,
      )
    }
  }
  {
    part,
    operator,
    repeat,
    value,
    unit,
    mm: value.map(fn(v) { v * factor }),
    source_line,
    source_quote: None,
    exact_mm,
    reading_repr,
  }
}

///|
fn parse_row(
  fields : Array[String],
  reference : Bool,
  line : Int32,
) -> Row raise AuditError {
  if fields.length() != (if reference { 6 } else { 5 }) {
    raise InvalidInput("TSV line \{line}: wrong column count")
  }
  let value = if fields[3] == "未测" {
    None
  } else {
    let v = @string.parse_double(fields[3]) catch {
      _ => raise InvalidInput("TSV line \{line}: invalid reading")
    }
    Some((v, fields[3]))
  }
  let source_line = if reference {
    let n = @string.parse_int(fields[5]) catch {
      _ => raise InvalidInput("TSV line \{line}: invalid source line")
    }
    if n < 1 {
      raise InvalidInput("TSV line \{line}: invalid source line")
    }
    n
  } else {
    0
  }
  make_row(
    fields[0],
    fields[1],
    fields[2],
    value,
    fields[4],
    source_line,
    "TSV line \{line}",
  )
}

///|
pub fn parse_table(
  text : String,
  reference~ : Bool,
) -> Array[Row] raise AuditError {
  let lines = text
    .strip_prefix("\u{FEFF}")
    .unwrap_or(text[:])
    .to_owned()
    .replace_all(old="\r\n", new="\n")
    .split("\n")
    .collect()
  let expected = "part\toperator\trepeat\tvalue\tunit" +
    (if reference { "\tsource_line" } else { "" })
  let header = if lines.is_empty() { "" } else { lines[0].to_owned() }
  let quoted = reference && header == expected + "\tsource_quote"
  if header != expected && !quoted {
    raise InvalidInput("unexpected TSV header")
  }
  let rows : Array[Row] = []
  for i in 1..<lines.length() {
    let line = lines[i]
    if line != "" {
      let fields = line.split("\t").map(fn(f) { f.to_owned() }).collect()
      // A bare CR may be part of quoted source text, never a record separator.
      for index, field in fields {
        if field.contains("\r") && !(quoted && index == 6) {
          raise InvalidInput("TSV line \{i + 1}: unexpected carriage return")
        }
      }
      if quoted {
        if fields.length() != 7 || fields[6].iter().all(Char::is_whitespace) {
          raise InvalidInput(
            "TSV line \{i + 1}: expected a nonempty source_quote",
          )
        }
        let quote = fields[6]
        let row = parse_row(Array::makei(6, n => fields[n]), reference, i + 1)
        rows.push({ ..row, source_quote: Some(quote), })
      } else {
        rows.push(parse_row(fields, reference, i + 1))
      }
    }
  }
  if reference && rows.is_empty() {
    raise InvalidInput("empty reference")
  }
  rows
}

///|
fn show_reading(row : Row) -> String {
  match row.value {
    Some(v) => "\{row.reading_repr.unwrap_or(v.to_string())} \{row.unit}"
    None => "未测"
  }
}

///|
fn value_difference(expected : Row, actual : Row) -> String? {
  match (expected.exact_mm, actual.exact_mm) {
    (Some(a), Some(b)) if exceeds_mm_tolerance(a, b) => Some("VALUE_MISMATCH")
    (Some(_), None) => Some("MISSING_MEASUREMENT")
    (None, Some(b)) if b.coefficient.is_zero() => Some("UNMEASURED_AS_ZERO")
    (None, Some(_)) => Some("INVENTED_MEASUREMENT")
    _ => None
  }
}

///| Counts for one candidate. The denominator is the number of reference

///|
/// keys, including explicit unmeasured records.
pub struct Score {
  reference_keys : Int32
  correct_keys : Int32
  issue_count : Int32
  bad_reference_keys : Int32
  extra_keys : Int32
  correct_unmeasured : Int32
  correct_true_zero : Int32
  unit_equivalent : Int32
}

///|
pub struct Evaluation {
  score : Score
  bad_keys : Array[String]
  findings : Array[Finding]
  candidate_rows : Int32
  interaction : (Double, Double)?
  report : String
}

///|
pub struct Finding {
  code : String
  key : String
  expected : Row?
  actual : Row?
  source_text : String?
  candidate_count : Int32
}

///|
fn Finding::line(self : Finding) -> String {
  let start = "\{self.code} \{self.key}"
  let detail = if self.code == "DUPLICATE_KEY" {
    " count=\{self.candidate_count}"
  } else {
    match (self.expected, self.actual) {
      (Some(expected), Some(actual)) =>
        " expected=\{show_reading(expected)} got=\{show_reading(actual)}"
      (Some(expected), None) => " expected=\{show_reading(expected)}"
      _ => ""
    }
  }
  let evidence = match (self.expected, self.source_text) {
    (Some(row), Some(text)) => "line=\{row.source_line} | \{text}"
    _ => "line=- | no matching reference row"
  }
  start + detail + " | " + evidence
}

///|
fn Finding::blocks_interaction_comparison(self : Finding) -> Bool {
  self.code == "DUPLICATE_KEY" ||
  self.code == "MISSING_ROW" ||
  self.code == "EXTRA_ROW"
}

///|
fn evidence_line(
  lines : Array[StringView],
  row : Row,
) -> String raise AuditError {
  let key = row.key()
  if row.source_line < 1 || row.source_line > lines.length() {
    raise InvalidInput("invalid source line for \{key}")
  }
  let line = lines[row.source_line - 1]
  // Ignore one file signature only for the first line's blankness check.
  // Keep the original line for literal quotations and evidence reports.
  let content = if row.source_line == 1 {
    line.strip_prefix("\u{FEFF}").unwrap_or(line)
  } else {
    line
  }
  if content.iter().all(Char::is_whitespace) {
    raise InvalidInput("invalid source line for \{key}")
  }
  let text = line.to_owned()
  if row.source_quote is Some(quote) && !text.contains(quote) {
    raise InvalidInput(
      "source quote not found at line \{row.source_line} for \{key}",
    )
  }
  text
}

///|
fn index_reference(
  source : String,
  reference : Array[Row],
) -> Map[String, (Row, String)] raise AuditError {
  if reference.is_empty() {
    raise InvalidInput("empty reference")
  }
  let text = source.replace_all(old="\r\n", new="\n")
  let lines = text.split("\n").collect()
  let index : Map[String, (Row, String)] = Map([])
  for row in reference {
    let key = row.key()
    if index.get(key) is Some(_) {
      raise InvalidInput("duplicate reference key: \{key}")
    }
    index[key] = (row, evidence_line(lines, row))
  }
  index
}

///|
pub fn validate_reference(
  source : String,
  reference : Array[Row],
) -> Unit raise AuditError {
  ignore(index_reference(source, reference))
}

///|
pub fn show_evidence(
  source : String,
  reference : Array[Row],
  key : String,
) -> String raise AuditError {
  let index = index_reference(source, reference)
  guard index.get(key) is Some((row, text)) else {
    raise InvalidInput("reference key not found: \{key}")
  }
  "EVIDENCE \{key} | line=\{row.source_line} | \{text}"
}

///|
/// Prepared only for one comparison. The two answers share the reference
/// evidence and its statistic. Findings and candidate statistics stay separate.
priv struct ScoringReference {
  rows : Array[Row]
  by_key : Map[String, (Row, String)]
  mut interaction : Result[Double, InteractionIssue]?
}

///|
fn prepare_reference(
  source : String,
  rows : Array[Row],
) -> ScoringReference raise AuditError {
  { rows, by_key: index_reference(source, rows), interaction: None, }
}

///|
fn ScoringReference::analyze(
  self : ScoringReference,
) -> Result[Double, InteractionIssue] {
  if self.interaction is Some(cached) {
    return cached
  }
  let result = analyze_interaction(self.rows)
  self.interaction = Some(result)
  result
}

///|
pub fn evaluate(
  source : String,
  reference : Array[Row],
  candidate : Array[Row],
) -> Evaluation raise AuditError {
  prepare_reference(source, reference).evaluate(candidate)
}

///|
fn ScoringReference::evaluate(
  self : ScoringReference,
  candidate : Array[Row],
) -> Evaluation {
  let reference = self.rows
  let ref_by_key = self.by_key
  let candidates : Map[String, Array[Row]] = Map([])
  let keys = ref_by_key.keys().collect()
  for row in candidate {
    let key = row.key()
    match candidates.get(key) {
      Some(rows) => rows.push(row)
      None => {
        candidates[key] = [row]
        if ref_by_key.get(key) is None {
          keys.push(key)
        }
      }
    }
  }
  keys.sort()
  let findings : Array[Finding] = []
  let mut issues = 0
  let mut equivalents = 0
  let mut bad_reference_keys = 0
  let mut extra_keys = 0
  let mut correct_unmeasured = 0
  let mut correct_true_zero = 0
  let bad_keys : Array[String] = []
  for key in keys {
    let evidence = ref_by_key.get(key)
    let expected = evidence.map(fn(entry) { entry.0 })
    let actual = candidates.get(key).unwrap_or([])
    let before = issues
    let source_text = evidence.map(fn(entry) { entry.1 })
    let describe = fn(code : String, value : Row?) {
      findings.push({
        code,
        key,
        expected,
        actual: value,
        source_text,
        candidate_count: actual.length(),
      })
    }
    if actual.length() > 1 {
      describe("DUPLICATE_KEY", None)
      issues += 1
    }
    match (expected, actual.length()) {
      (Some(_), 0) => {
        describe("MISSING_ROW", None)
        issues += 1
      }
      (None, _) => {
        describe(
          "EXTRA_ROW",
          if actual.length() == 1 {
            Some(actual[0])
          } else {
            None
          },
        )
        issues += 1
        extra_keys += 1
      }
      (Some(row), 1) => {
        let other = actual[0]
        match value_difference(row, other) {
          Some(code) => {
            describe(code, Some(other))
            issues += 1
          }
          None => {
            match (row.exact_mm, other.exact_mm) {
              (None, None) => correct_unmeasured += 1
              (Some(a), Some(b)) if a.coefficient.is_zero() &&
                b.coefficient.is_zero() => correct_true_zero += 1
              _ => ()
            }
            if row.unit != other.unit &&
              (row.exact_mm, other.exact_mm) is (Some(a), Some(b)) &&
              decimal_pair_sign(a, b.opposite()) == 0 {
              describe("UNIT_EQUIVALENT", Some(other))
              equivalents += 1
            }
          }
        }
      }
      _ => ()
    }
    if issues != before {
      bad_keys.push(key)
      if expected is Some(_) {
        bad_reference_keys += 1
      }
    }
  }
  let output = findings.map(fn(finding) { finding.line() })
  output.push(
    "SUMMARY reference=\{reference.length()} candidate=\{candidate.length()} issues=\{issues} unit_equivalent=\{equivalents}",
  )
  let (interaction, line) = interaction_summary(
    self,
    candidate,
    findings.any(fn(f) { f.blocks_interaction_comparison() }),
  )
  output.push(line)
  {
    score: {
      reference_keys: reference.length(),
      correct_keys: reference.length() - bad_reference_keys,
      issue_count: issues,
      bad_reference_keys,
      extra_keys,
      correct_unmeasured,
      correct_true_zero,
      unit_equivalent: equivalents,
    },
    bad_keys,
    findings,
    candidate_rows: candidate.length(),
    interaction,
    report: output.join("\n"),
  }
}

///|
pub fn compare(
  source : String,
  reference : Array[Row],
  candidate : Array[Row],
) -> String raise AuditError {
  evaluate(source, reference, candidate).report
}
