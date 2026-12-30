///|
priv struct BlindTrial {
  id : String
  group : String
  mode : String
  source : String
  reference_identity : String
  reference : Array[@ledger.Row]
  prompts : (SavedFile, SavedFile)
  prompt_hashes : (String, String)
  freeze : Json
}

///|
/// Check the same complete TSV fields as the answer parser. Index the
/// validated keys once instead of searching the entire original text
/// for every reference row. Spaces in each of the three keys are data.
fn checked_reference_identity(
  rows : Array[@ledger.Row],
  texts : Array[String],
) -> String raise AnswerError {
  let records = rows.map(fn(row) { row.exact_identity() })
  if texts.any(fn(text) { text.contains("\t") }) {
    let index : Map[String, Int32] = Map([])
    for i, row in rows {
      index["\{row.part}\t\{row.operator}\t\{row.repeat}"] = i
    }
    let mut first = rows.length()
    for text in texts {
      if !text.contains("\t") {
        continue
      }
      for line in text.split("\n") {
        guard line.split("\t").take(5).collect()
          is [part, operator, rep, raw, unit] else {
          continue
        }
        let key = "\{part}\t\{operator}\t\{rep}"
        guard index.get(key) is Some(i) && i < first else { continue }
        // Pasted measurements may have Unicode padding. Keep the indexed
        // key literal and let the normal row parser decide which units exist.
        let name = unit.trim_by(Char::is_whitespace)
        let word = raw.trim_by(Char::is_whitespace).to_owned()
        let value = if word == "null" { "未测" } else { word }
        let candidate = @ledger.parse_table(
          "part\toperator\trepeat\tvalue\tunit\n\{key}\t\{value}\t\{name}",
          reference=false,
        ) catch {
          @ledger.InvalidInput(_) => continue
        }
        if candidate[0].exact_identity() == records[i] {
          first = i
        }
      }
    }
    // Keep the diagnostic in reference order even if the prompts or
    // source list the offending keys in a different order.
    if first < rows.length() {
      raise InvalidAnswer(
        "blind request contains reference data from record \{first + 1}",
      )
    }
  }
  // Line numbers and quotations are not part of the measured values.
  records.sort()
  sha256_utf8(records.join("\n"))
}

