///|
extern "js" fn blind_path_test_is_windows() -> Bool =
  #| () => process.platform === "win32"

///|
extern "js" fn create_blind_path_fixture(with_link : Bool) -> String =
  #| (withLink) => {
  #|   const fs = require("node:fs");
  #|   const path = require("node:path");
  #|   const root = path.resolve("_build", "blind-path-tests");
  #|   fs.mkdirSync(root, { recursive: true });
  #|   const dir = fs.mkdtempSync(path.join(root, "case-"));
  #|   try {
  #|     for (const name of ["splits.tsv", "plan.tsv", "source.txt", "reference.tsv", "prompt-a.txt", "prompt-b.txt"])
  #|       fs.copyFileSync(path.join("fixtures", "blind", name), path.join(dir, name));
  #|     fs.mkdirSync(path.join(dir, "answers"));
  #|     if (withLink)
  #|       fs.symlinkSync(path.join(dir, "answers"), path.join(dir, "linked"), process.platform === "win32" ? "junction" : "dir");
  #|     return dir;
  #|   } catch (err) {
  #|     fs.rmSync(dir, { recursive: true, force: true, maxRetries: 3 });
  #|     throw err;
  #|   }
  #| }

///|
extern "js" fn drop_blind_path_fixture(dir : String) -> Unit =
  #| (dir) => {
  #|   const path = require("node:path");
  #|   if (path.dirname(dir) !== path.resolve("_build", "blind-path-tests") || !/^case-[a-zA-Z0-9]{6}$/.test(path.basename(dir)))
  #|     throw new Error("unexpected test directory");
  #|   require("node:fs").rmSync(dir, { recursive: true, force: true, maxRetries: 3 });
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
test "independent blind fixtures keep same-named answers separate" {
  let left = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(left)
  let right = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(right)
  let suffix = "/answers/response.json"
  write_blind_path_test_file(left + suffix, "[]")
  write_blind_path_test_file(right + suffix, "{}")
  assert_eq(read_utf8(left + suffix), "[]")
  assert_eq(read_utf8(right + suffix), "{}")
}

///|
test "blind plans reject Windows case aliases before any answer is supplied" {
  guard blind_path_test_is_windows() else { return }
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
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
test "empty slots compare Windows case one character at a time" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let set = dir + "/set.tsv"
  let splits = dir + "/splits.tsv"
  for
    (a, b, conflict) in [
      ("idΣ", "idσ", true),
      ("idΣ", "idσ/next", true),
      ("idΣ/a", "idσ/a", true),
      ("idΣ/a", "idσ/b", false),
      ("idΣ", "idς", false),
      ("\u{0130}.json", "i\u{0307}.json", false),
      ("straße", "STRASSE", false),
      ("ﬁle", "file", false),
    ] {
    for (left, right) in [(a, b), (b, a)] {
      blind_path_test_plan(set, "answers/" + left, "answers/" + right)
      let result = Ok(load_blind_cohort(splits, set, require_empty=true)) catch {
        InvalidAnswer(message) => Err(message)
      }
      if conflict && blind_path_test_is_windows() {
        guard result is Err(message) else { fail("case alias accepted") }
        assert_true(
          message.contains("answer paths must be unique") ||
          message.contains("cannot contain another slot"),
        )
      } else {
        guard result is Ok(cohort) else { fail("distinct slots rejected") }
        assert_eq(cohort.freeze, load_blind_cohort(splits, set).freeze)
      }
    }
  }
}

///|
test "empty answer slots cannot require one path as both a file and a directory" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let plan = dir + "/set.tsv"
  let splits = dir + "/splits.tsv"
  for
    (a, b) in [("future", "future/b.json"), ("future/deep/a.json", "./future")] {
    blind_path_test_plan(plan, a, b)
    let message = try {
      ignore(load_blind_cohort(splits, plan, require_empty=true))
      abort("incompatible answer paths passed preflight")
    } catch {
      InvalidAnswer(message) => message
    }
    assert_true(message.contains("cannot contain another slot"))
  }
  for
    (a, b) in [("future", "future2/b.json"), ("future/a.json", "future/b.json")] {
    blind_path_test_plan(plan, a, b)
    assert_eq(
      load_blind_cohort(splits, plan, require_empty=true).freeze,
      load_blind_cohort(splits, plan).freeze,
    )
  }
}

