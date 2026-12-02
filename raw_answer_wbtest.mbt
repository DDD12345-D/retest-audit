///|
test "raw JSON rejects ambiguous object members and invalid field values" {
  let row =
    #| {"part":"P","operator":"A","repeat":"1","value":0,"unit":"mm"}
  let wrap = fn(record : String) {
    "{\"schema_version\":1,\"records\":[" + record + "]}"
  }
  for
    invalid in [
      "{\"schema_version\":2,\"records\":[]}",
      wrap(row.replace_all(old="\"value\":0", new="\"value\":0,\"value\":42")),
      wrap(row.replace_all(old="\"value\":0,", new="")),
      wrap(row.replace_all(old="\"value\":0", new="\"value\":\"0\"")),
      wrap(row.replace_all(old="\"value\":0", new="\"value\":1e999")),
      wrap(row.replace_all(old="\"repeat\":\"1\"", new="\"repeat\":1")),
      wrap(row.replace_all(old="\"mm\"", new="\"kg\"")),
    ] {
    let result = Ok(parse_json_answer(invalid)) catch { e => Err(e) }
    assert_true(result is Err(_))
  }
}

///|
test "raw JSON keeps duplicate rows, repeat identifiers and explicit null" {
  let text =
    #| {"schema_version":1,"records":[
    #| {"part":"P","operator":"A","repeat":"01","value":null,"unit":"mm"},
    #| {"part":"P","operator":"A","repeat":"01","value":0,"unit":"cm"}]}
  let rows = parse_json_answer(text)
  assert_eq(rows.length(), 2)
  assert_eq(rows.map(fn(r) { r.repeat }), ["01", "01"])
  assert_eq(rows[0].value, None)
  assert_eq(rows[1].value, Some(0.0))
}

///|
test "raw JSON schema version requires exactly one even when Double rounds to one" {
  let accepted = parse_json_answer("{\"schema_version\":1.00e0,\"records\":[]}")
  assert_true(accepted.is_empty())
  let result = Ok(
    parse_json_answer(
      "{\"schema_version\":1.000000000000000000001,\"records\":[]}",
    ),
  ) catch {
    InvalidInput(message) => Err(message)
  }
  assert_true(result is Err(_))
}
