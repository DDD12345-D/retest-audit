///|
fn blind_response_receipt(
  cohort : BlindCohort,
  freeze_path : String,
  trial_id : String,
  variant : String,
  request_path : String,
  metadata_path : String,
  replay : String?,
) -> String raise AnswerError {
  let freeze = verify_blind_cohort_freeze(cohort, freeze_path)
  let entry = cohort.entry(trial_id)
  let request = read_saved_file(request_path, "blind request")
  if request.sha256 != sha256_request_line(entry.trial.request(variant)) {
    raise InvalidAnswer(
      "request bytes do not match the frozen trial and variant",
    )
  }
  let metadata = read_saved_file(metadata_path, "response metadata")
  let text = metadata.content
  let lines = text
    .strip_prefix("\u{FEFF}")
    .unwrap_or(text[:])
    .split("\n")
    .map(fn(line) { line.trim(char_set="\r").to_owned() })
    .filter(fn(line) { line != "" })
    .collect()
  guard lines is [header, row] && header == "provider\tmodel\tmodel_version" else {
    raise InvalidAnswer(
      "response metadata requires provider, model and model_version",
    )
  }
  let fields = row.split("\t").map(fn(field) { field.to_owned() }).collect()
  guard fields is [provider, model, version] &&
    !fields.any(fn(field) {
      field.is_blank() ||
      field != field.trim().to_owned() ||
      field.contains("\r")
    }) else {
    raise InvalidAnswer("response metadata values must be nonempty")
  }
  let response = read_file_with_sha256(
    if variant == "a" {
      entry.first
    } else {
      entry.second
    },
  )
  if response[2] == "" {
    raise InvalidAnswer("cannot read planned response bytes (\{response[0]})")
  }
  let receipt = Json::object({
    "schema_version": Json::number(1.0),
    "trial_id": Json::string(trial_id),
    "variant": Json::string(variant),
    "mode": Json::string(entry.trial.mode),
    "provider": Json::string(provider),
    "model": Json::string(model),
    "model_version": Json::string(version),
    "freeze_sha256": Json::string(freeze.sha256),
    "request_sha256": Json::string(request.sha256),
    "response_sha256": Json::string(response[2]),
    "metadata_sha256": Json::string(metadata.sha256),
  }).stringify()
  if replay is Some(path) &&
    read_saved_file(path, "response receipt").content.trim_end().to_owned() !=
    receipt {
    raise InvalidAnswer(
      "response receipt does not match request, response or metadata",
    )
  }
  receipt
}
