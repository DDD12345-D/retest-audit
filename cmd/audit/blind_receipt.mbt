///|
fn blind_response_receipt(
  cohort : BlindCohort,
  freeze_path : String,
  trial_id : String,
  variant : String,
  request_path : String,
  metadata_path : String,
  replay : String?,
) -> Json raise AnswerError {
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
  let base = "provider\tmodel\tmodel_version"
  guard lines is [header, row] &&
    (header == base || header == base + "\tcall_id") else {
    raise InvalidAnswer(
      "response metadata requires provider, model and model_version",
    )
  }
  let fields = row.split("\t").map(fn(field) { field.to_owned() }).collect()
  let columns = if header == base { 3 } else { 4 }
  guard fields.length() == columns &&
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
  let receipt_fields : Map[String, Json] = {
    "schema_version": Json::number(columns.to_double() - 2.0),
    "trial_id": Json::string(trial_id),
    "variant": Json::string(variant),
    "mode": Json::string(entry.trial.mode),
    "provider": Json::string(fields[0]),
    "model": Json::string(fields[1]),
    "model_version": Json::string(fields[2]),
    "freeze_sha256": Json::string(freeze.sha256),
    "request_sha256": Json::string(request.sha256),
    "response_sha256": Json::string(response[2]),
    "metadata_sha256": Json::string(metadata.sha256),
  }
  if columns == 4 {
    receipt_fields["call_id"] = Json::string(fields[3])
  }
  let receipt = Json::object(receipt_fields)
  if replay is Some(path) &&
    read_saved_file(path, "response receipt").content.trim_end().to_owned() !=
    receipt.stringify() {
    raise InvalidAnswer(
      "response receipt does not match request, response or metadata",
    )
  }
  receipt
}
