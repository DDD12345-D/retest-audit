///|
extern "js" fn read_utf8(path : String) -> String =
  #| (path) => require("node:fs").readFileSync(path, "utf8")

///|
fn main raise {
  let args = @env.args()
  if args.length() != 5 {
    abort("usage: audit SOURCE.txt REFERENCE.tsv CANDIDATE.tsv")
  }
  let source = read_utf8(args[2])
  let reference = @ledger.parse_table(read_utf8(args[3]), reference=true)
  let candidate = @ledger.parse_table(read_utf8(args[4]), reference=false)
  println(@ledger.compare(source, reference, candidate))
}
