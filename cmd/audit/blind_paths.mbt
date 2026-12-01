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