///|
test "blind plans resolve paths through an alias of an existing parent" {
  let dir = create_blind_path_fixture(true)
  defer drop_blind_path_fixture(dir)
  let plan = dir + "/set.tsv"
  blind_path_test_plan(
    plan, "answers/future/answer.json", "linked/future/answer.json",
  )
  assert_duplicate_blind_paths(dir + "/splits.tsv", plan)
  blind_path_test_plan(plan, "answers/future", "linked/future/answer.json")
  let result = Ok(
    load_blind_cohort(dir + "/splits.tsv", plan, require_empty=true),
  ) catch {
    error => Err(error)
  }
  assert_true(result is Err(InvalidAnswer(_)))
}

///|
test "single blind score and replay distinguish file identity from identical bytes" {
  let dir = create_blind_path_fixture(true)
  defer drop_blind_path_fixture(dir)
  let split = dir + "/splits.tsv"
  let trial = load_blind_trial(
    split,
    dir + "/plan.tsv",
    read_blind_splits(split),
  )
  let freeze = dir + "/freeze.json"
  let report = dir + "/score.json"
  let a = dir + "/answers/a.json"
  let b = dir + "/answers/b.json"
  let link = dir + "/alias.json"
  let response = read_utf8("fixtures/blind/response-b.json")
  write_blind_path_test_file(freeze, trial.freeze.stringify())
  write_blind_path_test_file(a, response)
  write_blind_path_test_file(b, response)
  add_blind_path_test_hardlink(a, link)
  let (text, complete) = score_blind_trial(trial, freeze, a, b)
  assert_true(complete)
  write_blind_path_test_file(report, text)
  ignore(score_blind_trial(trial, freeze, a, b, replay=report))
  for
    other_path in [
      a,
      dir + "/linked/a.json",
      dir + "/answers/../answers/a.json",
      link,
    ] {
    for replay in [None, Some(report)] {
      let message = try {
        ignore(score_blind_trial(trial, freeze, a, other_path, replay?))
        abort("one physical answer was accepted twice")
      } catch {
        InvalidAnswer(message) => message
      }
      assert_true(message.contains("answer paths must be unique"))
    }
  }
}

///|
test "reject a reference used as a prompt, including aliases and pasted copies" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let split = dir + "/splits.tsv"
  let plan = dir + "/plan.tsv"
  let set = dir + "/set.tsv"
  blind_path_test_plan(set, "a.json", "b.json")
  let original = read_utf8(plan)
  let reference = dir + "/reference.tsv"
  add_blind_path_test_hardlink(reference, dir + "/alias.txt")
  let copy = "\u{FEFF}" + read_utf8(reference).replace_all(old="\n", new="\r\n")
  write_blind_path_test_file(dir + "/copy.txt", copy)
  write_blind_path_test_file(dir + "/pasted.txt", "prompt\n" + copy + "\nend")
  for field in ["prompt-a.txt", "prompt-b.txt"] {
    for file in ["./reference.tsv", "alias.txt", "copy.txt", "pasted.txt"] {
      write_blind_path_test_file(
        plan,
        original.replace_all(old=field, new=file),
      )
      for strict in [true, false] {
        let message = try {
          ignore(load_blind_cohort(split, set, require_empty=strict))
          abort("reference leak accepted")
        } catch {
          InvalidAnswer(message) => message
        }
        assert_true(message.contains("reference"))
      }
    }
  }
  write_blind_path_test_file(plan, original)
  write_blind_path_test_file(
    dir + "/prompt-b.txt",
    "\u{FEFF}" + read_utf8(dir + "/prompt-a.txt") + "\r\n",
  )
  let message = try {
    ignore(load_blind_cohort(split, set))
    abort("identical prompts accepted")
  } catch {
    InvalidAnswer(message) => message
  }
  assert_true(message.contains("distinct"))
}

