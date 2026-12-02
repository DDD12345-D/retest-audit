///|
fn required_string(
  object : Map[String, Json],
  field : String,
  location : String,
) -> String raise AuditError {
  guard object.get(field) is Some(String(value)) else {
    raise InvalidInput("\{location}: \{field} must be a string")
  }
  value
}

///|
/// Read the project's version 1 raw JSON answer without deduplicating or
/// rewriting records. JSON null denotes an explicitly unmeasured value.
pub fn parse_json_answer(text : String) -> Array[Row] raise AuditError {
  let input = @json.parse(
    text,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    _ => raise InvalidInput("invalid answer JSON or repeated object member")
  }
  guard input is Object(root) &&
    root.length() == 2 &&
    root.get("schema_version") is Some(Number(1.0, ..)) &&
    root.get("records") is Some(Array(records)) else {
    raise InvalidInput(
      "answer JSON must contain only schema_version 1 and a records array",
    )
  }
  let rows : Array[Row] = []
  for i in 0..<records.length() {
    let location = "answer JSON record \{i + 1}"
    guard records[i] is Object(record) && record.length() == 5 else {
      raise InvalidInput(
        "\{location}: expected exactly part, operator, repeat, value and unit",
      )
    }
    let part = required_string(record, "part", location)
    let operator = required_string(record, "operator", location)
    let repeat = required_string(record, "repeat", location)
    let unit = required_string(record, "unit", location)
    let value = match record.get("value") {
      Some(Number(v, repr~)) => Some((v, repr.unwrap_or(v.to_string())))
      Some(Null) => None
      _ => raise InvalidInput("\{location}: value must be a number or null")
    }
    rows.push(make_row(part, operator, repeat, value, unit, 0, location))
  }
  rows
}
