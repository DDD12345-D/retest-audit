// Independent check for these four exact-unit, unique-key answers only.
const fs = require('node:fs')
const assert = require('node:assert/strict')
const hash = value => require('node:crypto').createHash('sha256').update(value).digest('hex')
process.chdir(__dirname)
const read = path => fs.readFileSync(path, 'utf8')
const json = path => JSON.parse(read(path))
// Derive the inventory from this experiment's design, never from the manifest.
const trials = ['trial-107', 'trial-108']
const expected = new Set([
  'README.md', 'audit.json', 'before.json', 'coverage.json', 'diff.json',
  'empty.json', 'freeze.json', 'links.tsv', 'score-final.json', 'set.tsv',
  'splits.tsv', 'summary.md', 'usage.json', 'usage.tsv', 'verify.cjs'
])
for (const t of trials) {
  for (const file of ['plan.tsv', 'reference.tsv', 'source.txt']) expected.add(t + '/' + file)
  for (const v of ['a', 'b']) {
    expected.add(t + '/' + v + '.json')
    expected.add(t + '/prompt-' + v + '.txt')
    for (const suffix of ['link.json', 'receipt.json', 'request.json', 'sent.txt', 'tsv'])
      expected.add(t + '-' + v + '.' + suffix)
  }
}
function checkManifest(text) {
  const remaining = new Set(expected)
  const lines = text.replace(/\n$/, '').split('\n')
  assert.equal(lines.shift(), 'path\tsha256', 'manifest header')
  for (const row of lines) {
    const fields = row.split('\t')
    assert.equal(fields.length, 2, 'manifest columns')
    const [file, digest] = fields
    assert(remaining.delete(file), 'unexpected or duplicate manifest path: ' + file)
    assert.match(digest, /^[a-f0-9]{64}$/)
    assert.equal(hash(fs.readFileSync(file)), digest, file)
  }
  assert.equal(remaining.size, 0, 'missing manifest paths: ' + [...remaining].join(', '))
}
const manifest = read('SHA256.tsv')
checkManifest(manifest)
const log = json('audit.json')
const usage = json('usage.json')
const ledger = read('usage.tsv').trimEnd().split('\n')
assert.equal(ledger.shift(), 'call_id\ttrial_id\tvariant\tstatus\tretry_of\tinput_tokens\toutput_tokens')
assert.equal(ledger.length, 4)
assert.equal(usage.calls.length, 4)
assert.equal(usage.usage_sha256, hash(read('usage.tsv')))
function checkCall(event, t, v) {
  const id = t + '-' + v + '-1'
  assert.equal(event?.id, id)
  const u = event.usage
  for (const count of [u.prompt_tokens, u.completion_tokens])
    assert(Number.isSafeInteger(count) && count >= 0, id)
  assert.equal(u.prompt_tokens + u.completion_tokens, u.total_tokens, id + ' total')
  assert.equal(u.prompt_cache_hit_tokens + u.prompt_cache_miss_tokens, u.prompt_tokens, id + ' cache')
  const line = [id, t, v, 'success', '', u.prompt_tokens, u.completion_tokens].join('\t')
  const index = ledger.indexOf(line)
  assert(index >= 0, id + ' audit/usage.tsv mismatch')
  const call = usage.calls[index]
  assert.deepEqual([call.call_id, call.trial_id, call.variant, call.status, call.retry_of,
    call.input_tokens, call.output_tokens], [id, t, v, 'success', null,
    String(u.prompt_tokens), String(u.completion_tokens)], id + ' usage.json mismatch')
  assert.equal(event.model, json(t + '-' + v + '.receipt.json').model, id + ' model')
  assert(Date.parse(event.finished) >= Date.parse(event.sent), id + ' time')
}
const before = json('before.json')
for (const [path, digest] of Object.entries(before.files)) assert.equal(hash(read(path)), digest)
assert.equal(json('empty.json').complete, 0)
assert.equal(log.length, 4)
const totals = { a: [0, 0], b: [0, 0] }
for (const t of trials) {
  const ref = read(t + '/reference.tsv').trimEnd().split('\n').slice(1).map(line => line.split('\t'))
  const src = read(t + '/source.txt').split('\n')
  assert.equal(ref.length, t === 'trial-107' ? 8 : 6)
  for (const v of ['a', 'b']) {
    const n = t + '-' + v
    const event = log.find(x => x.id === n + '-1')
    checkCall(event, t, v)
    assert.ok(Date.parse(event.sent) > Date.parse(before.time))
    const msg = read(n + '.sent.txt')
    assert.equal(hash(msg), event.message)
    assert.equal(msg + '\n', read(n + '.request.json'))
    assert.equal(hash(msg + '\n'), event.request)
    const request = JSON.parse(msg)
    assert.equal(request.source, read(t + '/source.txt'))
    assert.equal(request.prompt, read(t + '/prompt-' + v + '.txt'))
    assert.equal(request.trial_id, t)
    assert.equal(request.variant, v)
    const file = t + '/' + v + '.json'
    assert.equal(hash(read(file)), event.answer)
    const rows = json(file).records
    assert.equal(rows.length, ref.length)
    for (const [part, op, rep, value, unit, line, quote] of ref) {
      assert.ok(src[Number(line)-1].includes(quote))
      const hits = rows.filter(x => x.part === part && x.operator === op && x.repeat === rep)
      assert.equal(hits.length, 1)
      assert.equal(hits[0].unit, unit)
      assert.equal(hits[0].value, value === '未测' ? null : Number(value))
    }
    totals[v][0] += event.usage.prompt_tokens
    totals[v][1] += event.usage.completion_tokens
    console.log(n, rows.length, 'matched')
  }
}
for (const v of ['a', 'b']) {
  assert.equal(String(totals[v][0]), usage[v].all.input_tokens.known_total)
  assert.equal(String(totals[v][1]), usage[v].all.output_tokens.known_total)
}
console.log('Verified files:', expected.size, 'calls:', log.length, totals)
if (process.argv.includes('--self-test')) {
  const rows = manifest.trimEnd().split('\n')
  for (const bad of [rows[0], rows.slice(0, -1).join('\n'), manifest + rows[1],
    manifest.replace('README.md', '../README.md'), manifest.replace('README.md\t', 'README.md\t!'),
    manifest.replace('trial-107/a.json', 'trial-107\\a.json')])
    assert.throws(() => checkManifest(bad), assert.AssertionError)
  const altered = structuredClone(log.find(e => e.id === 'trial-107-a-1'))
  for (const key of ['prompt_tokens', 'total_tokens', 'prompt_cache_miss_tokens'])
    altered.usage[key] += 100
  assert.throws(() => checkCall(altered, 'trial-107', 'a'), /audit\/usage.tsv mismatch/)
  console.log('Negative controls passed')
}
