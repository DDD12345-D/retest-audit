///|
extern "js" fn report_cli_error(message : String) -> Unit =
  #| (message) => { console.error(message); process.exitCode = 1; }

///|
fn report_cli_usage() -> Unit {
  report_cli_error("Invalid arguments. Run audit --help for usage.")
}

///|
extern "js" fn report_incomplete_blind_trial() -> Unit =
  #| () => { process.exitCode = 2; }

///|
fn cli_help() -> String {
  (
    #|Usage: audit [--] SOURCE.txt REFERENCE.tsv CANDIDATE.tsv [CANDIDATE_B.tsv]
    #|       audit --help | -h
    #|       audit --json-answer SOURCE.txt REFERENCE.tsv ANSWER.json
    #|       audit --explain-interaction SOURCE.txt REFERENCE.tsv CANDIDATE [--json-answer]
    #|       audit --batch MANIFEST.tsv [--json]
    #|       audit --check-batch MANIFEST.tsv
    #|       audit --check-splits SPLITS.tsv [--source-bytes | --source-text]
    #|       audit --check-evidence SOURCE.txt REFERENCE.tsv
    #|       audit --show-evidence SOURCE.txt REFERENCE.tsv KEY
    #|       audit --import-answer MANIFEST.tsv
    #|       audit --replay-answer MANIFEST.tsv RECEIPT.json
    #|       audit --seal-holdout SPLITS.tsv MANIFEST.tsv
    #|       audit --replay-holdout SPLITS.tsv MANIFEST.tsv SEAL.json
    #|       audit --freeze-blind SPLITS.tsv PLAN.tsv
    #|       audit --score-blind SPLITS.tsv PLAN.tsv FREEZE.json A.json B.json
    #|       audit --replay-blind SPLITS.tsv PLAN.tsv FREEZE.json A.json B.json REPORT.json
    #|       audit --freeze-blind-set SPLITS.tsv SET.tsv [--require-empty-slots]
    #|       audit --score-blind-set SPLITS.tsv SET.tsv FREEZE.json
    #|       audit --replay-blind-set SPLITS.tsv SET.tsv FREEZE.json REPORT.json
    #|       audit --diff-blind-set SPLITS.tsv SET.tsv FREEZE.json REPORT.json
    #|       audit --summarize-blind-set SPLITS.tsv SET.tsv FREEZE.json REPORT.json
    #|       audit --blind-usage SPLITS.tsv SET.tsv FREEZE.json USAGE.tsv [REPORT.json]
    #|       audit --check-blind-attempt SPLITS.tsv SET.tsv FREEZE.json REPORT.json USAGE.tsv CALL_ID REQUEST.json META.tsv RECEIPT.json [LINK.json]
    #|       audit --check-blind-links SPLITS.tsv SET.tsv FREEZE.json REPORT.json LINKS.tsv [--model-declarations]
    #|       audit --export-blind-request SPLITS.tsv SET.tsv FREEZE.json TRIAL_ID a|b
    #|       audit --record-blind-response SPLITS.tsv SET.tsv FREEZE.json TRIAL_ID a|b REQUEST.json META.tsv
    #|       audit --verify-blind-response SPLITS.tsv SET.tsv FREEZE.json TRIAL_ID a|b REQUEST.json META.tsv RECEIPT.json
  )
}

///|
fn cli_has_unexpected_option(args : Array[String]) -> Bool {
  let command = args.get(2).unwrap_or("")
  if command == "--" {
    return false
  }
  for i in 3..<args.length() {
    if !args[i].has_prefix("-") {
      continue
    }
    match (command, i, args[i]) {
      // Keys and IDs must retain their exact spelling, including leading dashes.
      ("--show-evidence", 5, _)
      | ("--export-blind-request", 6, _)
      | ("--record-blind-response", 6, _)
      | ("--verify-blind-response", 6, _)
      | ("--check-blind-attempt", 8, _) => ()
      ("--batch", 4, "--json")
      | ("--check-splits", 4, "--source-bytes" | "--source-text")
      | ("--freeze-blind-set", 5, "--require-empty-slots")
      | ("--check-blind-links", 8, "--model-declarations")
      | ("--explain-interaction", 6, "--json-answer") => ()
      _ => return true
    }
  }
  false
}

