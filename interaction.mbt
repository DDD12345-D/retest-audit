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
  ContrastOutOfRange(String, String, String)
  CellTotalOutOfRange(String, String)
  UnderflowMeanSquare
  NonfiniteMeanSquare
}

///|
fn repeat_ids(cell : Map[String, DecimalReading]) -> Array[String] {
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
  // Build the exact slash-delimited key once per row. Comparing the
  // fields separately would change ordering when one is a prefix.
  let ordered = rows.map(fn(row) { (row.key(), row) })
  ordered.sort_by(fn(a, b) {
    let order = a.0.compare(b.0)
    // A mixed duplicate already appears in the key findings. Keep its
    // unmeasured blocker visible even when two measured rows came first.
    if order != 0 {
      order
    } else {
      match (a.1.exact_mm, b.1.exact_mm) {
        (None, Some(_)) => -1
        (Some(_), None) => 1
        _ => 0
      }
    }
  })
  let first = ordered[0].1
  let part_totals : Map[String, Double] = Map([])
  let operator_totals : Map[String, Double] = Map([])
  let cells : Map[String, Map[String, DecimalReading]] = Map([])
  for (_, row) in ordered {
    guard row.exact_mm is Some(mm) else { return Err(Unmeasured(row)) }
    let key = "\{row.part}|\{row.operator}"
    let cell = match cells.get(key) {
      Some(cell) => cell
      None => {
        let cell : Map[String, DecimalReading] = Map([])
        cells[key] = cell
        cell
      }
    }
    if cell.get(row.repeat) is Some(_) {
      return Err(DuplicateRepeat(row))
    }
    cell[row.repeat] = mm
    part_totals[row.part] = 0.0
    operator_totals[row.operator] = 0.0
  }
  let p = part_totals.length()
  let o = operator_totals.length()
  if p < 2 || o < 2 {
    return Err(TooFewLevels(p, o))
  }
  // The full grid can exceed Int32 even when the observed rows fit in memory.
  if cells.length().to_int64() != p.to_int64() * o.to_int64() {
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
  for part, _ in part_totals {
    for operator, _ in operator_totals {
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
      for rep, _ in cell {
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
      }
    }
  }
  if repeats < 2 {
    return Err(TooFewRepeats(first, repeats))
  }
  let centered_cells : Array[(String, String, Double)] = []
  let mut largest = 0.0
  for part, _ in part_totals {
    let part_anchor = cells["\{part}|\{first.operator}"]
    for operator, _ in operator_totals {
      let operator_anchor = cells["\{first.part}|\{operator}"]
      let cell = cells["\{part}|\{operator}"]
      let contrasts : Array[DecimalReading] = []
      for rep, value in cell {
        guard decimal_sum([
            value,
            part_anchor[rep].opposite(),
            operator_anchor[rep].opposite(),
            template[rep],
          ])
          is Some(contrast) else {
          return Err(ContrastOutOfRange(part, operator, rep))
        }
        contrasts.push(contrast)
      }
      guard decimal_sum(contrasts).bind(fn(value) { value.to_finite_double() })
        is Some(cell_total) else {
        return Err(CellTotalOutOfRange(part, operator))
      }
      largest = largest.max(cell_total.abs())
      centered_cells.push((part, operator, cell_total))
    }
  }
  // The anchor row and column are zero, so all totals vanish exactly
  // iff the interaction vanishes. Scale before squaring at either extreme:
  // the result may fit even if a square or the sum before division does not.
  if largest == 0.0 {
    return Ok(0.0)
  }
  // Keep ordinary calculations unchanged. Squaring values in this interval
  // leaves over 25 decimal orders of headroom at both ends of binary64.
  let scale = if largest < 1.0e-140 || largest > 1.0e140 {
    largest
  } else {
    1.0
  }
  let mut total = 0.0
  for (part, operator, raw_total) in centered_cells {
    let cell_total = raw_total / scale
    part_totals[part] = part_totals[part] + cell_total
    operator_totals[operator] = operator_totals[operator] + cell_total
    total += cell_total
  }
  let grand = total / rows.length().to_double()
  let mut sum = 0.0
  for (part, operator, raw_total) in centered_cells {
    let cell_total = raw_total / scale
    let residual = cell_total / repeats.to_double() -
      part_totals[part] / (o * repeats).to_double() -
      operator_totals[operator] / (p * repeats).to_double() +
      grand
    sum += residual * residual
  }
  let normalized = repeats.to_double() * sum / ((p - 1) * (o - 1)).to_double()
  // Multiply separately: scale * scale may itself overflow or underflow.
  let mean_square = normalized * scale * scale
  if mean_square == 0.0 {
    Err(UnderflowMeanSquare)
  } else if mean_square.is_finite() {
    Ok(mean_square)
  } else {
    Err(NonfiniteMeanSquare)
  }
}