///|
test "renaming a trial and group cannot count its source twice" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let split = dir + "/splits.tsv"
  let set = dir + "/set.tsv"
  let plan = read_utf8(dir + "/plan.tsv")
  write_blind_path_test_file(
    dir + "/other.tsv",
    plan
    .replace_all(old="005", new="006")
    .replace_all(old="source.txt", new="copy.txt"),
  )
  write_blind_path_test_file(
    split,
    read_utf8(split).trim_end().to_owned() +
    "\ntrial-006\tsource-006\tholdout\tcopy.txt\treference.tsv\tother.json\n",
  )
  write_blind_path_test_file(
    set, "plan\tanswer_a\tanswer_b\nplan.tsv\ta\tb\nother.tsv\tc\td\n",
  )
  let source = read_utf8(dir + "/source.txt")
  for
    text in [
      source,
      "\u{3000}" + source + "\u{00A0}",
      "\u{FEFF}" + source.replace_all(old="\n", new="\r\n") + "\n",
    ] {
    write_blind_path_test_file(dir + "/copy.txt", text)
    let message = try {
      ignore(load_blind_cohort(split, set, require_empty=true))
      abort("duplicate text accepted")
    } catch {
      InvalidAnswer(message) => message
    }
    assert_eq(message, "blind set line 3: repeated source text from line 2")
  }
  write_blind_path_test_file(dir + "/copy.txt", source + "\nother")
  let repeated = try {
    ignore(load_blind_cohort(split, set))
    abort("reworded copy counted twice")
  } catch {
    InvalidAnswer(message) => message
  }
  assert_true(repeated.contains("same keyed reference records"))
  for file in ["other.tsv", "splits.tsv"] {
    let path = dir + "/" + file
    write_blind_path_test_file(
      path,
      read_utf8(path).replace_all(
        old="copy.txt\treference.tsv",
        new="copy.txt\tother-ref.tsv",
      ),
    )
  }
  let converted = read_utf8(dir + "/reference.tsv")
    .replace_all(old="1.2\tcm", new="12\tmm")
    .replace_all(old="1.8\tcm", new="18000\tum")
  write_blind_path_test_file(dir + "/other-ref.tsv", converted)
  let msg = try {
    ignore(load_blind_cohort(split, set, require_empty=true))
    abort("converted duplicate accepted")
  } catch {
    InvalidAnswer(message) => message
  }
  assert_true(msg.contains("same keyed reference records"))
  blind_path_test_plan(set, "a", "b")
  assert_eq(
    load_blind_cohort(split, set, require_empty=true).entries.length(),
    1,
  )
  write_blind_path_test_file(
    set, "plan\tanswer_a\tanswer_b\nplan.tsv\ta\tb\nother.tsv\tc\td\n",
  )
  write_blind_path_test_file(
    dir + "/other-ref.tsv",
    converted.replace_all(old="T7", new="T8"),
  )
  write_blind_path_test_file(
    dir + "/copy.txt",
    source.replace_all(old="T7", new="T8"),
  )
  assert_eq(load_blind_cohort(split, set).entries.length(), 2)
}

///|
test "reject a headerless reference row in either prompt without flagging isolated readings" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let split = dir + "/splits.tsv"
  let set = dir + "/set.tsv"
  blind_path_test_plan(set, "a.json", "b.json")
  for name in ["prompt-a.txt", "prompt-b.txt"] {
    let path = dir + "/" + name
    let original = read_utf8(path)
    for
      text in [
        "T7\t庚\t2\t未测\tmm", "T7\t辛\t1\t1.2\tcm\t4\t复测 1：1.2 cm", "T7\t辛\t1\t12\tmm",
        "T7\t辛\t1\t12000.0\tum", "T7\t庚\t1\t-0.00\tcm", "T7\t庚\t2\tnull\tum",
      ] {
      write_blind_path_test_file(path, original + "\n" + text + "\nend")
      let message = try {
        ignore(load_blind_cohort(split, set, require_empty=true))
        abort("pasted reference record")
      } catch {
        InvalidAnswer(message) => message
      }
      assert_true(message.contains("reference data"))
    }
    for example in ["XT7\t辛\t1\t12\tmm", "T7\t辛\t1\t12\tmmx"] {
      write_blind_path_test_file(path, original + "\n" + example)
      ignore(load_blind_cohort(split, set))
    }
    write_blind_path_test_file(
      path,
      original + "例 1.2 cm\nT7\t辛\t1\t12.0000000000000001\tmm",
    )
    assert_eq(load_blind_cohort(split, set).entries.length(), 1)
  }
}

