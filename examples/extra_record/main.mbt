///|
/// All reference keys can be correct while a transcription still adds a row.
fn main raise {
  let source = "P1 Q1 repeat 1: 12 mm"
  let reference = @audit.parse_table(
    "part\toperator\trepeat\tvalue\tunit\tsource_line\tsource_quote\nP1\tQ1\t1\t12\tmm\t1\t12 mm",
    reference=true,
  )
  let answer = @audit.parse_json_answer(
    (
      #| {"schema_version":1,"records":[
      #|   {"part":"P1","operator":"Q1","repeat":"1","value":1.2,"unit":"cm"},
      #|   {"part":"P1","operator":"Q1","repeat":"2","value":12,"unit":"mm"}
      #| ]}
    ),
  )
  let score = @audit.evaluate(source, reference, answer).score
  println(
    "correct=\{score.correct_keys}/\{score.reference_keys} unit_equivalent=\{score.unit_equivalent} extra_keys=\{score.extra_keys}",
  )
  println(@audit.show_evidence(source, reference, "P1/Q1/1"))
}
