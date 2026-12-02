///|
priv struct LinkSlot {
  trial : String
  variant : String
  status : String
  reference_keys : Int32
  correct_keys : Int32
  mut call_id : String?
  mut declaration : ModelDeclaration?
}

///|
fn link_slots(score : VerifiedBlindScore) -> Array[LinkSlot] raise AnswerError {
  let slots : Array[LinkSlot] = []
  for trial in score.trials {
    guard trial is Object(row) &&
      row.get("trial_id") is Some(String(id)) &&
      row.get("reference_keys") is Some(Number(keys, ..)) else {
      raise InvalidAnswer("cannot interpret the verified blind report")
    }
    for variant in ["a", "b"] {
      guard row.get(variant) is Some(Object(slot)) &&
        slot.get("status") is Some(String(status)) else {
        raise InvalidAnswer("cannot interpret the verified blind report slot")
      }
      let correct_keys = if status == "scored" {
        guard slot.get("evaluation") is Some(Object(evaluation)) &&
          evaluation.get("score") is Some(Object(points)) &&
          points.get("correct_keys") is Some(Number(correct, ..)) else {
          raise InvalidAnswer(
            "cannot interpret the verified blind report score",
          )
        }
        correct.to_int()
      } else {
        0
      }
      slots.push({
        trial: id,
        variant,
        status,
        reference_keys: keys.to_int(),
        correct_keys,
        call_id: None,
        declaration: None,
      })
    }
  }
  slots
}

///|
fn replay_slot_link(
  cohort : BlindCohort,
  freeze : String,
  score : VerifiedBlindScore,
  slots : Array[LinkSlot],
  seen_calls : Map[String, Bool],
  manifest : String,
  fields : Array[String],
) -> Unit raise AnswerError {
  guard fields is [link, usage, request, metadata, receipt] &&
    !fields.any(fn(field) {
      field.is_blank() ||
      field != field.trim().to_owned() ||
      is_absolute_file(field)
    }) else {
    raise InvalidAnswer("expected five nonempty relative artifact paths")
  }
  let archived = read_saved_file(
    resolve_batch_path(manifest, link),
    "attempt link report",
  )
  let link_json = @json.parse(archived.content, reject_duplicate_keys=true) catch {
    _ => raise InvalidAnswer("invalid attempt link JSON")
  }
  guard link_json is Object(root) &&
    root.get("schema_version") is Some(Number(2.0, ..)) &&
    root.get("selected_call") is Some(Object(call)) &&
    root.get("receipt") is Some(Object(bound_receipt)) &&
    call.get("trial_id") is Some(String(trial)) &&
    call.get("variant") is Some(String(variant)) &&
    call.get("call_id") is Some(String(id)) else {
    raise InvalidAnswer("expected an attempt link in schema v2")
  }
  if bound_receipt.get("freeze_sha256") != Some(score.freeze_sha256) {
    raise InvalidAnswer("attempt link belongs to another freeze")
  }
  if root.get("score_report_sha256") != Some(Json::string(score.archive.sha256)) {
    raise InvalidAnswer("attempt link belongs to another scoring report")
  }
  guard slots
    .iter()
    .find_first(fn(slot) { slot.trial == trial && slot.variant == variant })
    is Some(slot) else {
    raise InvalidAnswer("attempt link identifies an unknown slot")
  }
  if slot.status != "scored" {
    raise InvalidAnswer("attempt link identifies a slot without a score")
  }
  if slot.call_id is Some(_) {
    raise InvalidAnswer("repeated attempt link for the same scored slot")
  }
  if seen_calls.get(id) is Some(_) {
    raise InvalidAnswer("repeated call_id across attempt links")
  }
  ignore(
    verify_blind_attempt(
      cohort,
      freeze,
      score,
      resolve_batch_path(manifest, usage),
      id,
      resolve_batch_path(manifest, request),
      resolve_batch_path(manifest, metadata),
      resolve_batch_path(manifest, receipt),
      Some(archived),
    ),
  )
  slot.call_id = Some(id)
  slot.declaration = Some(read_model_declaration(bound_receipt))
  seen_calls[id] = true
}

///|
fn link_coverage_totals(slots : Array[LinkSlot], variant : String) -> Json {
  let mut scored = 0
  let mut linked = 0
  let mut reference_keys = 0
  let mut correct_keys = 0
  for slot in slots {
    if slot.variant != variant || slot.status != "scored" {
      continue
    }
    scored += 1
    if slot.call_id is Some(_) {
      linked += 1
      reference_keys += slot.reference_keys
      correct_keys += slot.correct_keys
    }
  }
  Json::object({
    "scored_slots": Json::number(scored.to_double()),
    "linked_slots": Json::number(linked.to_double()),
    "missing_links": Json::number((scored - linked).to_double()),
    "linked_reference_keys": Json::number(reference_keys.to_double()),
    "linked_correct_keys": Json::number(correct_keys.to_double()),
  })
}

///|
fn blind_link_coverage(
  cohort : BlindCohort,
  freeze : String,
  report : String,
  manifest : String,
  model_declarations~ : Bool = false,
) -> (String, Bool) raise AnswerError {
  let score = read_verified_blind_score(cohort, freeze, report)
  let slots = link_slots(score)
  let links = read_saved_file(manifest, "attempt links TSV")
  let text = links.content
  let lines = text
    .strip_prefix("\u{FEFF}")
    .unwrap_or(text[:])
    .split("\n")
    .collect()
  let first = lines[0].strip_suffix("\r").unwrap_or(lines[0]).to_owned()
  if first != "link\tusage\trequest\tmetadata\treceipt" {
    raise InvalidAnswer("attempt links TSV line 1: unexpected header")
  }
  let seen_calls : Map[String, Bool] = Map([])
  for i in 1..<lines.length() {
    let line = lines[i].strip_suffix("\r").unwrap_or(lines[i])
    if line.is_empty() {
      continue
    }
    let fields = line.split("\t").map(fn(field) { field.to_owned() }).collect()
    replay_slot_link(cohort, freeze, score, slots, seen_calls, manifest, fields) catch {
      InvalidAnswer(message) =>
        raise InvalidAnswer("attempt links TSV line \{i + 1}: \{message}")
    }
  }
  let fields : Map[String, Json] = {
    "schema_version": Json::number(1.0),
    "freeze_sha256": score.freeze_sha256,
    "score_report_sha256": Json::string(score.archive.sha256),
    "links_sha256": Json::string(links.sha256),
    "a": link_coverage_totals(slots, "a"),
    "b": link_coverage_totals(slots, "b"),
    "slots": Json::array(
      slots.map(fn(slot) {
        Json::object({
          "trial_id": Json::string(slot.trial),
          "variant": Json::string(slot.variant),
          "score_status": Json::string(slot.status),
          "link_status": Json::string(
            match slot.call_id {
              Some(_) => "linked"
              None =>
                if slot.status == "scored" {
                  "missing"
                } else {
                  "not_scored"
                }
            },
          ),
          "call_id": slot.call_id.map(Json::string).unwrap_or(Json::null()),
        })
      }),
    ),
  }
  if model_declarations {
    fields["model_declarations"] = compare_model_declarations(
      slots,
      cohort.mode,
    )
  }
  let result = Json::object(fields).stringify()
  (
    result,
    !slots.any(fn(slot) { slot.status == "scored" && slot.call_id is None }),
  )
}
