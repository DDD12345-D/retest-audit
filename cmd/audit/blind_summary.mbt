///|
fn summary_object(value : Json?) -> Map[String, Json] raise AnswerError {
  guard value is Some(Object(fields)) else {
    raise InvalidAnswer("cannot interpret a verified blind summary object")
  }
  fields
}

///|
fn summary_array(value : Json?) -> Array[Json] raise AnswerError {
  guard value is Some(Array(items)) else {
    raise InvalidAnswer("cannot interpret a verified blind summary list")
  }
  items
}

///|
fn summary_count(
  fields : Map[String, Json],
  name : String,
) -> Int32 raise AnswerError {
  guard fields.get(name) is Some(Number(value, ..)) else {
    raise InvalidAnswer("cannot interpret blind summary count \{name}")
  }
  value.to_int()
}

///|
fn summary_string(
  fields : Map[String, Json],
  name : String,
) -> String raise AnswerError {
  guard fields.get(name) is Some(String(text)) else {
    raise InvalidAnswer("cannot interpret blind summary field \{name}")
  }
  text
}

///|
fn summary_parse(text : String) -> Map[String, Json] raise AnswerError {
  let value = @json.parse(text) catch {
    _ => raise InvalidAnswer("cannot interpret a verified blind report")
  }
  summary_object(Some(value))
}

///|
fn summary_correct_keys(slot : Map[String, Json]) -> Int32 raise AnswerError {
  let evaluation = summary_object(slot.get("evaluation"))
  summary_count(summary_object(evaluation.get("score")), "correct_keys")
}

///|
priv struct SummaryRates {
  mut a : @bigint.BigInt
  mut b : @bigint.BigInt
  mut denominator : @bigint.BigInt
}

///|
fn SummaryRates::new() -> SummaryRates {
  { a: 0, b: 0, denominator: 1, }
}

///|
fn SummaryRates::add(
  self : SummaryRates,
  keys : Int32,
  a : Int32,
  b : Int32,
) -> Unit {
  // Share the least common denominator so repeated trial sizes do not
  // grow it. Both sums stay exact regardless of the order of the trials.
  let size = @bigint.BigInt::from_int(keys)
  let gcd = for x = self.denominator, y = size; !y.is_zero(); {
    continue y, x % y
  } nobreak {
    x
  }
  let scale = size / gcd
  let weight = self.denominator / gcd
  self.a = self.a * scale + @bigint.BigInt::from_int(a) * weight
  self.b = self.b * scale + @bigint.BigInt::from_int(b) * weight
  self.denominator *= scale
}

///|
fn summary_percent(n : @bigint.BigInt, d : @bigint.BigInt) -> String {
  // Round once, half up, to hundredths of a percent.
  let hundredths = ((n * 20000 + d) / (d * 2)).to_int()
  let decimals = hundredths % 100
  let padding = if decimals < 10 { "0" } else { "" }
  "\{hundredths / 100}.\{padding}\{decimals}%"
}

///|
priv struct SummaryChanges {
  mut count : Int32
  examples : Array[String]
}

///|
fn markdown_identifier(value : String) -> String {
  "`" +
  Json::string(value)
  .stringify()
  .replace_all(old="`", new="\\u0060")
  .replace_all(old="\u{2028}", new="\\u2028")
  .replace_all(old="\u{2029}", new="\\u2029") +
  "`"
}

///|
fn SummaryChanges::add(
  self : SummaryChanges,
  trial : String,
  items : Array[Json],
  findings_field : String,
) -> Unit raise AnswerError {
  self.count += items.length()
  for item in items {
    if self.examples.length() >= 2 {
      break
    }
    let key_data = summary_object(Some(item))
    let key = markdown_identifier(summary_string(key_data, "key"))
    let findings = summary_array(key_data.get(findings_field))
    for finding in findings {
      let details = summary_object(Some(finding))
      if details.get("evidence") is Some(Object(evidence)) {
        let line = summary_count(evidence, "line")
        self.examples.push(
          "试验 \{trial}，原文第 \{line} 行，键 \{key}",
        )
        break
      }
    }
  }
}

