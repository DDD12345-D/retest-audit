///|
extern "js" fn blind_file_keys(file : String) -> FixedArray[String] =
  #| (file) => {
  #|   const fs = require("node:fs");
  #|   const path = require("node:path");
  #|   const nameKey = (name) => {
  #|     if (process.platform !== "win32") return "path:" + name;
  #|     // Fold each code point independently: a final Σ must still match σ.
  #|     // Keep expanding mappings such as İ distinct from i + combining dot.
  #|     let key = "path:";
  #|     for (const ch of name) {
  #|       const lower = ch.toLowerCase();
  #|       key += lower.length === ch.length ? lower : ch;
  #|     }
  #|     return key;
  #|   };
  #|   const keys = [nameKey(file)];
  #|
  #|   // Resolve existing parent directories even before the answer arrives.
  #|   let ancestor = file;
  #|   const missing = [];
  #|   while (true) {
  #|     try {
  #|       keys.push(nameKey(path.join(fs.realpathSync.native(ancestor), ...missing.reverse())));
  #|       break;
  #|     } catch (error) {
  #|       const parent = path.dirname(ancestor);
  #|       if (error.code !== "ENOENT" || parent === ancestor) break;
  #|       missing.push(path.basename(ancestor));
  #|       ancestor = parent;
  #|     }
  #|   }
  #|
  #|   // The canonical path alone cannot identify two hard links.
  #|   try {
  #|     const stat = fs.statSync(file, { bigint: true });
  #|     if (stat.isFile() && stat.ino !== 0n) {
  #|       const known = process.platform === "win32" && stat.dev > 0n && stat.ino > 0n;
  #|       keys.push((known ? "win-file:" : "file:") + stat.dev + ":" + stat.ino);
  #|     }
  #|   } catch {
  #|     // Unreadable and missing answers are classified when scoring.
  #|   }
  #|   return [...new Set(keys)];
  #| }

///|
extern "js" fn blind_answer_slot_status(file : String) -> String =
  #| (file) => {
  #|   const fs = require("node:fs");
  #|   const path = require("node:path");
  #|   let current = file;
  #|   while (true) {
  #|     try {
  #|       fs.lstatSync(current);
  #|     } catch (error) {
  #|       const parent = path.dirname(current);
  #|       if (error.code !== "ENOENT" || parent === current) return error.code || "STAT_ERROR";
  #|       current = parent;
  #|       continue;
  #|     }
  #|     if (current === file) return "present";
  #|     // A dangling link or a non-directory ancestor cannot confirm absence.
  #|     try {
  #|       return fs.statSync(current).isDirectory() ? "absent" : "ENOTDIR";
  #|     } catch (error) {
  #|       return error.code || "STAT_ERROR";
  #|     }
  #|   }
  #| }

///|
extern "js" fn blind_parent_keys(key : String) -> FixedArray[String] =
  #| (key) => {
  #|   if (!key.startsWith("path:")) return [];
  #|   const { dirname } = require("node:path");
  #|   const parents = [];
  #|   let current = key.slice(5);
  #|   while (dirname(current) !== current) {
  #|     current = dirname(current);
  #|     parents.push("path:" + current);
  #|   }
  #|   return parents;
  #| }

///|
/// Only present, ordinary files with a usable device and file identifier
/// can override a collision of Windows folded names.
fn windows_file_id(keys : FixedArray[String]) -> String? {
  for key in keys {
    if key.has_prefix("win-file:") {
      return Some(key)
    }
  }
  None
}

///|
fn aliases_reference(
  reference : FixedArray[String],
  input : FixedArray[String],
) -> Bool {
  match (windows_file_id(reference), windows_file_id(input)) {
    (Some(a), Some(b)) => a == b
    _ => input.any(fn(key) { reference.contains(key) })
  }
}

///|
fn register_answer_path(
  seen : Map[String, Bool],
  path : String,
  at : String,
  require_empty~ : Bool = false,
) -> Unit raise AnswerError {
  // Windows folding can merge distinct files (K and K). Keep their folded
  // names for comparisons with unresolved slots, in either arrival order.
  // Preflight always reserves files (true) and required directories (false).
  let keys = blind_file_keys(path)
  let identified = !require_empty && windows_file_id(keys) is Some(_)
  for key in keys {
    if seen.get(key) is Some(true) ||
      (!identified && seen.get("known:" + key) is Some(true)) {
      raise InvalidAnswer("\{at}: answer paths must be unique across slots")
    }
    if require_empty {
      let parents = blind_parent_keys(key)
      if seen.get(key) is Some(false) ||
        parents.any(fn(parent) { seen.get(parent) is Some(true) }) {
        raise InvalidAnswer("\{at}: an answer file cannot contain another slot")
      }
      for parent in parents {
        seen[parent] = false
      }
    }
    if identified && key.has_prefix("path:") {
      seen["known:" + key] = true
    } else {
      seen[key] = true
    }
  }
}

///|
fn normalized_input(text : String) -> String {
  text
  .strip_prefix("\u{FEFF}")
  .unwrap_or(text[:])
  .to_owned()
  .replace_all(old="\r\n", new="\n")
}

///|
/// Manifest fields that forbid edge whitespace are checked without rewriting
/// their original contents. Measurement keys and literal quotations allow it.
fn invalid_required_field(field : String) -> Bool {
  field.is_empty() ||
  field.trim_by(Char::is_whitespace).length() != field.length() ||
  field.contains("\r")
}

///|
fn require_empty_answer_slot(
  trial : String,
  variant : String,
  path : String,
) -> Unit raise AnswerError {
  let status = blind_answer_slot_status(path)
  if status == "absent" {
    return
  }
  let at = "blind freeze trial \{Json::string(trial).stringify()}, variant \{variant}"
  if status == "present" {
    raise InvalidAnswer("\{at}: planned answer path already exists")
  }
  raise InvalidAnswer("\{at}: cannot confirm answer path is absent (\{status})")
}
