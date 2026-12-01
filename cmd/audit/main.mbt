///|
extern "js" fn read_utf8(path : String) -> String =
  #| (path) => require("node:fs").readFileSync(path, "utf8")

///|
extern "js" fn report_cli_error(message : String) -> Unit =
  #| (message) => { console.error(message); process.exitCode = 1; }

///|
fn main raise {
  let args = @env.args()
  if args.length() == 6 && args[2] == "--json-answer" {
    let raw = read_file_with_sha256(args[5])
    if raw[0] != "" {
      report_cli_error("cannot read raw JSON answer as UTF-8 (\{raw[0]})")
      return
    }
    try {
      let reference = @ledger.parse_table(read_utf8(args[4]), reference=true)
      let answer = @ledger.parse_json_answer(raw[1])
      println(@ledger.compare(read_utf8(args[3]), reference, answer))
    } catch {
      @ledger.InvalidInput(message) => report_cli_error(message)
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
    println(@ledger.check_splits(read_utf8(args[3]))) catch {
      @ledger.InvalidInput(message) => report_cli_error(message)
    }
    return
  }
  if args.length() == 5 && args[2] == "--batch" && args[4] == "--json" {
    println(@ledger.compare_batch_json(load_batch(args[3])).stringify())
    return
  }
  if args.length() == 4 && args[2] == "--batch" {
    println(@ledger.compare_batch(load_batch(args[3])))
    return
  }
  if args.length() != 5 && args.length() != 6 {
    abort(
      "usage: audit SOURCE.txt REFERENCE.tsv CANDIDATE.tsv [CANDIDATE_B.tsv]\n       audit --json-answer SOURCE.txt REFERENCE.tsv ANSWER.json\n       audit --batch MANIFEST.tsv [--json]\n       audit --check-splits SPLITS.tsv\n       audit --import-answer MANIFEST.tsv\n       audit --replay-answer MANIFEST.tsv RECEIPT.json",
    )
  }
  let source = read_utf8(args[2])
  let reference = @ledger.parse_table(read_utf8(args[3]), reference=true)
  let candidate = @ledger.parse_table(read_utf8(args[4]), reference=false)
  if args.length() == 6 {
    let second = @ledger.parse_table(read_utf8(args[5]), reference=false)
    println(@ledger.compare_versions(source, reference, candidate, second))
  } else {
    println(@ledger.compare(source, reference, candidate))
  }
}
