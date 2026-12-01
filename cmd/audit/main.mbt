///|
extern "js" fn report_cli_error(message : String) -> Unit =
  #| (message) => { console.error(message); process.exitCode = 1; }

///|
extern "js" fn report_incomplete_blind_trial() -> Unit =
  #| () => { process.exitCode = 2; }

///|
fn main raise {
  let args = @env.args()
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
        ),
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
  if (args.length() == 5 && args[2] == "--freeze-blind-set") ||
    (args.length() == 6 && args[2] == "--score-blind-set") ||
    (
      args.length() == 7 &&
      (args[2] == "--replay-blind-set" || args[2] == "--diff-blind-set")
    ) {
    try {
      let cohort = load_blind_cohort(args[3], args[4])
      if args.length() == 5 {
        println(cohort.freeze)
      } else {
        let replay = if args.length() == 7 { Some(args[6]) } else { None }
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
  if args.length() == 6 && args[2] == "--json-answer" {
    try {
      let source = read_saved_file(args[3], "source").content
      let reference = @ledger.parse_table(
        read_saved_file(args[4], "reference").content,
        reference=true,
      )
      let answer = @ledger.parse_json_answer(
        read_saved_file(args[5], "raw JSON answer").content,
      )
      println(@ledger.compare(source, reference, answer))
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
  if args.length() == 4 && args[2] == "--check-splits" {
    println(@ledger.check_splits(read_saved_file(args[3], "split TSV").content)) catch {
      InvalidAnswer(message) | @ledger.InvalidInput(message) =>
        report_cli_error(message)
      _ => report_cli_error("cannot validate input")
    }
    return
  }
  if args.length() == 5 && args[2] == "--batch" && args[4] == "--json" {
    let trials = load_batch(args[3]) catch {
      BadManifest(message) => {
        report_cli_error(message)
        return
      }
    }
    println(@ledger.compare_batch_json(trials).stringify())
    return
  }
  if args.length() == 4 && args[2] == "--batch" {
    let trials = load_batch(args[3]) catch {
      BadManifest(message) => {
        report_cli_error(message)
        return
      }
    }
    println(@ledger.compare_batch(trials))
    return
  }
  if args.length() != 5 && args.length() != 6 {
    abort(
      "usage: audit SOURCE.txt REFERENCE.tsv CANDIDATE.tsv [CANDIDATE_B.tsv]\n       audit --json-answer SOURCE.txt REFERENCE.tsv ANSWER.json\n       audit --batch MANIFEST.tsv [--json]\n       audit --check-batch MANIFEST.tsv\n       audit --check-splits SPLITS.tsv\n       audit --check-evidence SOURCE.txt REFERENCE.tsv\n       audit --show-evidence SOURCE.txt REFERENCE.tsv KEY\n       audit --import-answer MANIFEST.tsv\n       audit --replay-answer MANIFEST.tsv RECEIPT.json\n       audit --seal-holdout SPLITS.tsv MANIFEST.tsv\n       audit --replay-holdout SPLITS.tsv MANIFEST.tsv SEAL.json\n       audit --freeze-blind SPLITS.tsv PLAN.tsv\n       audit --score-blind SPLITS.tsv PLAN.tsv FREEZE.json A.json B.json\n       audit --replay-blind SPLITS.tsv PLAN.tsv FREEZE.json A.json B.json REPORT.json\n       audit --freeze-blind-set SPLITS.tsv SET.tsv\n       audit --score-blind-set SPLITS.tsv SET.tsv FREEZE.json\n       audit --replay-blind-set SPLITS.tsv SET.tsv FREEZE.json REPORT.json\n       audit --diff-blind-set SPLITS.tsv SET.tsv FREEZE.json REPORT.json\n       audit --export-blind-request SPLITS.tsv SET.tsv FREEZE.json TRIAL_ID a|b\n       audit --record-blind-response SPLITS.tsv SET.tsv FREEZE.json TRIAL_ID a|b REQUEST.json META.tsv\n       audit --verify-blind-response SPLITS.tsv SET.tsv FREEZE.json TRIAL_ID a|b REQUEST.json META.tsv RECEIPT.json",
    )
  }
  try {
    let source = read_saved_file(args[2], "source").content
    let reference = @ledger.parse_table(
      read_saved_file(args[3], "reference").content,
      reference=true,
    )
    let candidate = @ledger.parse_table(
      read_saved_file(args[4], "candidate_a").content,
      reference=false,
    )
    if args.length() == 6 {
      let second = @ledger.parse_table(
        read_saved_file(args[5], "candidate_b").content,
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
