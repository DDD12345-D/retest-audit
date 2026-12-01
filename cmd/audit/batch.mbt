///|
suberror ManifestError {
  BadManifest(String)
}

///|
extern "js" fn resolve_batch_path(manifest : String, file : String) -> String =
  #| (manifest, file) => require("node:path").resolve(require("node:path").dirname(manifest), file)

///|
fn load_batch(manifest : String) -> Array[@ledger.Trial] raise {
  let lines = read_utf8(manifest).split("\n").collect()
  let header = "trial_id\tsource\treference\tcandidate_a\tcandidate_b"
  if lines.is_empty() || lines[0].trim_end().to_owned() != header {
    raise BadManifest("unexpected batch TSV header")
  }
  let trials : Array[@ledger.Trial] = []
  for i in 1..<lines.length() {
    let line = lines[i].trim(char_set="\r").to_owned()
    if line == "" {
      continue
    }
    let fields = line.split("\t").map(fn(f) { f.to_owned() }).collect()
    if fields.length() != 5 || fields.any(fn(f) { f.is_blank() }) {
      raise BadManifest(
        "batch TSV line \{i + 1}: expected five nonempty columns",
      )
    }
    let text = fn(column : Int32) {
      read_utf8(resolve_batch_path(manifest, fields[column]))
    }
    let trial = @ledger.Trial::{
      id: fields[0],
      source: text(1),
      reference: @ledger.parse_table(text(2), reference=true),
      first: @ledger.parse_table(text(3), reference=false),
      second: @ledger.parse_table(text(4), reference=false),
    } catch {
      @ledger.InvalidInput(message) =>
        raise BadManifest("trial \{fields[0]}: \{message}")
    }
    trials.push(trial)
  }
  trials
}
