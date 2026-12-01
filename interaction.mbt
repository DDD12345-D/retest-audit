///|
/// Two-way crossed interaction mean square in mm² for balanced designs.
pub fn interaction_ms(rows : Array[Row]) -> Double? {
  match analyze_interaction(rows) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
priv enum InteractionIssue {
  EmptyRows
  Unmeasured(Row)
  DuplicateRepeat(Row)
  TooFewLevels(Int32, Int32)
  MissingCrossing(String, String)
  RepeatSetMismatch(String, String, Row, Array[String], Array[String])
  TooFewRepeats(Row, Int32)
  NonfiniteMeanSquare
}

///|
fn repeat_ids(cell : Map[String, Double]) -> Array[String] {
  let ids : Array[String] = []
  for id, _ in cell {
    ids.push(id)
  }
  ids
}

///|
fn analyze_interaction(rows : Array[Row]) -> Result[Double, InteractionIssue] {
  if rows.is_empty() {
    return Err(EmptyRows)
  }
  let ordered = rows.copy()
  ordered.sort_by(fn(a, b) { a.key().compare(b.key()) })
  let first = ordered[0]
  guard first.mm is Some(origin) else { return Err(Unmeasured(first)) }
  let part_totals : Map[String, Double] = Map([])
  let operator_totals : Map[String, Double] = Map([])
  let cells : Map[String, Map[String, Double]] = Map([])
  let mut total = 0.0
  for row in ordered {
    guard row.mm is Some(mm) else { return Err(Unmeasured(row)) }
    let value = mm - origin
    let key = "\{row.part}|\{row.operator}"
    let cell = match cells.get(key) {
      Some(cell) => cell
      None => {
        let cell : Map[String, Double] = Map([])
        cells[key] = cell
        cell
      }
    }
    if cell.get(row.repeat) is Some(_) {
      return Err(DuplicateRepeat(row))
    }
    cell[row.repeat] = value
    part_totals[row.part] = part_totals.get(row.part).unwrap_or(0.0) + value
    operator_totals[row.operator] = operator_totals
      .get(row.operator)
      .unwrap_or(0.0) +
      value
    total += value
  }
  let p = part_totals.length()
  let o = operator_totals.length()
  if p < 2 || o < 2 {
    return Err(TooFewLevels(p, o))
  }
  if cells.length() != p * o {
    for part, _ in part_totals {
      for operator, _ in operator_totals {
        if cells.get("\{part}|\{operator}") is None {
          return Err(MissingCrossing(part, operator))
        }
      }
    }
  }
  let template = cells["\{first.part}|\{first.operator}"]
  let repeats = template.length()
  let grand = total / rows.length().to_double()
  let mut sum = 0.0
  for part, part_total in part_totals {
    for operator, operator_total in operator_totals {
      let cell = cells["\{part}|\{operator}"]
      if cell.length() != repeats {
        return Err(
          RepeatSetMismatch(
            part,
            operator,
            first,
            repeat_ids(template),
            repeat_ids(cell),
          ),
        )
      }
      let mut cell_total = 0.0
      for rep, value in cell {
        if template.get(rep) is None {
          return Err(
            RepeatSetMismatch(
              part,
              operator,
              first,
              repeat_ids(template),
              repeat_ids(cell),
            ),
          )
        }
        cell_total += value
      }
      let residual = cell_total / repeats.to_double() -
        part_total / (o * repeats).to_double() -
        operator_total / (p * repeats).to_double() +
        grand
      sum += residual * residual
    }
  }
  if repeats < 2 {
    return Err(TooFewRepeats(first, repeats))
  }
  let mean_square = repeats.to_double() * sum / ((p - 1) * (o - 1)).to_double()
  if mean_square.is_finite() {
    Ok(mean_square)
  } else {
    Err(NonfiniteMeanSquare)
  }
}