///|
test "blind prompts require distinct content beyond Unicode padding" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let set = dir + "/set.tsv"
  let splits = dir + "/splits.tsv"
  blind_path_test_plan(set, "a", "b")
  let a = dir + "/prompt-a.txt"
  let other = read_utf8(dir + "/prompt-b.txt")
  for text in ["\u{3000}\u{00A0}", "\u{FEFF}\u{00A0}" + other + "\u{3000}"] {
    write_blind_path_test_file(a, text)
    let rejected = Ok(load_blind_cohort(splits, set)) catch {
      error => Err(error)
    }
    assert_true(rejected is Err(InvalidAnswer(_)))
  }
  let original = "\u{3000}Ask for the measurement.\u{2002}"
  write_blind_path_test_file(a, original)
  let cohort = load_blind_cohort(splits, set)
  assert_eq(cohort.entries[0].trial.prompts.0.content, original)
  assert_eq(cohort.entries[0].trial.prompt_hashes.0, sha256_utf8(original))
  let header = "call_id\ttrial_id\tvariant\tstatus\tretry_of\tinput_tokens\toutput_tokens\n"
  let id = cohort.entries[0].trial.id
  for call in ["\u{00A0}", "c\u{3000}", "\u{2009}c"] {
    let usage = Ok(
      load_blind_usage(cohort, header + "\{call}\t\{id}\ta\tsuccess\t\t1\t2"),
    ) catch {
      e => Err(e)
    }
    assert_true(usage is Err(InvalidAnswer(_)))
  }
  assert_eq(
    load_blind_usage(cohort, header + "c\t\{id}\ta\tsuccess\t\t1\t2").length(),
    1,
  )
}

///|
test "prompt screening preserves leading spaces in part IDs on every line" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let split = dir + "/splits.tsv"
  let set = dir + "/set.tsv"
  let reference = dir + "/reference.tsv"
  let original = read_utf8(reference)
  blind_path_test_plan(set, "a.json", "b.json")
  for id in [" T7", "\u{3000}T7", "T7"] {
    write_blind_path_test_file(
      reference,
      original.replace_all(old="T7\t", new=id + "\t"),
    )
    for name in ["prompt-a.txt", "prompt-b.txt"] {
      let path = dir + "/" + name
      let prompt = read_utf8(path)
      for
        row in [
          "\{id}\t辛\t1\t1.2\tcm",
          "\u{FEFF}\{id}\t辛\t1\t12\tmm\r\nexample",
          "example\n\{id}\t庚\t1\t0\tmm",
        ] {
        write_blind_path_test_file(path, row)
        let msg = try {
          ignore(load_blind_cohort(split, set, require_empty=true))
          abort("reference row accepted")
        } catch {
          InvalidAnswer(message) => message
        }
        assert_true(msg.contains("reference data"))
      }
      let other = if id == "T7" { " T7" } else { "T7" }
      write_blind_path_test_file(
        path,
        "\{other}\t辛\t1\t12\tmm\n\{id}\t辛\t1\t13\tmm",
      )
      assert_eq(load_blind_cohort(split, set).entries.length(), 1)
      write_blind_path_test_file(path, prompt)
    }
  }
}

