///|
test "model declaration comparison distinguishes version conflicts and unknown fields" {
  let a : ModelDeclaration = {
    provider: "sim-provider",
    model: "sim-model",
    version: "r1",
  }
  let (conflicts, unknown_fields) = model_declaration_differences(a, a)
  assert_true(conflicts.is_empty())
  assert_true(unknown_fields.is_empty())
  let (conflicts, unknown_fields) = model_declaration_differences(a, {
    ..a,
    version: "r2",
  })
  assert_eq(conflicts, ["model_version"])
  assert_true(unknown_fields.is_empty())
  let (conflicts, unknown_fields) = model_declaration_differences(a, {
    ..a,
    provider: "another-provider",
    version: "unknown",
  })
  assert_eq(conflicts, ["provider"])
  assert_eq(unknown_fields, ["model_version"])
  let (conflicts, unknown_fields) = model_declaration_differences(a, {
    ..a,
    provider: "unknown",
    version: "not_applicable",
  })
  assert_true(conflicts.is_empty())
  assert_eq(unknown_fields, ["provider", "model_version"])
}
