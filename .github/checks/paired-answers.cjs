// Run from the repository root after moon build --frozen --target js.
const assert = require('node:assert/strict')
const { spawnSync } = require('node:child_process')
const { copyFileSync, mkdtempSync, readFileSync, rmSync, writeFileSync } = require('node:fs')
const { tmpdir } = require('node:os')
const { join, resolve } = require('node:path')

const cli = resolve('_build/js/debug/build/cmd/audit/audit.js')
const sample = name => join('fixtures', 'blind', name)
const dir = mkdtempSync(join(tmpdir(), 'paired-answers-'))
const save = (name, text) => writeFileSync(join(dir, name), text)
const plan = ['splits.tsv', 'quick-set.tsv']
const frozen = [...plan, 'freeze.json']

function run(status, command, ...args) {
  const result = spawnSync(process.execPath, [cli, command, ...args], {
    cwd: dir, encoding: 'utf8', timeout: 30000
  })
  if (result.error) throw result.error
  assert.equal(result.status, status, command + ' exit status')
  if (status === 1) {
    assert.equal(result.stdout, '')
    assert.match(result.stderr, /answer JSON record 1: expected exactly/)
  } else {
    assert.equal(result.stderr, '')
  }
  return result.stdout
}

function checkReport(bStatus, { aExtra = 0, bExtra = 0 } = {}) {
  const invalid = bStatus === 'invalid' ? 1 : 0
  const paired = bStatus === 'scored'
  const exit = paired ? 0 : 2
  const raw = run(exit, '--score-blind-set', ...frozen)
  const report = JSON.parse(raw)
  assert.equal(report.trials[0].a.status, 'scored')
  assert.equal(report.trials[0].b.status, bStatus)
  assert.equal(report.a.correct_keys, 2)
  assert.equal(report.b.correct_keys, paired ? 4 : 0)
  assert.equal(report.paired.reference_keys, paired ? 4 : 0)
  assert.equal(report.paired.delta_correct, paired ? 2 : null)
  assert.equal(report.overall_delta_correct, paired ? 2 : null)

  save('score.json', raw)
  const text = run(exit, '--summarize-blind-set', ...frozen, 'score.json')
  assert.ok(text.includes('共 ' + invalid + ' 个无效槽'), 'invalid slots: ' + bStatus)
  assert.ok(text.includes('配对子集内 A 有 ' + aExtra + ' 个，B 有 ' + bExtra + ' 个。'),
    'extra keys by side: ' + bStatus)
}

try {
  for (const name of [...plan, 'plan.tsv', 'source.txt', 'reference.tsv', 'prompt-a.txt', 'prompt-b.txt']) {
    copyFileSync(sample(name), join(dir, name))
  }
  save('freeze.json', run(0, '--freeze-blind-set', ...plan, '--require-empty-slots'))

  const a = JSON.parse(readFileSync(sample('response-a.json'), 'utf8'))
  const b = JSON.parse(readFileSync(sample('response-b.json'), 'utf8'))
  const extra = { ...a.records[0], part: 'T8' }
  save('a.json', JSON.stringify({ ...a, records: [...a.records, extra] }))
  checkReport('missing')

  // An unexpected field makes an answer invalid. A new key in a valid record does not.
  const malformed = structuredClone(b)
  malformed.records[0].note = 'unexpected'
  save('b.json', JSON.stringify(malformed))
  run(1, '--json-answer', 'source.txt', 'reference.tsv', 'b.json')
  checkReport('invalid')

  save('b.json', JSON.stringify(b))
  run(0, '--json-answer', 'source.txt', 'reference.tsv', 'b.json')
  checkReport('scored', { aExtra: 1 })
  save('a.json', JSON.stringify(a))
  save('b.json', JSON.stringify({ ...b, records: [...b.records, extra] }))
  checkReport('scored', { bExtra: 1 })
  console.log('Paired answers: missing, invalid, and extra keys on either side passed')
} finally {
  rmSync(dir, { recursive: true, force: true, maxRetries: 3, retryDelay: 100 })
}