///|
fn load_blind_trial(
  splits_path : String,
  plan_path : String,
  splits : SavedFile,
) -> BlindTrial raise AnswerError {
  let plan = read_saved_file(plan_path, "blind plan")
  let text = plan.content
  let lines = normalized_input(text)
    .split("\n")
    .map(fn(line) { line.to_owned() })
    .filter(fn(line) { line != "" })
    .collect()
  let header = "trial_id\tsource_group_id\tmode\tsource\treference\tprompt_a\tprompt_b"
  guard lines is [actual_header, row] && actual_header == header else {
    raise InvalidAnswer("blind plan requires its TSV header and one trial row")
  }
  let fields = row.split("\t").map(fn(s) { s.to_owned() }).collect()
  guard fields
    is [id, group, mode, source_path, reference_path, prompt_a, prompt_b] &&
    !fields.any(invalid_required_field) else {
    raise InvalidAnswer("blind plan trial requires seven nonempty fields")
  }
  if mode != "simulation" && mode != "model" {
    raise InvalidAnswer("blind plan mode must be simulation or model")
  }
  if [source_path, reference_path, prompt_a, prompt_b].any(is_absolute_file) {
    raise InvalidAnswer("blind plan input paths must be relative to the plan")
  }
  let source_file = resolve_batch_path(plan_path, source_path)
  let reference_file = resolve_batch_path(plan_path, reference_path)
  let declared = normalized_input(splits.content)
    .split("\n")
    .any(fn(line) {
      match line.split("\t").collect() {
        [trial, source_group, split, source, reference, _] =>
          trial.to_owned() == id &&
          source_group.to_owned() == group &&
          split.to_owned() == "holdout" &&
          resolve_batch_path(splits_path, source.to_owned()) == source_file &&
          resolve_batch_path(splits_path, reference.to_owned()) ==
          reference_file
        _ => false
      }
    })
  if !declared {
    raise InvalidAnswer(
      "blind plan does not match a declared holdout trial and source group",
    )
  }
  let source = read_saved_file(source_file, "blind source")
  let reference = read_saved_file(reference_file, "blind reference")
  let path_a = resolve_batch_path(plan_path, prompt_a)
  let path_b = resolve_batch_path(plan_path, prompt_b)
  let private_keys = blind_file_keys(reference_file)
  for path in [source_file, path_a, path_b] {
    if aliases_reference(private_keys, blind_file_keys(path)) {
      raise InvalidAnswer("blind request input aliases the reference file")
    }
  }
  let prompts = (
    read_saved_file(path_a, "prompt A"),
    read_saved_file(path_b, "prompt B"),
  )
  // Check the actual export text too, including copied tables and pasted TSV.
  // These checks never change the bytes used for hashing or export.
  let table = normalized_input(reference.content).trim().to_owned()
  let a = normalized_input(prompts.0.content)
  let b = normalized_input(prompts.1.content)
  let source_text = normalized_input(source.content)
  if a.contains(table) || b.contains(table) || source_text.contains(table) {
    raise InvalidAnswer("blind request input contains the reference table")
  }
  // Only prompt identity and emptiness ignore surrounding whitespace.
  let label_a = a.trim_by(Char::is_whitespace)
  let label_b = b.trim_by(Char::is_whitespace)
  if label_a.is_empty() || label_b.is_empty() || label_a == label_b {
    raise InvalidAnswer("blind plan requires two distinct nonempty prompts")
  }
  let rows = try {
    let rows = @ledger.parse_table(reference.content, reference=true)
    @ledger.validate_reference(source.content, rows)
    rows
  } catch {
    @ledger.InvalidInput(message) => raise InvalidAnswer(message)
  }
  let reference_identity = checked_reference_identity(rows, [a, b, source_text])
  let freeze = Json::object({
    "schema_version": Json::number(1.0),
    "trial_id": Json::string(id),
    "source_group_id": Json::string(group),
    "mode": Json::string(mode),
    "scoring_rules": Json::string(BLIND_SCORING_RULES),
    "incomplete_rule": Json::string("invalid_slot_unscored_no_pair_delta"),
    "sha256": Json::object({
      "plan": Json::string(plan.sha256),
      "splits": Json::string(splits.sha256),
      "source": Json::string(source.sha256),
      "reference": Json::string(reference.sha256),
      "prompt_a": Json::string(prompts.0.sha256),
      "prompt_b": Json::string(prompts.1.sha256),
    }),
  })
  {
    id,
    group,
    mode,
    source: source.content,
    reference_identity,
    reference: rows,
    prompts,
    prompt_hashes: (prompts.0.sha256, prompts.1.sha256),
    freeze,
  }
}

///|
fn blind_answer_contract() -> Json {
  Json::object({
    "id": Json::string("retest-audit-raw-answer-v1"),
    "instructions": Json::string(
      "只返回一个 JSON 对象，字段恰为 schema_version 和 records。schema_version 为数字 1。records 为数组，每项恰含 part、operator、repeat、value、unit。前三个字段均为非空字符串，不含 /、| 或换行、制表符。value 为有限数值，明确未测时写 null，实测零写数字 0。unit 为 mm、cm 或 um。保留原文每条记录，包括重复项。不要补填原文没有的记录。",
    ),
    "example": Json::object({
      "schema_version": Json::number(1.0),
      "records": Json::array([
        Json::object({
          "part": Json::string("EXAMPLE-PART"),
          "operator": Json::string("EXAMPLE-OPERATOR"),
          "repeat": Json::string("1"),
          "value": Json::number(3.5),
          "unit": Json::string("mm"),
        }),
      ]),
    }),
  })
}

///|
fn blind_variant_is_a(variant : String) -> Bool raise AnswerError {
  match variant {
    "a" => true
    "b" => false
    _ => raise InvalidAnswer("blind request variant must be a or b")
  }
}

///|
fn BlindTrial::request(
  self : BlindTrial,
  variant : String,
) -> String raise AnswerError {
  let prompt = if blind_variant_is_a(variant) {
    self.prompts.0.content
  } else {
    self.prompts.1.content
  }
  Json::object({
    "schema_version": Json::number(1.0),
    "trial_id": Json::string(self.id),
    "variant": Json::string(variant),
    "source": Json::string(self.source),
    "prompt": Json::string(prompt),
    "answer_contract": blind_answer_contract(),
  }).stringify()
}

