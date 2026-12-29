///|
extern "js" fn blind_answer_keys(file : String) -> FixedArray[String] =
  #| (file) => {
  #|   const fs = require("node:fs");
  #|   const path = require("node:path");
  #|   const nameKey = (name) =>
  #|     "path:" + (process.platform === "win32" ? name.toLowerCase() : name);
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
  #|     if (stat.isFile() && stat.ino !== 0n) keys.push("file:" + stat.dev + ":" + stat.ino);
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
fn register_answer_path(
  seen : Map[String, Bool],
  path : String,
  at : String,
) -> Unit raise AnswerError {
  for key in blind_answer_keys(path) {
    if seen.get(key) is Some(_) {
      raise InvalidAnswer("\{at}: answer paths must be unique across slots")
    }
    seen[key] = true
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