///|
fn main {
  let args = @env.args()
  let command = args.get(2).unwrap_or("")
  if (command == "--help" || command == "-h") && args.length() == 3 {
    println(cli_help())
    return
  }
  if cli_has_unexpected_option(args) {
    report_cli_usage()
    return
  }
  if (args.length() == 7 || args.length() == 8) && command == "--blind-usage" {
    try {
      let cohort = load_blind_cohort(args[3], args[4])
      let (usage, complete) = blind_usage_report(
        cohort,
        args[5],
        args[6],
        report?=args.get(7),
      )
      println(usage)
      if !complete {
        report_incomplete_blind_trial()
      }
    } catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  if command == "--check-blind-links" &&
    (
      args.length() == 8 ||
      (args.length() == 9 && args[8] == "--model-declarations")
    ) {
    try {
      let cohort = load_blind_cohort(args[3], args[4])
      let (coverage, complete) = blind_link_coverage(
        cohort,
        args[5],
        args[6],
        args[7],
        model_declarations=args.length() == 9,
      )
      println(coverage)
      if !complete {
        report_incomplete_blind_trial()
      }
    } catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  if args.length() == 7 && command == "--summarize-blind-set" {
    try {
      let cohort = load_blind_cohort(args[3], args[4])
      let (summary, complete) = summarize_blind_cohort(cohort, args[5], args[6])
      println(summary)
      if !complete {
        report_incomplete_blind_trial()
      }
    } catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  if (args.length() == 12 || args.length() == 13) &&
    command == "--check-blind-attempt" {
    try {
      let cohort = load_blind_cohort(args[3], args[4])
      let replay = args.get(12)
      println(
        check_blind_attempt(
          cohort,
          args[5],
          args[6],
          args[7],
          args[8],
          args[9],
          args[10],
          args[11],
          replay,
        ),
      )
    } catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  if (args.length() == 10 && args[2] == "--record-blind-response") ||
    (args.length() == 11 && args[2] == "--verify-blind-response") {
    try {
      let cohort = load_blind_cohort(args[3], args[4])
      let replay = if args.length() == 11 { Some(args[10]) } else { None }
      println(
        blind_response_receipt(
          cohort,
          args[5],
          args[6],
          args[7],
          args[8],
          args[9],
          replay,
        ).stringify(),
      )
    } catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  if args.length() == 8 && args[2] == "--export-blind-request" {
    try {
      let cohort = load_blind_cohort(args[3], args[4])
      println(export_blind_request(cohort, args[5], args[6], args[7]))
    } catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  let freeze_set = command == "--freeze-blind-set" &&
    (
      args.length() == 5 ||
      (args.length() == 6 && args[5] == "--require-empty-slots")
    )
  if freeze_set ||
    (args.length() == 6 && args[2] == "--score-blind-set") ||
    (
      args.length() == 7 &&
      (args[2] == "--replay-blind-set" || args[2] == "--diff-blind-set")
    ) {
    try {
      let cohort = load_blind_cohort(
        args[3],
        args[4],
        require_empty=freeze_set && args.length() == 6,
      )
      if freeze_set {
        println(cohort.freeze)
      } else {
        let replay = if args.length() == 7 {
          Some(read_saved_file(args[6], "blind report"))
        } else {
          None
        }
        let (report, complete) = score_blind_cohort(
          cohort,
          args[5],
          replay,
          differences=args[2] == "--diff-blind-set",
        )
        println(report)
        if !complete {
          report_incomplete_blind_trial()
        }
      }
    } catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  if (args.length() == 5 && args[2] == "--freeze-blind") ||
    (args.length() == 8 && args[2] == "--score-blind") ||
    (args.length() == 9 && args[2] == "--replay-blind") {
    try {
      let trial = load_blind_trial(args[3], args[4], read_blind_splits(args[3]))
      if args.length() == 5 {
        println(trial.freeze.stringify())
      } else {
        let replay = if args.length() == 9 { Some(args[8]) } else { None }
        let (report, complete) = score_blind_trial(
          trial,
          args[5],
          args[6],
          args[7],
          replay?,
        )
        println(report)
        if !complete {
          report_incomplete_blind_trial()
        }
      }
    } catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  if (args.length() == 5 && args[2] == "--seal-holdout") ||
    (args.length() == 6 && args[2] == "--replay-holdout") {
    let receipt = if args.length() == 6 { Some(args[5]) } else { None }
    println(holdout_seal(args[3], args[4], receipt?)) catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  if (args.length() == 5 && args[2] == "--check-evidence") ||
    (args.length() == 6 && args[2] == "--show-evidence") {
    try {
      let source = read_saved_file(args[3], "source").content
      let reference = @ledger.parse_table(
        read_saved_file(args[4], "reference").content,
        reference=true,
      )
      if args.length() == 5 {
        @ledger.validate_reference(source, reference)
        println("EVIDENCE OK reference_keys=\{reference.length()}")
      } else {
        println(@ledger.show_evidence(source, reference, args[5]))
      }
    } catch {
      InvalidAnswer(message) | @ledger.InvalidInput(message) =>
        report_cli_error(message)
      _ => report_cli_error("cannot validate input")
    }
    return
  }
  if args.length() == 4 && args[2] == "--check-batch" {
    let trials = load_batch(args[3]) catch {
      BadManifest(message) => {
        report_cli_error(message)
        return
      }
    }
    println("BATCH INPUT OK trials=\{trials.length()}")
    return
  }
  if (args.length() == 6 && command == "--json-answer") ||
    (
      command == "--explain-interaction" &&
      (args.length() == 6 || (args.length() == 7 && args[6] == "--json-answer"))
    ) {
    try {
      let source = read_saved_file(args[3], "source").content
      let reference = @ledger.parse_table(
        read_saved_file(args[4], "reference").content,
        reference=true,
      )
      let answer = if command == "--json-answer" || args.length() == 7 {
        @ledger.parse_json_answer(
          read_saved_file(args[5], "raw JSON answer").content,
        )
      } else {
        @ledger.parse_table(
          read_saved_file(args[5], "candidate_a").content,
          reference=false,
        )
      }
      if command == "--explain-interaction" {
        println(
          @ledger.explain_interaction(source, reference, answer).stringify(),
        )
      } else {
        println(@ledger.compare(source, reference, answer))
      }
    } catch {
      InvalidAnswer(message) | @ledger.InvalidInput(message) =>
        report_cli_error(message)
      _ => report_cli_error("cannot validate input")
    }
    return
  }
  if args.length() == 4 && args[2] == "--import-answer" {
    println(import_answer(args[3])) catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  if args.length() == 5 && args[2] == "--replay-answer" {
    println(replay_answer(args[3], args[4])) catch {
      InvalidAnswer(message) => report_cli_error(message)
    }
    return
  }
  if command == "--check-splits" &&
    (
      args.length() == 4 ||
      (
        args.length() == 5 &&
        (args[4] == "--source-bytes" || args[4] == "--source-text")
      )
    ) {
    try {
      let manifest = args[3]
      let text = read_saved_file(manifest, "split TSV").content
      let read_source = fn(source) {
        read_file_with_sha256(resolve_batch_path(manifest, source))
      }
      let bytes_digest = fn(source) {
        let read = read_source(source)
        if read[2] == "" {
          None
        } else {
          Some(read[2])
        }
      }
      let result = if args.length() == 4 {
        @ledger.check_splits(text)
      } else if args[4] == "--source-bytes" {
        @ledger.check_split_sources(text, bytes_digest)
      } else {
        @ledger.check_split_source_text(text, fn(source) {
          let read = read_source(source)
          if read[0] != "" {
            None
          } else {
            let text = read[1]
            Some(sha256_utf8(normalized_input(text)))
          }
        })
      }
      println(result)
    } catch {
      InvalidAnswer(message) | @ledger.InvalidInput(message) =>
        report_cli_error(message)
      _ => report_cli_error("cannot validate input")
    }
    return
  }
  if command == "--batch" &&
    (args.length() == 4 || (args.length() == 5 && args[4] == "--json")) {
    try {
      let trials = load_batch(args[3])
      if args.length() == 5 {
        println(@ledger.compare_batch_json(trials).stringify())
      } else {
        println(@ledger.compare_batch(trials))
      }
    } catch {
      BadManifest(message) | @ledger.InvalidInput(message) =>
        report_cli_error(message)
      _ => report_cli_error("cannot score batch")
    }
    return
  }
  let start = if command == "--" { 3 } else { 2 }
  let inputs = args.length() - start
  if (command.has_prefix("-") && command != "--") ||
    (inputs != 3 && inputs != 4) {
    report_cli_usage()
    return
  }
  try {
    let source = read_saved_file(args[start], "source").content
    let reference = @ledger.parse_table(
      read_saved_file(args[start + 1], "reference").content,
      reference=true,
    )
    let candidate = @ledger.parse_table(
      read_saved_file(args[start + 2], "candidate_a").content,
      reference=false,
    )
    if inputs == 4 {
      let second = @ledger.parse_table(
        read_saved_file(args[start + 3], "candidate_b").content,
        reference=false,
      )
      println(@ledger.compare_versions(source, reference, candidate, second))
    } else {
      println(@ledger.compare(source, reference, candidate))
    }
  } catch {
    InvalidAnswer(message) | @ledger.InvalidInput(message) =>
      report_cli_error(message)
    _ => report_cli_error("cannot validate input")
  }
}
