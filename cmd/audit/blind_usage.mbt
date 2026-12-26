///|
priv struct UsageCall {
  id : String
  trial : String
  variant : String
  status : String
  retry_of : String?
  input_tokens : @bigint.BigInt?
  output_tokens : @bigint.BigInt?
  line : Int32
}

///|
fn usage_tokens(
  value : String,
  field : String,
  at : String,
) -> @bigint.BigInt? raise AnswerError {
  if value == "" || value == "unknown" {
    return None
  }
  if !value.iter().all(fn(ch) { ch.is_ascii_digit() }) {
    raise InvalidAnswer(
      "\{at} \{field}: expected a nonnegative decimal integer or unknown",
    )
  }
  Some(@string.parse_bigint(value)) catch {
    _ => raise InvalidAnswer("\{at} \{field}: invalid token count")
  }
}

///|
fn load_blind_usage(
  cohort : BlindCohort,
  text : String,
) -> Array[UsageCall] raise AnswerError {
  let lines = normalized_input(text).split("\n").collect()
  let header = "call_id\ttrial_id\tvariant\tstatus\tretry_of\tinput_tokens\toutput_tokens"
  if lines[0].to_owned() != header {
    raise InvalidAnswer("usage TSV line 1: unexpected header")
  }
  let calls : Array[UsageCall] = []
  let seen : Map[String, UsageCall] = Map([])
  for i in 1..<lines.length() {
    let line = lines[i].to_owned()
    if line == "" {
      continue
    }
    let at = "usage TSV line \{i + 1}"
    let fields = line.split("\t").map(fn(field) { field.to_owned() }).collect()
    guard fields
      is [id, trial, variant, status, retry, input_tokens, output_tokens] &&
      !fields.any(fn(field) {
        field != field.trim().to_owned() || field.contains("\r")
      }) else {
      raise InvalidAnswer(
        "\{at}: expected seven columns without edge whitespace",
      )
    }
    if id.is_empty() {
      raise InvalidAnswer("\{at} call_id: required")
    }
    if seen.get(id) is Some(previous) {
      raise InvalidAnswer(
        "\{at} call_id: repeated ID (first at line \{previous.line})",
      )
    }
    ignore(cohort.entry(trial)) catch {
      InvalidAnswer(_) =>
        raise InvalidAnswer("\{at} trial_id: not in the frozen set")
    }
    ignore(blind_variant_is_a(variant)) catch {
      InvalidAnswer(_) => raise InvalidAnswer("\{at} variant: expected a or b")
    }
    if status != "success" && status != "failure" {
      raise InvalidAnswer("\{at} status: expected success or failure")
    }
    let retry_of = if retry == "" {
      None
    } else {
      guard seen.get(retry) is Some(initial) &&
        initial.trial == trial &&
        initial.variant == variant else {
        raise InvalidAnswer(
          "\{at} retry_of: expected an earlier call in the same trial and variant",
        )
      }
      Some(retry)
    }
    let call = {
      id,
      trial,
      variant,
      status,
      retry_of,
      input_tokens: usage_tokens(input_tokens, "input_tokens", at),
      output_tokens: usage_tokens(output_tokens, "output_tokens", at),
      line: i + 1,
    }
    seen[id] = call
    calls.push(call)
  }
  calls
}

///|
fn usage_token_json(value : @bigint.BigInt?) -> Json {
  value.map(fn(n) { Json::string(n.to_string()) }).unwrap_or(Json::null())
}

///|
fn token_coverage(values : Array[@bigint.BigInt?]) -> Json {
  let mut known = 0
  let mut total = @bigint.BigInt::from_int(0)
  for value in values {
    if value is Some(n) {
      known += 1
      total += n
    }
  }
  Json::object({
    "known_calls": Json::number(known.to_double()),
    "unknown_calls": Json::number((values.length() - known).to_double()),
    "known_total": usage_token_json(if known == 0 { None } else { Some(total) }),
  })
}

///|
fn usage_bucket(calls : Array[UsageCall]) -> Json {
  Json::object({
    "calls": Json::number(calls.length().to_double()),
    "input_tokens": token_coverage(calls.map(fn(call) { call.input_tokens })),
    "output_tokens": token_coverage(calls.map(fn(call) { call.output_tokens })),
  })
}

