///|
priv struct BlindEntry {
  trial : BlindTrial
  first : String
  second : String
}

///|
priv struct BlindCohort {
  entries : Array[BlindEntry]
  mode : String
  freeze : String
}

///|
fn sha256_request_line(text : String) -> String {
  sha256_utf8(text + "\n")
}

///|
fn load_blind_cohort(
  splits_path : String,
  set_path : String,
  require_empty~ : Bool = false,
) -> BlindCohort raise AnswerError {
  let splits = read_blind_splits(splits_path)
  let plans = read_saved_file(set_path, "blind set")
  let text = plans.content
  let lines = normalized_input(text).split("\n").collect()
  if lines[0].to_owned() != "plan\tanswer_a\tanswer_b" {
    raise InvalidAnswer(
      "blind set requires plan, answer_a and answer_b columns",
    )
  }
  let entries : Array[BlindEntry] = []
  let ids : Map[String, Bool] = Map([])
  let groups : Map[String, Bool] = Map([])
  let source_lines : Map[String, Int32] = Map([])
  let reference_lines : Map[String, Int32] = Map([])
  let answer_paths : Map[String, Bool] = Map([])
  for i in 1..<lines.length() {
    let line = lines[i].to_owned()
    if line == "" {
      continue
    }
    let fields = line.split("\t").map(fn(field) { field.to_owned() }).collect()
    let at = "blind set line \{i + 1}"
    guard fields is [plan, first, second] &&
      !fields.any(fn(field) {
        field.is_blank() ||
        field != field.trim().to_owned() ||
        field.contains("\r") ||
        is_absolute_file(field)
      }) else {
      raise InvalidAnswer("\{at}: expected three nonempty relative paths")
    }
    let trial = load_blind_trial(
      splits_path,
      resolve_batch_path(set_path, plan),
      splits,
    ) catch {
      InvalidAnswer(message) => raise InvalidAnswer("\{at}: \{message}")
    }
    if ids.get(trial.id) is Some(_) || groups.get(trial.group) is Some(_) {
      raise InvalidAnswer("\{at}: repeated trial ID or source group")
    }
    let digest = sha256_utf8(normalized_input(trial.source).trim().to_owned())
    if source_lines.get(digest) is Some(previous) {
      raise InvalidAnswer("\{at}: repeated source text from line \{previous}")
    }
    source_lines[digest] = i + 1
    if reference_lines.get(trial.reference_identity) is Some(previous) {
      raise InvalidAnswer(
        "\{at}: same keyed reference records as line \{previous} across groups; merge related groups or exclude duplicates and select one representative total",
      )
    }
    reference_lines[trial.reference_identity] = i + 1
    if !entries.is_empty() && trial.mode != entries[0].trial.mode {
      raise InvalidAnswer("\{at}: all trials must use the same mode")
    }
    if !entries.is_empty() &&
      trial.prompt_hashes != entries[0].trial.prompt_hashes {
      raise InvalidAnswer(
        "\{at}: all trials must use the same A and B prompt versions",
      )
    }
    ids[trial.id] = true
    groups[trial.group] = true
    let first = resolve_batch_path(set_path, first)
    let second = resolve_batch_path(set_path, second)
    if require_empty {
      require_empty_answer_slot(trial.id, "a", first)
      require_empty_answer_slot(trial.id, "b", second)
    }
    for path in [first, second] {
      register_answer_path(answer_paths, path, at)
    }
    entries.push({ trial, first, second, })
  }
  if entries.is_empty() {
    raise InvalidAnswer("blind set must contain at least one planned trial")
  }
  let freeze = Json::object({
    "schema_version": Json::number(1.0),
    "aggregation_rule": Json::string("coverage-and-complete-pairs-v1"),
    "scoring_rules": Json::string(BLIND_SCORING_RULES),
    "answer_contract": blind_answer_contract(),
    "set_sha256": Json::string(plans.sha256),
    "trials": Json::array(entries.map(fn(entry) { entry.trial.freeze })),
  }).stringify()
  { entries, mode: entries[0].trial.mode, freeze, }
}

///|
priv struct BlindCoverage {
  mut trials : Int32
  mut keys : Int32
  mut correct : Int32
}

///|
fn BlindCoverage::add(
  self : BlindCoverage,
  keys : Int32,
  correct : Int32?,
) -> Unit {
  if correct is Some(value) {
    self.trials += 1
    self.keys += keys
    self.correct += value
  }
}

///|
fn BlindCoverage::as_json(self : BlindCoverage) -> Json {
  Json::object({
    "valid_trials": Json::number(self.trials.to_double()),
    "valid_reference_keys": Json::number(self.keys.to_double()),
    "correct_keys": Json::number(self.correct.to_double()),
  })
}

///|
fn verify_blind_cohort_freeze(
  cohort : BlindCohort,
  freeze_path : String,
) -> SavedFile raise AnswerError {
  let freeze = read_saved_file(freeze_path, "blind set freeze")
  if freeze.content.trim_end().to_owned() != cohort.freeze {
    reject_historical_blind_rules(freeze.content)
    raise InvalidAnswer(
      "blind set freeze does not match the planned trials, inputs or rules",
    )
  }
  freeze
}

