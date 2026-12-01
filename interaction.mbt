///|
/// Two-way crossed interaction mean square in mm² for balanced designs.
pub fn interaction_ms(rows : Array[Row]) -> Double? {
  if rows.is_empty() {
    return None
  }
  let ordered = rows.copy()
  ordered.sort_by(fn(a, b) { a.key().compare(b.key()) })
  guard ordered[0].mm is Some(origin) else { return None }
  let part_totals : Map[String, Double] = Map([])
  let operator_totals : Map[String, Double] = Map([])
  let cells : Map[String, Map[String, Double]] = Map([])
  let mut total = 0.0
  for row in ordered {
    guard row.mm is Some(mm) else { return None }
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
      return None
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
  if p < 2 || o < 2 || cells.length() != p * o {
    return None
  }
  let repeats = rows.length() / cells.length()
  if repeats < 2 {
    return None
  }
  let template = cells["\{ordered[0].part}|\{ordered[0].operator}"]
  let grand = total / rows.length().to_double()
  let mut sum = 0.0
  for part, part_total in part_totals {
    for operator, operator_total in operator_totals {
      let cell = cells["\{part}|\{operator}"]
      if cell.length() != repeats {
        return None
      }
      let mut cell_total = 0.0
      for rep, value in cell {
        if template.get(rep) is None {
          return None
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
  let mean_square = repeats.to_double() * sum / ((p - 1) * (o - 1)).to_double()
  if mean_square.is_finite() {
    Some(mean_square)
  } else {
    None
  }
}