///|
fn usage_groups(calls : Array[UsageCall]) -> Json {
  Json::object({
    "all": usage_bucket(calls),
    "failures": usage_bucket(
      calls.filter(fn(call) { call.status == "failure" }),
    ),
    "retries": usage_bucket(calls.filter(fn(call) { call.retry_of is Some(_) })),
  })
}

///|
fn UsageCall::as_json(call : UsageCall) -> Json {
  Json::object({
    "call_id": Json::string(call.id),
    "trial_id": Json::string(call.trial),
    "variant": Json::string(call.variant),
    "status": Json::string(call.status),
    "retry_of": call.retry_of.map(Json::string).unwrap_or(Json::null()),
    "input_tokens": usage_token_json(call.input_tokens),
    "output_tokens": usage_token_json(call.output_tokens),
    "line": Json::number(call.line.to_double()),
  })
}

///|
fn usage_by_variant(calls : Array[UsageCall], variant : String) -> Json {
  usage_groups(calls.filter(fn(call) { call.variant == variant }))
}

///|
fn usage_trial_group(ids : Array[String], calls : Array[UsageCall]) -> Json {
  Json::object({
    "trial_ids": Json::array(ids.map(Json::string)),
    "a": usage_by_variant(calls, "a"),
    "b": usage_by_variant(calls, "b"),
  })
}

///|
fn add_paired_usage(
  fields : Map[String, Json],
  calls : Array[UsageCall],
  score : VerifiedBlindScore,
) -> Unit raise AnswerError {
  let complete : Map[String, Bool] = Map([])
  let paired : Array[String] = []
  let unpaired : Array[String] = []
  for trial in score.trials {
    guard trial is Object(row) &&
      row.get("trial_id") is Some(String(id)) &&
      row.get("status") is Some(String(status)) else {
      raise InvalidAnswer("cannot interpret the verified blind report")
    }
    let is_paired = status == "complete"
    complete[id] = is_paired
    if is_paired {
      paired.push(id)
    } else {
      unpaired.push(id)
    }
  }
  let paired_calls : Array[UsageCall] = []
  let unpaired_calls : Array[UsageCall] = []
  for call in calls {
    guard complete.get(call.trial) is Some(is_paired) else {
      raise InvalidAnswer(
        "usage trial is missing from the verified blind report",
      )
    }
    if is_paired {
      paired_calls.push(call)
    } else {
      unpaired_calls.push(call)
    }
  }
  fields["score_report_sha256"] = Json::string(score.archive.sha256)
  fields["paired"] = usage_trial_group(paired, paired_calls)
  fields["unpaired"] = usage_trial_group(unpaired, unpaired_calls)
}

///|
fn blind_usage_report(
  cohort : BlindCohort,
  freeze_path : String,
  usage_path : String,
  report? : String,
) -> (String, Bool) raise AnswerError {
  let freeze = verify_blind_cohort_freeze(cohort, freeze_path)
  let usage = read_saved_file(usage_path, "usage TSV")
  let calls = load_blind_usage(cohort, usage.content)
  let fields : Map[String, Json] = {
    "schema_version": Json::number(1.0),
    "mode": Json::string(cohort.mode),
    "freeze_sha256": Json::string(freeze.sha256),
    "usage_sha256": Json::string(usage.sha256),
    "a": usage_by_variant(calls, "a"),
    "b": usage_by_variant(calls, "b"),
    "calls": Json::array(calls.map(fn(call) { call.as_json() })),
  }
  if calls.is_empty() {
    fields["warning"] = Json::string("EMPTY_USAGE_LEDGER")
  }
  if report is Some(path) {
    let score = read_verified_blind_score(cohort, freeze_path, path)
    if score.freeze_sha256 != Json::string(freeze.sha256) {
      raise InvalidAnswer("blind freeze changed while checking usage")
    }
    add_paired_usage(fields, calls, score)
    return (Json::object(fields).stringify(), score.complete)
  }
  (Json::object(fields).stringify(), true)
}
