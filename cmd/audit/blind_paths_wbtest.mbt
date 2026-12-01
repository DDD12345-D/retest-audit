///|
extern "js" fn blind_path_test_is_windows() -> Bool =
  #| () => process.platform === "win32"

///|
extern "js" fn setup_blind_path_test() -> String =
  #| () => {
  #|   const fs = require("node:fs");
  #|   const path = require("node:path");
  #|   const dir = fs.mkdtempSync(path.join(require("node:os").tmpdir(), "retest-paths-"));
  #|   for (const name of ["splits.tsv", "plan.tsv", "source.txt", "reference.tsv", "prompt-a.txt", "prompt-b.txt"])
  #|     fs.copyFileSync(path.join("fixtures", "blind", name), path.join(dir, name));
  #|   fs.mkdirSync(path.join(dir, "answers"));
  #|   fs.symlinkSync(path.join(dir, "answers"), path.join(dir, "linked"), process.platform === "win32" ? "junction" : "dir");
  #|   return dir;
  #| }

///|
extern "js" fn write_blind_path_test_file(
  file : String,
  content : String,
) -> Unit =
  #| (file, content) => require("node:fs").writeFileSync(file, content, "utf8")

///|
extern "js" fn add_blind_path_test_hardlink(
  target : String,
  link : String,
) -> Unit =
  #| (target, link) => require("node:fs").linkSync(target, link)

///|
fn blind_path_test_plan(file : String, first : String, second : String) -> Unit {
  write_blind_path_test_file(
    file,
    "plan\tanswer_a\tanswer_b\nplan.tsv\t\{first}\t\{second}\n",
  )
}

///|
fn assert_duplicate_blind_paths(splits : String, plan : String) -> Unit raise {
  let diagnostic = try {
    ignore(load_blind_cohort(splits, plan))
    abort("answer aliases passed cohort loading")
  } catch {
    InvalidAnswer(message) => message
  }
  assert_eq(
    diagnostic, "blind set line 2: answer paths must be unique across slots",
  )
}

///|
test "blind plans reject Windows case aliases before any answer is supplied" {
  guard blind_path_test_is_windows() else { return }
  let dir = setup_blind_path_test()
  let plan = dir + "/set.tsv"
  let splits = dir + "/splits.tsv"
  blind_path_test_plan(plan, "answers/arrived.json", "answers/ARRIVED.JSON")
  assert_duplicate_blind_paths(splits, plan)
  write_blind_path_test_file(
    dir + "/answers/arrived.json",
    read_utf8("fixtures/blind/response-b.json"),
  )
  assert_duplicate_blind_paths(splits, plan)
}

///|
test "blind plans resolve paths through an alias of an existing parent" {
  let dir = setup_blind_path_test()
  let plan = dir + "/set.tsv"
  blind_path_test_plan(
    plan, "answers/future/answer.json", "linked/future/answer.json",
  )
  assert_duplicate_blind_paths(dir + "/splits.tsv", plan)
}

///|
test "blind scoring accepts separate identical files and rejects a late hard link" {
  let dir = setup_blind_path_test()
  let plan = dir + "/set.tsv"
  let splits = dir + "/splits.tsv"
  let freeze_file = dir + "/freeze.json"
  blind_path_test_plan(plan, "answers/first.json", "answers/second.json")
  let frozen = load_blind_cohort(splits, plan)
  write_blind_path_test_file(freeze_file, frozen.freeze + "\n")
  let answer = read_utf8("fixtures/blind/response-b.json")
  write_blind_path_test_file(dir + "/answers/first.json", answer)
  let (one_report, complete) = score_blind_cohort(
    load_blind_cohort(splits, plan),
    freeze_file,
    None,
  )
  assert_false(complete)
  assert_true(one_report.contains("\"planned\":1,\"complete\":0"))
  write_blind_path_test_file(dir + "/answers/second.json", answer)
  let (two_report, complete) = score_blind_cohort(
    load_blind_cohort(splits, plan),
    freeze_file,
    None,
  )
  assert_true(complete)
  assert_true(two_report.contains("\"planned\":1,\"complete\":1"))
  assert_true(two_report.contains("\"overall_delta_correct\":0"))
  blind_path_test_plan(plan, "answers/first.json", "answers/late.json")
  ignore(load_blind_cohort(splits, plan))
  add_blind_path_test_hardlink(
    dir + "/answers/first.json",
    dir + "/answers/late.json",
  )
  assert_duplicate_blind_paths(splits, plan)
}