///|
test "converted answer in the source also blocks a blind request" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let set = dir + "/set.tsv"
  blind_path_test_plan(set, "a", "b")
  let path = dir + "/source.txt"
  write_blind_path_test_file(path, read_utf8(path) + "\nT7\t辛\t1\t12e0\tmm")
  let msg = try {
    ignore(load_blind_cohort(dir + "/splits.tsv", set))
    abort("converted source row accepted")
  } catch {
    InvalidAnswer(message) => message
  }
  assert_true(msg.contains("reference data"))
}

///|
test "blind scoring accepts separate identical files and rejects a late hard link" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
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

///|
test "Windows folded slot names yield only to distinct existing files" {
  guard blind_path_test_is_windows() else { return }
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let splits = dir + "/splits.tsv"
  let set = dir + "/set.tsv"
  let answer = read_utf8("fixtures/blind/response-b.json")
  for (a, b) in [("K.json", "K.json"), ("Ω.json", "Ω.json")] {
    write_blind_path_test_file(dir + "/" + a, answer)
    for (left, right) in [(a, b), (b, a)] {
      blind_path_test_plan(set, left, right)
      assert_duplicate_blind_paths(splits, set)
    }
    // Some volumes resolve both spellings to the existing file.
    if blind_answer_slot_status(dir + "/" + b) == "present" {
      continue
    }
    write_blind_path_test_file(dir + "/" + b, answer)
    for (left, right) in [(a, b), (b, a)] {
      blind_path_test_plan(set, left, right)
      let cohort = load_blind_cohort(splits, set)
      let freeze = dir + "/freeze.json"
      write_blind_path_test_file(freeze, cohort.freeze)
      let (_, complete) = score_blind_cohort(cohort, freeze, None)
      assert_true(complete)
    }
  }
}

///|
test "existing request inputs with folded names distinct from the reference" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let set = dir + "/set.tsv"
  let splits = dir + "/splits.tsv"
  let plan = dir + "/plan.tsv"
  let manifest = read_utf8(plan)
  let declared = read_utf8(splits)
  blind_path_test_plan(set, "left.json", "right.json")
  let ref_name = "cell-Θ.dat"
  let input_name = "cell-ϴ.dat"
  write_blind_path_test_file(
    dir + "/" + ref_name,
    read_utf8(dir + "/reference.tsv"),
  )
  // Some filesystems resolve the two spellings to the same entry.
  guard blind_answer_slot_status(dir + "/" + input_name) == "absent" else {
    return
  }
  for file in ["source.txt", "prompt-a.txt", "prompt-b.txt"] {
    write_blind_path_test_file(
      dir + "/" + input_name,
      read_utf8(dir + "/" + file),
    )
    for (name, template) in [(plan, manifest), (splits, declared)] {
      let fields = template
        .replace_all(old="reference.tsv", new=ref_name)
        .replace_all(old=file, new=input_name)
      write_blind_path_test_file(name, fields)
    }
    for strict in [false, true] {
      ignore(load_blind_cohort(splits, set, require_empty=strict))
    }
  }
}

///|
test "reference alias checks fall back to paths if either file is unidentified" {
  let left : FixedArray[String] = ["path:cell", "win-file:1:11"]
  let right : FixedArray[String] = ["path:cell", "win-file:1:12"]
  let link : FixedArray[String] = ["path:other", "win-file:1:11"]
  let unknown : FixedArray[String] = ["path:cell"]
  let ordinary : FixedArray[String] = ["path:other", "file:1:60"]
  assert_false(aliases_reference(left, right))
  assert_true(aliases_reference(left, link))
  assert_true(aliases_reference(left, unknown))
  assert_true(aliases_reference(unknown, left))
  assert_true(aliases_reference(ordinary, ["file:1:60"]))
  assert_false(aliases_reference(ordinary, unknown))
}

