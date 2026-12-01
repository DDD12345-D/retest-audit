///|
priv struct SplitDeclaration {
  group : String
  split : String
  line : Int32
}

///|
/// Check declared provenance only. Paths and IDs do not imply common
/// provenance without a shared source_group_id.
pub fn check_splits(text : String) -> String raise AuditError {
  let lines = text
    .strip_prefix("\u{FEFF}")
    .unwrap_or(text[:])
    .split("\n")
    .collect()
  let header = "trial_id\tsource_group_id\tsplit\tsource\treference\tcandidate"
  if lines.is_empty() || lines[0].trim(char_set="\r").to_owned() != header {
    raise InvalidInput(
      "unexpected split TSV header: source_group_id is required",
    )
  }
  let trials : Map[String, SplitDeclaration] = Map([])
  let groups : Map[String, SplitDeclaration] = Map([])
  let mut rows = 0
  for i in 1..<lines.length() {
    let line = lines[i].trim(char_set="\r").to_owned()
    if line == "" {
      continue
    }
    let fields = line.split("\t").map(fn(v) { v.to_owned() }).collect()
    if fields.length() != 6 || fields.any(fn(v) { v.is_blank() }) {
      raise InvalidInput(
        "split TSV line \{i + 1}: expected six nonempty columns",
      )
    }
    let trial = fields[0]
    let group = fields[1]
    let split = fields[2]
    if trial != trial.trim().to_owned() || group != group.trim().to_owned() {
      raise InvalidInput(
        "split TSV line \{i + 1}: trial and source group IDs must not have edge whitespace",
      )
    }
    if split != "development" && split != "holdout" {
      raise InvalidInput(
        "split TSV line \{i + 1}: expected development or holdout",
      )
    }
    let entry = { group, split, line: i + 1, }
    if trials.get(trial) is Some(first) {
      if first.group != group || first.split != split {
        raise InvalidInput(
          "trial \{trial} has conflicting group or split at lines \{first.line} and \{entry.line}",
        )
      }
    } else {
      trials[trial] = entry
    }
    if groups.get(group) is Some(first) {
      if first.split != split {
        raise InvalidInput(
          "source group \{group} crosses \{first.split}/\{split} at lines \{first.line} and \{entry.line}",
        )
      }
    } else {
      groups[group] = entry
    }
    rows += 1
  }
  if rows == 0 {
    raise InvalidInput("split TSV must contain at least one row")
  }
  "SPLITS OK rows=\{rows} trials=\{trials.length()} source_groups=\{groups.length()}"
}