///|
fn summarize_blind_cohort(
  cohort : BlindCohort,
  freeze : String,
  report : String,
) -> (String, Bool) raise AnswerError {
  let archived = read_saved_file(report, "blind report")
  let (diff, complete) = score_blind_cohort(
    cohort,
    freeze,
    Some(archived),
    differences=true,
  )
  let score = summary_parse(archived.content)
  let changes = summary_parse(diff)
  let paired = summary_object(score.get("paired"))
  let pairs = summary_count(paired, "trials")
  let keys = summary_count(paired, "reference_keys")
  let mut both_missing = 0
  let mut one_missing = 0
  let mut invalid_without_missing = 0
  let mut invalid_slots = 0
  let mut wins = 0
  let mut ties = 0
  let mut losses = 0
  let rates = SummaryRates::new()
  for trial in summary_array(score.get("trials")) {
    let row = summary_object(Some(trial))
    let a_slot = summary_object(row.get("a"))
    let b_slot = summary_object(row.get("b"))
    let a = summary_string(a_slot, "status")
    let b = summary_string(b_slot, "status")
    invalid_slots += (if a == "invalid" { 1 } else { 0 }) +
      (if b == "invalid" { 1 } else { 0 })
    match (a, b) {
      ("missing", "missing") => both_missing += 1
      ("missing", _) | (_, "missing") => one_missing += 1
      ("invalid", _) | (_, "invalid") => invalid_without_missing += 1
      ("scored", "scored") => {
        let denominator = summary_count(row, "reference_keys")
        let correct_a = summary_correct_keys(a_slot)
        let correct_b = summary_correct_keys(b_slot)
        rates.add(denominator, correct_a, correct_b)
        if correct_b > correct_a {
          wins += 1
        } else if correct_b < correct_a {
          losses += 1
        } else {
          ties += 1
        }
      }
      _ => ()
    }
  }
  let fixed : SummaryChanges = { count: 0, examples: [], }
  let regressed : SummaryChanges = { count: 0, examples: [], }
  let mut a_extra = 0
  let mut b_extra = 0
  for trial in summary_array(changes.get("trials")) {
    let row = summary_object(Some(trial))
    if row.get("changes") is Some(Object(change)) {
      let trial_id = markdown_identifier(summary_string(row, "trial_id"))
      fixed.add(trial_id, summary_array(change.get("fixed_keys")), "a_findings")
      regressed.add(
        trial_id,
        summary_array(change.get("regressed_keys")),
        "b_findings",
      )
      let extra = summary_object(change.get("extra_keys"))
      a_extra += summary_array(extra.get("a")).length()
      b_extra += summary_array(extra.get("b")).length()
    }
  }
  let comparison = if pairs == 0 {
    "没有双侧均有效的试验，共同分母为 0。"
  } else {
    let a = summary_count(paired, "a_correct_keys")
    let b = summary_count(paired, "b_correct_keys")
    "双侧均有效 \{pairs} 项，共同分母 \{keys} 键。A 答对 \{a}/\{keys}，B 答对 \{b}/\{keys}，正确键净差 \{b - a}。"
  }
  let trial_comparison = if pairs == 0 {
    "等试验权正确率和试验胜/平/负不可计算。"
  } else {
    let denominator = rates.denominator * @bigint.BigInt::from_int(pairs)
    let a_rate = summary_percent(rates.a, denominator)
    let b_rate = summary_percent(rates.b, denominator)
    "等试验权正确率（\{pairs} 项）A 为 \{a_rate}，B 为 \{b_rate}。按每项正确键数比较，B 相对 A 胜 \{wins}、平 \{ties}、负 \{losses}。"
  }
  let planned = summary_count(score, "planned")
  let mode = summary_string(score, "mode")
  let rules = summary_string(score, "scoring_rules")
  let freeze_sha = summary_string(score, "freeze_sha256")
  let out = [
    "# 质检转录对账摘要",
    "",
    "计划 \{planned} 项，其中双侧均有效 \{pairs} 项、双缺 \{both_missing} 项、单缺 \{one_missing} 项、两侧均到达但有无效答卷 \{invalid_without_missing} 项。共 \{invalid_slots} 个无效槽，包含读取或格式错误。",
    "",
    comparison,
    trial_comparison,
    "按核准键合计时，每个核准键权重相同。等试验权把各试验正确率相加，再除以有效配对试验数。两种结果只描述该配对子集，缺答和无效答卷均不计入。",
    "",
    "同一配对子集内，从 A 到 B 修复 \{fixed.count} 个核准键，新错 \{regressed.count} 个核准键。",
  ]
  for example in fixed.examples {
    out.push("- 修复：\{example}")
  }
  for example in regressed.examples {
    out.push("- 新错：\{example}")
  }
  out.push("")
  out.push(
    "额外键单列，同一配对子集内 A 有 \{a_extra} 个，B 有 \{b_extra} 个。",
  )
  out.push("")
  out.push("评测模式 `\{mode}`，评分规则 `\{rules}`。")
  out.push("- 冻结 SHA-256 `\{freeze_sha}`")
  out.push("- 评分报告 SHA-256 `\{archived.sha256}`")
  (out.join("\n"), complete)
}
