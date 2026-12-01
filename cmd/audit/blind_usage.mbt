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
  let lines = text
    .strip_prefix("\u{FEFF}")
    .unwrap_or(text[:])
    .split("\n")
    .collect()
  let header = "call_id\ttrial_id\tvariant\tstatus\tretry_of\tinput_tokens\toutput_tokens"
  if lines[0].trim(char_set="\r").to_owned() != header {
    raise InvalidAnswer("usage TSV line 1: unexpected header")
  }
  let calls : Array[UsageCall] = []
  let seen : Map[String, UsageCall] = Map([])
  for i in 1..<lines.length() {
    let line = lines[i].trim(char_set="\r").to_owned()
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
fn blind_usage_report(
  cohort : BlindCohort,
  freeze_path : String,
  usage_path : String,
) -> String raise AnswerError {
  let freeze = verify_blind_cohort_freeze(cohort, freeze_path)
  let usage = read_saved_file(usage_path, "usage TSV")
  let calls = load_blind_usage(cohort, usage.content)
  Json::object({
    "schema_version": Json::number(1.0),
    "mode": Json::string(cohort.mode),
    "freeze_sha256": Json::string(freeze.sha256),
    "usage_sha256": Json::string(usage.sha256),
    "a": usage_groups(calls.filter(fn(call) { call.variant == "a" })),
    "b": usage_groups(calls.filter(fn(call) { call.variant == "b" })),
    "calls": Json::array(
      calls.map(fn(call) {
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
      }),
    ),
  }).stringify()
}
