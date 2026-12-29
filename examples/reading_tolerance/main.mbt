///|
/// Compare one reference reading with three independent transcriptions.
fn main raise {
  let source = "P1 A repeat 1: 12 mm"
  let columns = "part\toperator\trepeat\tvalue\tunit"
  let reference = @audit.parse_table(
    columns + "\tsource_line\tsource_quote\nP1\tA\t1\t12\tmm\t1\t12 mm",
    reference=true,
  )
  for reading in ["1.2", "1.2000000001", "1.2000000002"] {
    let rows = @audit.parse_table(
      columns + "\nP1\tA\t1\t\{reading}\tcm",
      reference=false,
    )
    let score = @audit.evaluate(source, reference, rows).score
    println(
      "\{reading} cm   correct=\{score.correct_keys}/\{score.reference_keys} unit_equivalent=\{score.unit_equivalent} issues=\{score.issue_count}",
    )
  }
}
