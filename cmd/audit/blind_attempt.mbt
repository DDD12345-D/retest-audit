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
  let score = read_verified_blind_score(cohort, freeze, report)
  let archived_link = match replay {
    Some(path) => Some(read_saved_file(path, "attempt link report"))
    None => None
  }
  let file = read_saved_file(usage_path, "usage TSV")
  let usage = UsageSnapshot::parse(cohort, file)
  verify_blind_attempt(
    cohort, freeze, score, usage, call_id, request, metadata, receipt_path, archived_link,
  )
}

///|
priv struct VerifiedBlindScore {
  complete : Bool
  archive : SavedFile
  freeze_sha256 : Json
  trials : Array[Json]
}

///|
fn read_verified_blind_score(
  cohort : BlindCohort,
  freeze : String,
  report : String,
) -> VerifiedBlindScore raise AnswerError {
  let archive = read_saved_file(report, "blind report")
  let (verified, complete) = score_blind_cohort(cohort, freeze, Some(archive))
  let scored = @json.parse(verified) catch {
    _ => raise InvalidAnswer("cannot interpret the verified blind report")
  }
  guard scored is Object(root) &&
    root.get("trials") is Some(Array(trials)) &&
    root.get("freeze_sha256") is Some(freeze_sha256) else {
    raise InvalidAnswer("cannot interpret the verified blind report")
  }
  { archive, freeze_sha256, trials, complete, }
}

///|
/// The file and its parsed calls always refer to the same byte snapshot.
priv struct UsageSnapshot {
  file : SavedFile
  calls : Array[UsageCall]
}

///|
fn UsageSnapshot::parse(
  cohort : BlindCohort,
  file : SavedFile,
) -> UsageSnapshot raise AnswerError {
  { file, calls: load_blind_usage(cohort, file.content), }
}

///|
fn verify_blind_attempt(
  cohort : BlindCohort,
  freeze : String,
  score : VerifiedBlindScore,
  usage : UsageSnapshot,
  call_id : String,
  request : String,
  metadata : String,
  receipt_path : String,
  replay : SavedFile?,
) -> String raise AnswerError {
  let calls = usage.calls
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
  // Score verification and receipt replay read the freeze separately.
  // Even equivalent JSON can refer to different archived bytes.
  if fields.get("freeze_sha256") != Some(score.freeze_sha256) {
    raise InvalidAnswer("response receipt belongs to another freeze")
  }
  let matches = score.trials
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
    "usage_sha256": Json::string(usage.file.sha256),
    "selected_call": selected.as_json(),
    "receipt": receipt,
    "slot_attempts": Json::array(attempts.map(fn(call) { call.as_json() })),
  }
  let legacy = Json::object(link_fields).stringify()
  link_fields["schema_version"] = Json::number(2.0)
  link_fields["score_report_sha256"] = Json::string(score.archive.sha256)
  let result = Json::object(link_fields).stringify()
  if replay is Some(archived_link) {
    let saved = archived_link.content.trim_end().to_owned()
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
