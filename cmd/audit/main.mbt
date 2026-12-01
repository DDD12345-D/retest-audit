///|
extern "js" fn read_utf8(path : String) -> String =
  #| (path) => require("node:fs").readFileSync(path, "utf8")

///|
fn main raise {
  let args = @env.args()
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
      "usage: audit SOURCE.txt REFERENCE.tsv CANDIDATE.tsv [CANDIDATE_B.tsv]\n       audit --batch MANIFEST.tsv [--json]",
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
