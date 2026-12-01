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
}

///|
fn Row::key(self : Row) -> String {
  "\{self.part}/\{self.operator}/\{self.repeat}"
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
  for i in 0..<3 {
    if fields[i].is_empty() ||
      fields[i].contains("/") ||
      fields[i].contains("|") {
      raise InvalidInput("TSV line \{line}: invalid key")
    }
  }
  let unit = fields[4]
  let factor = match unit {
    "mm" => 1.0
    "cm" => 10.0
    "um" => 0.001
    _ => raise InvalidInput("TSV line \{line}: unsupported length unit")
  }
  let value = if fields[3] == "未测" {
    None
  } else {
    let v = @string.parse_double(fields[3]) catch {
      _ => raise InvalidInput("TSV line \{line}: invalid reading")
    }
    if !v.is_finite() || !(v * factor).is_finite() {
      raise InvalidInput("TSV line \{line}: nonfinite reading")
    }
    Some(v)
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
  {
    part: fields[0],
    operator: fields[1],
    repeat: fields[2],
    value,
    unit,
    mm: value.map(fn(v) { v * factor }),
    source_line,
  }
}

///|
pub fn parse_table(
  text : String,
  reference~ : Bool,
) -> Array[Row] raise AuditError {
  let lines = text.split("\n").collect()
  let expected = "part\toperator\trepeat\tvalue\tunit" +
    (if reference { "\tsource_line" } else { "" })
  if lines.is_empty() || lines[0].trim_end().to_owned() != expected {
    raise InvalidInput("unexpected TSV header")
  }
  let rows : Array[Row] = []
  for i in 1..<lines.length() {
    let line = lines[i].trim(char_set="\r").to_owned()
    if line != "" {
      rows.push(
        parse_row(
          line.split("\t").map(fn(f) { f.to_owned() }).collect(),
          reference,
          i + 1,
        ),
      )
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
    Some(v) => "\{v} \{row.unit}"
    None => "未测"
  }
}

///|
fn value_difference(expected : Row, actual : Row) -> String? {
  match (expected.mm, actual.mm) {
    (Some(a), Some(b)) if (a - b).abs() > 0.000000001 => Some("VALUE_MISMATCH")
    (Some(_), None) => Some("MISSING_MEASUREMENT")
    (None, Some(0.0)) => Some("UNMEASURED_AS_ZERO")
    (None, Some(_)) => Some("INVENTED_MEASUREMENT")
    _ => None
  }
}

///|
pub fn compare(
  source : String,
  reference : Array[Row],
  candidate : Array[Row],
) -> String raise AuditError {
  let lines = source.split("\n").collect()
  let ref_by_key : Map[String, Row] = Map([])
  let candidates : Map[String, Array[Row]] = Map([])
  let keys : Array[String] = []
  for row in reference {
    let key = row.key()
    if ref_by_key.get(key) is Some(_) {
      raise InvalidInput("duplicate reference key: \{key}")
    }
    if row.source_line < 1 ||
      row.source_line > lines.length() ||
      lines[row.source_line - 1].trim().to_owned().is_empty() {
      raise InvalidInput("invalid source line for \{key}")
    }
    ref_by_key[key] = row
    keys.push(key)
  }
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
  let output : Array[String] = []
  let mut issues = 0
  let mut equivalents = 0
  let mut keys_agree = true
  for key in keys {
    let expected = ref_by_key.get(key)
    let actual = candidates.get(key).unwrap_or([])
    let evidence = match expected {
      Some(row) =>
        "line=\{row.source_line} | \{lines[row.source_line - 1].trim_end().to_owned()}"
      None => "line=- | no matching reference row"
    }
    if actual.length() > 1 {
      output.push("DUPLICATE_KEY \{key} count=\{actual.length()} | \{evidence}")
      issues += 1
      keys_agree = false
    }
    match (expected, actual.length()) {
      (Some(row), 0) => {
        output.push(
          "MISSING_ROW \{key} expected=\{show_reading(row)} | \{evidence}",
        )
        issues += 1
        keys_agree = false
      }
      (None, _) => {
        output.push("EXTRA_ROW \{key} | \{evidence}")
        issues += 1
        keys_agree = false
      }
      (Some(row), 1) => {
        let other = actual[0]
        match value_difference(row, other) {
          Some(code) => {
            output.push(
              "\{code} \{key} expected=\{show_reading(row)} got=\{show_reading(other)} | \{evidence}",
            )
            issues += 1
          }
          None =>
            if row.unit != other.unit && row.mm is Some(_) {
              output.push(
                "UNIT_EQUIVALENT \{key} expected=\{show_reading(row)} got=\{show_reading(other)} | \{evidence}",
              )
              equivalents += 1
            }
        }
      }
      _ => ()
    }
  }
  output.push(
    "SUMMARY reference=\{reference.length()} candidate=\{candidate.length()} issues=\{issues} unit_equivalent=\{equivalents}",
  )
  match (keys_agree, interaction_ms(reference), interaction_ms(candidate)) {
    (true, Some(a), Some(b)) =>
      output.push("INTERACTION_MS reference=\{a} candidate=\{b} unit=mm^2")
    _ =>
      output.push(
        "INTERACTION_MS unavailable: requires matching keys and complete balanced valid replicates",
      )
  }
  output.join("\n")
}
