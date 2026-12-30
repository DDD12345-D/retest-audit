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
const MAX_CACHED_LEDGERS = 2

///|
/// A shared final ledger and two interleaved ledgers are common. Do not
/// retain parsed snapshots for a long sequence of single-use files.
/// This is a storage hint only. Validation still runs in manifest order.
fn repeated_ledger_paths(lines : Array[StringView]) -> Array[String] {
  let seen : Map[String, Bool] = Map([])
  let repeated = []
  for i in 1..<lines.length() {
    let fields = lines[i].split("\t")
    ignore(fields.next())
    guard fields.next() is Some(value) else { continue }
    let name = value.to_owned()
    if seen.contains(name) {
      if !repeated.contains(name) {
        repeated.push(name)
        if repeated.length() == MAX_CACHED_LEDGERS {
          break
        }
      }
    } else {
      seen[name] = true
    }
  }
  repeated
}

///|
/// An attempt authenticates one ledger snapshot. Across a batch, a call
/// may appear in several snapshots, but only one slot may select it.
priv struct LinkCalls {
  selected : Map[String, Bool]
  facts : Map[String, UsageCall]
  reusable : Array[String]
  recent : Array[UsageSnapshot]
}

///|
fn LinkCalls::new(reusable : Array[String]) -> LinkCalls {
  { selected: Map([]), facts: Map([]), reusable, recent: [], }
}

///|
/// Scope this reuse to a single coverage check. Always read the named file
/// again, including when several links carry the same path. A match only
/// saves parsing and merging. Each link, request and receipt is still checked.
fn LinkCalls::find_snapshot(
  self : LinkCalls,
  file : SavedFile,
) -> UsageSnapshot? {
  self.recent
  .iter()
  .find_first(fn(snapshot) {
    snapshot.file.sha256 == file.sha256 && snapshot.file.content == file.content
  })
}

///|
/// Retain at most two validated snapshots for a final ledger or two
/// interleaved variants. Facts from evicted snapshots remain in the union.
fn LinkCalls::remember(
  self : LinkCalls,
  path : String,
  usage : UsageSnapshot,
) -> Unit raise AnswerError {
  self.include_snapshot(usage.calls)
  if !self.reusable.contains(path) {
    return
  }
  if self.recent.length() == MAX_CACHED_LEDGERS {
    ignore(self.recent.remove(0))
  }
  self.recent.push(usage)
}

///|
/// Compare parsed counts without narrowing them to floating point. A
/// missing value can be filled in, but cannot erase an earlier observation.
fn reconcile_tokens(
  prior : @bigint.BigInt?,
  current : @bigint.BigInt?,
  field : String,
  line : Int32,
) -> @bigint.BigInt? raise AnswerError {
  match (prior, current) {
    (Some(x), Some(y)) if x != y =>
      raise InvalidAnswer(
        "usage TSV line \{line}: conflicting \{field} for the same call_id across ledgers",
      )
    (None, _) => current
    _ => prior
  }
}

///|
fn LinkCalls::include_snapshot(
  self : LinkCalls,
  calls : Array[UsageCall],
) -> Unit raise AnswerError {
  for row in calls {
    guard self.facts.get(row.id) is Some(prior) else {
      self.facts[row.id] = row
      continue
    }
    let conflict = if prior.trial != row.trial {
      "trial_id"
    } else if prior.variant != row.variant {
      "variant"
    } else if prior.status != row.status {
      "status"
    } else if prior.retry_of != row.retry_of {
      "retry_of"
    } else {
      ""
    }
    if conflict != "" {
      raise InvalidAnswer(
        "usage TSV line \{row.line}: conflicting \{conflict} for the same call_id across ledgers",
      )
    }
    let input_tokens = reconcile_tokens(
      prior.input_tokens,
      row.input_tokens,
      "input_tokens",
      row.line,
    )
    let output_tokens = reconcile_tokens(
      prior.output_tokens,
      row.output_tokens,
      "output_tokens",
      row.line,
    )
    if (prior.input_tokens is None && input_tokens is Some(_)) ||
      (prior.output_tokens is None && output_tokens is Some(_)) {
      self.facts[row.id] = { ..prior, input_tokens, output_tokens, }
    }
  }
}

///|
fn replay_slot_link(
  cohort : BlindCohort,
  freeze : String,
  score : VerifiedBlindScore,
  slots : Array[LinkSlot],
  calls : LinkCalls,
  manifest : String,
  fields : Array[String],
) -> Unit raise AnswerError {
  guard fields is [link, usage, request, metadata, receipt] &&
    !fields.any(fn(field) {
      invalid_required_field(field) || is_absolute_file(field)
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
  if calls.selected.get(id) is Some(_) {
    raise InvalidAnswer("repeated call_id across attempt links")
  }
  let file = read_saved_file(resolve_batch_path(manifest, usage), "usage TSV")
  let prior = calls.find_snapshot(file)
  let snapshot = match prior {
    Some(found) => found
    None => UsageSnapshot::parse(cohort, file)
  }
  ignore(
    verify_blind_attempt(
      cohort,
      freeze,
      score,
      snapshot,
      id,
      resolve_batch_path(manifest, request),
      resolve_batch_path(manifest, metadata),
      resolve_batch_path(manifest, receipt),
      Some(archived),
    ),
  )
  if prior is None {
    calls.remember(usage, snapshot)
  }
  slot.call_id = Some(id)
  slot.declaration = Some(read_model_declaration(bound_receipt))
  calls.selected[id] = true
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
  let lines = normalized_input(text).split("\n").collect()
  let first = lines[0].to_owned()
  if first != "link\tusage\trequest\tmetadata\treceipt" {
    raise InvalidAnswer("attempt links TSV line 1: unexpected header")
  }
  let calls = LinkCalls::new(repeated_ledger_paths(lines))
  for i in 1..<lines.length() {
    let line = lines[i]
    if line.is_empty() {
      continue
    }
    let fields = line.split("\t").map(fn(field) { field.to_owned() }).collect()
    replay_slot_link(cohort, freeze, score, slots, calls, manifest, fields) catch {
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
  (result, score.complete && !slots.any(fn(slot) { slot.call_id is None }))
}