///|
fn read_blind_splits(path : String) -> SavedFile raise AnswerError {
  let splits = read_saved_file(path, "split TSV")
  ignore(@ledger.check_splits(splits.content)) catch {
    @ledger.InvalidInput(message) => raise InvalidAnswer(message)
  }
  splits
}

///|
fn blind_slot(trial : BlindTrial, path : String) -> (Json, @ledger.Evaluation?) {
  let file = read_file_with_sha256(path)
  let digest = if file[2] == "" { Json::null() } else { Json::string(file[2]) }
  let result : Result[@ledger.Evaluation, String] = if file[0] != "" {
    Err("cannot read raw answer as UTF-8 (\{file[0]})")
  } else {
    try {
      let answer = @ledger.parse_json_answer(file[1])
      Ok(@ledger.evaluate(trial.source, trial.reference, answer))
    } catch {
      @ledger.InvalidInput(message) => Err(message)
    }
  }
  match result {
    Ok(evaluation) =>
      (
        Json::object({
          "status": Json::string("scored"),
          "sha256": digest,
          "evaluation": evaluation.as_json(),
        }),
        Some(evaluation),
      )
    Err(message) =>
      (
        Json::object({
          "status": Json::string(
            if file[0] == "ENOENT" {
              "missing"
            } else {
              "invalid"
            },
          ),
          "sha256": digest,
          "evaluation": Json::null(),
          "diagnostic": Json::string(message),
        }),
        None,
      )
  }
}

///|
fn score_blind_trial(
  trial : BlindTrial,
  freeze_path : String,
  first : String,
  second : String,
  replay? : String,
) -> (String, Bool) raise AnswerError {
  let freeze = read_saved_file(freeze_path, "blind freeze")
  if freeze.content.trim_end().to_owned() != trial.freeze.stringify() {
    reject_historical_blind_rules(freeze.content)
    raise InvalidAnswer(
      "blind freeze does not match the trial, inputs or rules",
    )
  }
  let slots : Map[String, Bool] = Map([])
  register_answer_path(slots, first, "blind trial")
  register_answer_path(slots, second, "blind trial")
  let (a, a_evaluation) = blind_slot(trial, first)
  let (b, b_evaluation) = blind_slot(trial, second)
  let (status, delta) = match (a_evaluation, b_evaluation) {
    (Some(a), Some(b)) =>
      (
        "complete",
        Json::number((b.score.correct_keys - a.score.correct_keys).to_double()),
      )
    _ => ("incomplete", Json::null())
  }
  let report = Json::object({
    "schema_version": Json::number(1.0),
    "trial_id": Json::string(trial.id),
    "mode": Json::string(trial.mode),
    "freeze_sha256": Json::string(freeze.sha256),
    "scoring_rules": Json::string(BLIND_SCORING_RULES),
    "status": Json::string(status),
    "reference_keys": Json::number(trial.reference.length().to_double()),
    "a": a,
    "b": b,
    "delta_correct": delta,
  }).stringify()
  let archived = match replay {
    Some(path) => Some(read_saved_file(path, "blind report"))
    None => None
  }
  verify_blind_replay(report, archived)
  (report, status == "complete")
}

///|
fn verify_blind_replay(
  report : String,
  replay : SavedFile?,
) -> Unit raise AnswerError {
  if replay is Some(archived) &&
    archived.content.trim_end().to_owned() != report {
    raise InvalidAnswer(
      "blind replay does not match the saved report and answer hashes",
    )
  }
}

///|
const BLIND_SCORING_RULES = "raw-json-decimal-keyed-mm-anova-v3"

///|
fn reject_historical_blind_rules(text : String) -> Unit raise AnswerError {
  let parsed = @json.parse(text, reject_duplicate_keys=true) catch {
    _ => return
  }
  guard parsed is Object(root) else { return }
  let rule = match root.get("scoring_rules") {
    Some(String(rule)) => Some(rule)
    _ =>
      match root.get("trials") {
        Some(Array([Object(trial), ..])) =>
          match trial.get("scoring_rules") {
            Some(String(rule)) => Some(rule)
            _ => None
          }
        _ => None
      }
  }
  if rule is Some(rule) && rule != BLIND_SCORING_RULES {
    raise InvalidAnswer(
      "blind freeze uses another scoring rules version; replay with its historical implementation or create a new freeze for current rules",
    )
  }
}