///|
test "pasted rows are reported in reference order across all inputs" {
  let dir = create_blind_path_fixture(false)
  defer drop_blind_path_fixture(dir)
  let split = dir + "/splits.tsv"
  let set = dir + "/set.tsv"
  blind_path_test_plan(set, "a.json", "b.json")
  let source = dir + "/source.txt"
  let original = read_utf8(source)
  let a = dir + "/prompt-a.txt"
  let b = dir + "/prompt-b.txt"
  let message = fn() -> String {
    try {
      ignore(load_blind_cohort(split, set, require_empty=true))
      abort("pasted reference rows went unnoticed")
    } catch {
      InvalidAnswer(text) => text
    }
  }
  write_blind_path_test_file(
    a, "T7\t辛\t2\t18\tmm\r\nT7\t辛\t1\t0\tcm\nT7\t辛\t1\t12\tmm\t4",
  )
  write_blind_path_test_file(b, "T7\t庚\t2\t null \t cm \r\n")
  assert_eq(
    message(),
    "blind set line 2: blind request contains reference data from record 2",
  )
  write_blind_path_test_file(source, original + "\nT7\t庚\t1\t-0\tum")
  assert_eq(
    message(),
    "blind set line 2: blind request contains reference data from record 1",
  )
  write_blind_path_test_file(source, original)
  write_blind_path_test_file(b, "T7\t庚\t2\t\nT7\t庚\t2\tnull\tmmx")
  assert_eq(
    message(),
    "blind set line 2: blind request contains reference data from record 3",
  )
}

///|
test "a line with a matching key may precede a valid converted record" {
  let rows = @ledger.parse_table(
    read_utf8("fixtures/blind/reference.tsv"),
    reference=true,
  )
  let noise = "T7\t辛\t1\tbogus\tmm\nT7\t辛\t1\t12.0000000004\tmm\nT7\t辛\t1\t12\tmmx"
  let clean = checked_reference_identity(rows, ["plain", noise, ""])
  let reversed = [rows[3], rows[2], rows[1], rows[0]]
  assert_eq(checked_reference_identity(reversed, ["", "", noise]), clean)
  let error = try {
    ignore(
      checked_reference_identity(rows, [
        noise + "\nT7\t辛\t1\t12000\tum",
        "",
        "",
      ]),
    )
    abort("converted reading was missed")
  } catch {
    InvalidAnswer(text) => text
  }
  assert_eq(error, "blind request contains reference data from record 3")
}

///|
test "screen pasted measurement fields without changing the three keys" {
  let rows = @ledger.parse_table(
    read_utf8("fixtures/blind/reference.tsv"),
    reference=true,
  )
  let baseline = checked_reference_identity(rows, [])
  let rejected = fn(text : String) -> String {
    try {
      ignore(checked_reference_identity(rows, [text]))
      abort("a pasted reference was accepted")
    } catch {
      InvalidAnswer(message) => message
    }
  }
  // TAB and line endings are structural. Cover the remaining White_Space
  // characters in both measurement fields, including converted values.
  let padding = " \u{000B}\u{000C}\u{0085}\u{00A0}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200A}\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}"
  for gap in padding {
    assert_eq(
      rejected("T7\t辛\t1\t\{gap}12000\{gap}\t\{gap}um\{gap}"),
      "blind request contains reference data from record 3",
    )
    for missing in ["null", "未测"] {
      assert_eq(
        rejected("T7\t庚\t2\t\{gap}\{missing}\tmm\{gap}\t3"),
        "blind request contains reference data from record 2",
      )
    }
    assert_eq(
      checked_reference_identity(rows, [
        "\{gap}T7\t辛\t1\t12\tmm",
        "T7\t辛\{gap}\t1\t12\tmm",
        "T7\t辛\t\{gap}1\t12\tmm",
      ]),
      baseline,
    )
  }
  assert_eq(
    rejected("T7\t辛\t1\t12\tmm\nT7\t庚\t1\t\u{00A0}-0\tum\u{3000}"),
    "blind request contains reference data from record 1",
  )
  assert_eq(
    checked_reference_identity(rows, [
      "T7\t辛\t1\t1\u{2009}2\tmm", "T7\t辛\t1\t\u{200B}12\tmm", "T7\t辛\t1\t12.0000000004\tmm",
      "T7\t辛\t1\t12\tmmx\u{3000}",
    ]),
    baseline,
  )
}
