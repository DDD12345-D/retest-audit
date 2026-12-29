///|
priv struct ModelDeclaration {
  provider : String
  model : String
  version : String
}

///|
fn read_model_declaration(
  receipt : Map[String, Json],
) -> ModelDeclaration raise AnswerError {
  guard receipt.get("provider") is Some(String(provider)) &&
    receipt.get("model") is Some(String(model)) &&
    receipt.get("model_version") is Some(String(version)) else {
    raise InvalidAnswer("verified receipt is missing a model declaration")
  }
  { provider, model, version, }
}

///|
fn ModelDeclaration::as_json(self : ModelDeclaration) -> Json {
  Json::object({
    "provider": Json::string(self.provider),
    "model": Json::string(self.model),
    "model_version": Json::string(self.version),
  })
}

///|
fn model_value_known(value : String) -> Bool {
  value != "unknown" &&
  value != "not_applicable" &&
  !invalid_required_field(value)
}

///|
fn model_declaration_differences(
  a : ModelDeclaration,
  b : ModelDeclaration,
) -> (Array[String], Array[String]) {
  let conflicts : Array[String] = []
  let unknown_fields : Array[String] = []
  for
    (name, left, right) in [
      ("provider", a.provider, b.provider),
      ("model", a.model, b.model),
      ("model_version", a.version, b.version),
    ] {
    if !model_value_known(left) || !model_value_known(right) {
      unknown_fields.push(name)
    } else if left != right {
      conflicts.push(name)
    }
  }
  (conflicts, unknown_fields)
}

///|
fn compare_model_declarations(slots : Array[LinkSlot], mode : String) -> Json {
  let counts : Map[String, (Int32, Int32)] = {
    "known_match": (0, 0),
    "known_conflict": (0, 0),
    "insufficient_information": (0, 0),
    "missing_link": (0, 0),
  }
  let trials : Array[Json] = []
  // link_slots builds one consecutive A/B pair per trial from the verified report.
  for i in 0..<(slots.length() / 2) {
    let a = slots[i * 2]
    let b = slots[i * 2 + 1]
    if a.status != "scored" || b.status != "scored" {
      continue
    }
    let (status, conflicts, unknown_fields) = match
      (a.declaration, b.declaration) {
      (Some(left), Some(right)) => {
        let (conflicts, unknown_fields) = model_declaration_differences(
          left, right,
        )
        let status = if !conflicts.is_empty() {
          "known_conflict"
        } else if !unknown_fields.is_empty() {
          "insufficient_information"
        } else {
          "known_match"
        }
        (status, conflicts, unknown_fields)
      }
      _ => ("missing_link", [], [])
    }
    let (count, keys) = counts[status]
    counts[status] = (count + 1, keys + a.reference_keys)
    trials.push(
      Json::object({
        "trial_id": Json::string(a.trial),
        "status": Json::string(status),
        "shared_reference_keys": Json::number(a.reference_keys.to_double()),
        "a": a.declaration.map(fn(d) { d.as_json() }).unwrap_or(Json::null()),
        "b": b.declaration.map(fn(d) { d.as_json() }).unwrap_or(Json::null()),
        "conflicting_fields": Json::array(conflicts.map(Json::string)),
        "unknown_fields": Json::array(unknown_fields.map(Json::string)),
      }),
    )
  }
  let totals : Map[String, Json] = Map([])
  for status, entry in counts {
    totals[status] = Json::object({
      "trials": Json::number(entry.0.to_double()),
      "shared_reference_keys": Json::number(entry.1.to_double()),
    })
  }
  Json::object({
    "mode": Json::string(mode),
    "provenance": Json::string("operator_declaration"),
    "totals": Json::object(totals),
    "trials": Json::array(trials),
  })
}
