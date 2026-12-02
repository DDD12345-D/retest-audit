///|
suberror AnswerError {
  InvalidAnswer(String)
}

///|
priv struct SavedFile {
  content : String
  sha256 : String
}

///|
priv struct SavedAnswer {
  receipt : String
  fields : Map[String, String]
  source : SavedFile
  reference : SavedFile
  normalized : SavedFile
}

///|
extern "js" fn read_file_with_sha256(path : String) -> FixedArray[String] =
  #| (path) => {
  #|   let hash = "";
  #|   try {
  #|     const bytes = require("node:fs").readFileSync(path);
  #|     hash = require("node:crypto").createHash("sha256").update(bytes).digest("hex");
  #|     const text = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(bytes);
  #|     return ["", text, hash];
  #|   } catch (error) {
  #|     return [error.code || "READ_ERROR", "", hash];
  #|   }
  #| }

///|
extern "js" fn is_absolute_file(path : String) -> Bool =
  #| (path) => require("node:path").posix.isAbsolute(path) || require("node:path").win32.isAbsolute(path) || /^[A-Za-z]:/.test(path)

///|
extern "js" fn sha256_utf8(text : String) -> String =
  #| (text) => require("node:crypto").createHash("sha256").update(text, "utf8").digest("hex")

///|
fn read_saved_file(
  path : String,
  label : String,
) -> SavedFile raise AnswerError {
  let result = read_file_with_sha256(path)
  if result[0] != "" {
    raise InvalidAnswer("cannot read \{label} as UTF-8 (\{result[0]})")
  }
  if result[1].is_blank() {
    raise InvalidAnswer("\{label} is empty")
  }
  { content: result[1], sha256: result[2], }
}

///|
fn parse_answer_manifest(
  text : String,
) -> Map[String, String] raise AnswerError {
  let columns = [
    "trial_id", "answer_id", "origin", "model_id", "model_version", "prompt_version",
    "raw_answer", "normalized_answer", "source", "reference",
  ]
  let fields : Map[String, String] = Map([])
  let lines = text
    .strip_prefix("\u{FEFF}")
    .unwrap_or(text[:])
    .split("\n")
    .collect()
  if lines.is_empty() ||
    lines[0].trim(char_set="\r").to_owned() != "field\tvalue" {
    raise InvalidAnswer(
      "answer manifest must start with field and value TSV headers",
    )
  }
  for i in 1..<lines.length() {
    let line = lines[i].trim(char_set="\r").to_owned()
    if line == "" {
      continue
    }
    let parts = line.split("\t").map(fn(s) { s.to_owned() }).collect()
    if parts.length() != 2 ||
      parts[1].is_blank() ||
      parts[1] != parts[1].trim().to_owned() ||
      parts[1].contains("\r") {
      raise InvalidAnswer(
        "answer manifest line \{i + 1}: expected a field and a nonempty value without edge whitespace",
      )
    }
    if !columns.contains(parts[0]) {
      raise InvalidAnswer("unknown answer manifest field: \{parts[0]}")
    }
    if fields.get(parts[0]) is Some(_) {
      raise InvalidAnswer("duplicate answer manifest field: \{parts[0]}")
    }
    fields[parts[0]] = parts[1]
  }
  for name in columns {
    if fields.get(name) is None {
      raise InvalidAnswer("missing answer manifest field: \{name}")
    }
  }
  match fields["origin"] {
    "manual" =>
      if fields["model_id"] != "not_applicable" ||
        fields["model_version"] != "not_applicable" ||
        fields["prompt_version"] != "not_applicable" {
        raise InvalidAnswer(
          "manual answers require not_applicable for model and prompt fields",
        )
      }
    "model" =>
      for field in ["model_id", "model_version", "prompt_version"] {
        if fields[field] == "not_applicable" {
          raise InvalidAnswer(
            "model answers require a value or unknown for \{field}",
          )
        }
      }
    _ => raise InvalidAnswer("origin must be manual or model")
  }
  fields
}

///|
fn load_saved_answer(manifest : String) -> SavedAnswer raise AnswerError {
  let input = read_saved_file(manifest, "answer manifest")
  let fields = parse_answer_manifest(input.content)
  let contents : Map[String, SavedFile] = Map([])
  let files : Map[String, Json] = Map([])
  for label in ["raw_answer", "normalized_answer", "source", "reference"] {
    let path = fields[label]
    if is_absolute_file(path) {
      raise InvalidAnswer("\{label} must be relative to the manifest")
    }
    let file = read_saved_file(resolve_batch_path(manifest, path), label)
    contents[label] = file
    files[label] = Json::object({
      "path": Json::string(path),
      "sha256": Json::string(file.sha256),
    })
  }
  let receipt = Json::object({
    "schema_version": Json::number(1.0),
    "trial_id": Json::string(fields["trial_id"]),
    "answer_id": Json::string(fields["answer_id"]),
    "origin": Json::string(fields["origin"]),
    "model_id": Json::string(fields["model_id"]),
    "model_version": Json::string(fields["model_version"]),
    "prompt_version": Json::string(fields["prompt_version"]),
    "manifest_sha256": Json::string(input.sha256),
    "files": Json::object(files),
  }).stringify()
  {
    receipt,
    fields,
    source: contents["source"],
    reference: contents["reference"],
    normalized: contents["normalized_answer"],
  }
}

///|
fn SavedAnswer::score(self : SavedAnswer) -> String raise AnswerError {
  try {
    let reference = @ledger.parse_table(self.reference.content, reference=true)
    let candidate = @ledger.parse_table(
      self.normalized.content,
      reference=false,
    )
    @ledger.compare(self.source.content, reference, candidate)
  } catch {
    @ledger.InvalidInput(message) => raise InvalidAnswer(message)
  }
}

///|
fn import_answer(manifest : String) -> String raise AnswerError {
  let answer = load_saved_answer(manifest)
  ignore(answer.score())
  answer.receipt
}

///|
fn replay_answer(
  manifest : String,
  receipt : String,
) -> String raise AnswerError {
  let answer = load_saved_answer(manifest)
  if read_saved_file(receipt, "answer receipt").content.trim_end().to_owned() !=
    answer.receipt {
    raise InvalidAnswer(
      "answer receipt does not match manifest and input file hashes",
    )
  }
  answer.score()
}
