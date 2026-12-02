///|
fn holdout_seal(
  splits_path : String,
  manifest : String,
  receipt? : String,
) -> String raise AnswerError {
  let answer = load_saved_answer(manifest)
  let splits = read_saved_file(splits_path, "split TSV")
  ignore(@ledger.check_splits(splits.content)) catch {
    @ledger.InvalidInput(message) => raise InvalidAnswer(message)
  }
  let fields = answer.fields
  let source = resolve_batch_path(manifest, fields["source"])
  let reference = resolve_batch_path(manifest, fields["reference"])
  let candidate = resolve_batch_path(manifest, fields["normalized_answer"])
  let declared = splits.content
    .split("\n")
    .any(fn(line) {
      match line.trim(char_set="\r").split("\t").collect() {
        [trial, _, split, input, truth, response] =>
          trial.to_owned() == fields["trial_id"] &&
          split.to_owned() == "holdout" &&
          resolve_batch_path(splits_path, input.to_owned()) == source &&
          resolve_batch_path(splits_path, truth.to_owned()) == reference &&
          resolve_batch_path(splits_path, response.to_owned()) == candidate
        _ => false
      }
    })
  if !declared {
    raise InvalidAnswer("answer manifest does not match a declared holdout row")
  }
  let archived = match receipt {
    None => None
    Some(path) =>
      Some(read_saved_file(path, "holdout seal").content.trim_end().to_owned())
  }
  let (rules, expected_report) = match archived {
    None => (HOLDOUT_SCORING_RULES, None)
    Some(text) => {
      let parsed = @json.parse(text, reject_duplicate_keys=true) catch {
        _ =>
          raise InvalidAnswer(
            "holdout seal does not match inputs, rules or score",
          )
      }
      guard parsed is Object(fields) &&
        fields.length() == 5 &&
        fields.get("schema_version") is Some(Number(1.0, ..)) &&
        fields.get("scoring_rules") is Some(String(rules)) &&
        (
          rules == HOLDOUT_SCORING_RULES ||
          rules == LEGACY_HOLDOUT_SCORING_RULES
        ) &&
        fields.get("split_sha256") == Some(Json::string(splits.sha256)) &&
        fields.get("answer_receipt") == Some(Json::string(answer.receipt)) &&
        fields.get("expected_report") is Some(String(expected)) else {
        raise InvalidAnswer(
          "holdout seal does not match inputs, rules or score",
        )
      }
      (rules, Some(expected))
    }
  }
  let scored = answer.score() catch {
    InvalidAnswer(message) =>
      if rules == LEGACY_HOLDOUT_SCORING_RULES {
        raise InvalidAnswer(
          "legacy holdout score cannot be confirmed; replay with its historical implementation",
        )
      } else {
        raise InvalidAnswer(message)
      }
  }
  if rules == LEGACY_HOLDOUT_SCORING_RULES && expected_report != Some(scored) {
    raise InvalidAnswer(
      "legacy holdout score differs under current rules; replay with its historical implementation",
    )
  }
  let seal = Json::object({
    "schema_version": Json::number(1.0),
    "scoring_rules": Json::string(rules),
    "split_sha256": Json::string(splits.sha256),
    "answer_receipt": Json::string(answer.receipt),
    "expected_report": Json::string(scored),
  }).stringify()
  match archived {
    None => seal
    Some(saved) => {
      if saved != seal {
        raise InvalidAnswer(
          "holdout seal does not match inputs, rules or score",
        )
      }
      scored
    }
  }
}

///|
const HOLDOUT_SCORING_RULES = "tsv-decimal-keyed-mm-anova-v3"

///|
const LEGACY_HOLDOUT_SCORING_RULES = "tsv-keyed-mm-anova-v1"