///|
fn export_blind_request(
  cohort : BlindCohort,
  freeze_path : String,
  trial_id : String,
  variant : String,
) -> String raise AnswerError {
  ignore(verify_blind_cohort_freeze(cohort, freeze_path))
  cohort.entry(trial_id).trial.request(variant)
}

///|
fn BlindCohort::entry(
  self : BlindCohort,
  trial_id : String,
) -> BlindEntry raise AnswerError {
  for entry in self.entries {
    if entry.trial.id == trial_id {
      return entry
    }
  }
  raise InvalidAnswer("blind request trial is not in the frozen set")
}

///|
fn score_blind_cohort(
  cohort : BlindCohort,
  freeze_path : String,
  replay : SavedFile?,
  differences~ : Bool = false,
) -> (String, Bool) raise AnswerError {
  if differences && replay is None {
    raise InvalidAnswer("paired differences require a saved blind report")
  }
  let freeze = verify_blind_cohort_freeze(cohort, freeze_path)
  let first : BlindCoverage = { trials: 0, keys: 0, correct: 0, }
  let second : BlindCoverage = { trials: 0, keys: 0, correct: 0, }
  let mut planned_keys = 0
  let mut paired_trials = 0
  let mut paired_keys = 0
  let mut paired_a = 0
  let mut paired_b = 0
  let reports : Array[Json] = []
  let comparisons : Array[Json] = []
  for entry in cohort.entries {
    let (a, a_evaluation) = blind_slot(entry.trial, entry.first)
    let (b, b_evaluation) = blind_slot(entry.trial, entry.second)
    let a_correct = a_evaluation.map(fn(e) { e.score.correct_keys })
    let b_correct = b_evaluation.map(fn(e) { e.score.correct_keys })
    let request_a = entry.trial.request("a")
    let request_b = entry.trial.request("b")
    let keys = entry.trial.reference.length()
    planned_keys += keys
    first.add(keys, a_correct)
    second.add(keys, b_correct)
    let (status, delta) = match (a_correct, b_correct) {
      (Some(a), Some(b)) => {
        paired_trials += 1
        paired_keys += keys
        paired_a += a
        paired_b += b
        ("complete", Json::number((b - a).to_double()))
      }
      _ => ("incomplete", Json::null())
    }
    reports.push(
      Json::object({
        "trial_id": Json::string(entry.trial.id),
        "source_group_id": Json::string(entry.trial.group),
        "status": Json::string(status),
        "reference_keys": Json::number(keys.to_double()),
        "request_sha256": Json::object({
          "a": Json::string(sha256_request_line(request_a)),
          "b": Json::string(sha256_request_line(request_b)),
        }),
        "a": a,
        "b": b,
        "delta_correct": delta,
      }),
    )
    if differences {
      let changes = match (a_evaluation, b_evaluation) {
        (Some(a), Some(b)) => a.pair_key_changes_json(b)
        _ => Json::null()
      }
      comparisons.push(
        Json::object({
          "trial_id": Json::string(entry.trial.id),
          "source_group_id": Json::string(entry.trial.group),
          "status": Json::string(status),
          "reference_keys": Json::number(keys.to_double()),
          "a_scored": Json::boolean(a_evaluation is Some(_)),
          "b_scored": Json::boolean(b_evaluation is Some(_)),
          "delta_correct": delta,
          "changes": changes,
        }),
      )
    }
  }
  let planned = cohort.entries.length()
  let complete = paired_trials == planned
  let delta = if paired_trials > 0 {
    Json::number((paired_b - paired_a).to_double())
  } else {
    Json::null()
  }
  let report = Json::object({
    "schema_version": Json::number(1.0),
    "mode": Json::string(cohort.mode),
    "freeze_sha256": Json::string(freeze.sha256),
    "scoring_rules": Json::string(BLIND_SCORING_RULES),
    "planned": Json::number(planned.to_double()),
    "complete": Json::number(paired_trials.to_double()),
    "incomplete": Json::number((planned - paired_trials).to_double()),
    "planned_reference_keys": Json::number(planned_keys.to_double()),
    "a": first.as_json(),
    "b": second.as_json(),
    "paired": Json::object({
      "trials": Json::number(paired_trials.to_double()),
      "reference_keys": Json::number(paired_keys.to_double()),
      "a_correct_keys": Json::number(paired_a.to_double()),
      "b_correct_keys": Json::number(paired_b.to_double()),
      "delta_correct": delta,
    }),
    "overall_delta_correct": if complete {
      delta
    } else {
      Json::null()
    },
    "trials": Json::array(reports),
  }).stringify()
  verify_blind_replay(report, replay)
  if differences {
    return (
      Json::object({
        "schema_version": Json::number(1.0),
        "mode": Json::string(cohort.mode),
        "freeze_sha256": Json::string(freeze.sha256),
        "planned": Json::number(planned.to_double()),
        "complete": Json::number(paired_trials.to_double()),
        "incomplete": Json::number((planned - paired_trials).to_double()),
        "paired_delta_correct": delta,
        "trials": Json::array(comparisons),
      }).stringify(),
      complete,
    )
  }
  (report, complete)
}
