///|
fn check_blind_attempt(
  cohort : BlindCohort,
  freeze : String,
  report : String,
  usage_path : String,
  call_id : String,
  request : String,
  metadata : String,
  receipt_path : String,
  replay : String?,
) -> String raise AnswerError {
  let usage = read_saved_file(usage_path, "usage TSV")
  let calls = load_blind_usage(cohort, usage.content)
  guard calls.iter().find_first(fn(call) { call.id == call_id })
    is Some(selected) else {
    raise InvalidAnswer("call_id was not found in the usage ledger")
  }
  if selected.status != "success" {
    raise InvalidAnswer(
      "usage TSV line \{selected.line}: scored call must be successful",
    )
  }
  let receipt = blind_response_receipt(
    cohort,
    freeze,
    selected.trial,
    selected.variant,
    request,
    metadata,
    Some(receipt_path),
  )
  guard receipt is Object(fields) &&
    fields.get("call_id") is Some(String(bound_id)) &&
    bound_id == call_id else {
    raise InvalidAnswer("response receipt must name the selected call_id")
  }
  let archived = read_saved_file(report, "blind report")
  let (verified, _) = score_blind_cohort(cohort, freeze, Some(archived))
  let scored = @json.parse(verified) catch {
    _ => raise InvalidAnswer("cannot interpret the verified blind report")
  }
  guard scored is Object(root) && root.get("trials") is Some(Array(trials)) else {
    raise InvalidAnswer("cannot interpret the verified blind report")
  }
  let matches = trials
    .iter()
    .any(fn(trial) {
      match trial {
        Object(row) =>
          row.get("trial_id") == Some(Json::string(selected.trial)) &&
          row.get(selected.variant) is Some(Object(slot)) &&
          slot.get("status") == Some(Json::string("scored")) &&
          slot.get("sha256") == fields.get("response_sha256") &&
          row.get("request_sha256") is Some(Object(requests)) &&
          requests.get(selected.variant) == fields.get("request_sha256")
        _ => false
      }
    })
  if !matches {
    raise InvalidAnswer(
      "receipt does not match a scored response in the verified report",
    )
  }
  let attempts = calls.filter(fn(call) {
    call.trial == selected.trial && call.variant == selected.variant
  })
  let link_fields : Map[String, Json] = {
    "schema_version": Json::number(1.0),
    "usage_sha256": Json::string(usage.sha256),
    "selected_call": selected.as_json(),
    "receipt": receipt,
    "slot_attempts": Json::array(attempts.map(fn(call) { call.as_json() })),
  }
  let legacy = Json::object(link_fields).stringify()
  link_fields["schema_version"] = Json::number(2.0)
  link_fields["score_report_sha256"] = Json::string(archived.sha256)
  let result = Json::object(link_fields).stringify()
  if replay is Some(path) {
    let saved = read_saved_file(path, "attempt link report").content
      .trim_end()
      .to_owned()
    if saved == legacy {
      return legacy
    }
    if saved != result {
      raise InvalidAnswer(
        "attempt link report does not match the verified artifacts and usage ledger",
      )
    }
  }
  result
}
