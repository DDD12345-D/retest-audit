///|
suberror ManifestError {
  BadManifest(String)
}

///|
priv enum BatchFormat {
  ReferenceTsv
  CandidateTsv
  CandidateJson
}

///|
extern "js" fn resolve_batch_path(manifest : String, file : String) -> String =
  #| (manifest, file) => require("node:path").resolve(require("node:path").dirname(manifest), file)

///|
fn batch_input(
  manifest : String,
  file : String,
  label : String,
  errors : Array[String],
) -> String? {
  let result = read_file_with_sha256(resolve_batch_path(manifest, file))
  if result[0] == "" {
    Some(result[1])
  } else {
    errors.push("\{label}: cannot read UTF-8 input (\{result[0]})")
    None
  }
}

///|
fn batch_table(
  content : String?,
  label : String,
  format : BatchFormat,
  errors : Array[String],
) -> Array[@ledger.Row]? {
  guard content is Some(text) else { return None }
  Some(
    match format {
      ReferenceTsv => @ledger.parse_table(text, reference=true)
      CandidateTsv => @ledger.parse_table(text, reference=false)
      CandidateJson => @ledger.parse_json_answer(text)
    },
  ) catch {
    @ledger.InvalidInput(message) => {
      errors.push("\{label}: \{message}")
      None
    }
  }
}

///|
fn batch_candidate(
  manifest : String,
  path : String,
  format : String,
  label : String,
  errors : Array[String],
) -> Array[@ledger.Row]? {
  let kind = match format {
    "tsv" => CandidateTsv
    "json" => CandidateJson
    _ => {
      errors.push("\{label}_format: expected tsv or json")
      return None
    }
  }
  batch_table(batch_input(manifest, path, label, errors), label, kind, errors)
}

///|
fn load_batch(manifest : String) -> Array[@ledger.Trial] raise ManifestError {
  let file = read_file_with_sha256(manifest)
  if file[0] != "" {
    raise BadManifest("cannot read batch TSV (\{file[0]})")
  }
  let text = file[1]
  let lines = text
    .strip_prefix("\u{FEFF}")
    .unwrap_or(text[:])
    .split("\n")
    .collect()
  let base = "trial_id\tsource\treference\tcandidate_a\tcandidate_b"
  let header = lines[0].strip_suffix("\r").unwrap_or(lines[0]).to_owned()
  let columns = if header == base {
    5
  } else if header == base + "\tcandidate_a_format\tcandidate_b_format" {
    7
  } else {
    raise BadManifest("batch TSV line 1: unexpected header")
  }
  let trials : Array[@ledger.Trial] = []
  let errors : Array[String] = []
  let ids : Map[String, Int32] = Map([])
  for i in 1..<lines.length() {
    let line = lines[i].strip_suffix("\r").unwrap_or(lines[i]).to_owned()
    if line == "" {
      continue
    }
    let fields = line.split("\t").map(fn(f) { f.to_owned() }).collect()
    let at = "batch TSV line \{i + 1}"
    if fields.length() != columns || fields[1:].any(fn(f) { f.is_blank() }) {
      let count = if columns == 5 { "five" } else { "seven" }
      errors.push("\{at}: expected \{count} nonempty columns")
      continue
    }
    let id = fields[0]
    @ledger.validate_batch_trial_id(id) catch {
      @ledger.InvalidInput(message) => {
        errors.push("\{at} trial_id: \{message}")
        continue
      }
    }
    if ids.get(id) is Some(first_line) {
      errors.push(
        "\{at} trial \{id}: repeated ID (first at line \{first_line})",
      )
    } else {
      ids[id] = i + 1
    }
    let label = "\{at} trial \{id}"
    let source = batch_input(manifest, fields[1], label + " source", errors)
    let reference = batch_table(
      batch_input(manifest, fields[2], label + " reference", errors),
      label + " reference",
      ReferenceTsv,
      errors,
    )
    let first = batch_candidate(
      manifest,
      fields[3],
      if columns == 7 {
        fields[5]
      } else {
        "tsv"
      },
      label + " candidate_a",
      errors,
    )
    let second = batch_candidate(
      manifest,
      fields[4],
      if columns == 7 {
        fields[6]
      } else {
        "tsv"
      },
      label + " candidate_b",
      errors,
    )
    if (source, reference) is (Some(src), Some(ref_rows)) {
      @ledger.validate_reference(src, ref_rows) catch {
        @ledger.InvalidInput(message) =>
          errors.push("\{label} reference: \{message}")
      }
    }
    if (source, reference, first, second)
      is (Some(source), Some(reference), Some(first), Some(second)) {
      trials.push({ id, source, reference, first, second, })
    }
  }
  if !errors.is_empty() {
    raise BadManifest(errors.join("\n"))
  }
  if trials.is_empty() {
    raise BadManifest("batch TSV contains no trials")
  }
  trials
}
