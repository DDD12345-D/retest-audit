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
  let scored = answer.score()
  let seal = Json::object({
    "schema_version": Json::number(1.0),
    "scoring_rules": Json::string("tsv-keyed-mm-anova-v1"),
    "split_sha256": Json::string(splits.sha256),
    "answer_receipt": Json::string(answer.receipt),
    "expected_report": Json::string(scored),
  }).stringify()
  match receipt {
    None => seal
    Some(path) => {
      if read_saved_file(path, "holdout seal").content.trim_end().to_owned() !=
        seal {
        raise InvalidAnswer(
          "holdout seal does not match inputs, rules or score",
        )
      }
      scored
    }
  }
}
