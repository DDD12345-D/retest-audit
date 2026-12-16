// Independent check for these four exact-unit, unique-key answers only.
const fs = require('node:fs')
const assert = require('node:assert/strict')
const hash = value => require('node:crypto').createHash('sha256').update(value).digest('hex')
process.chdir(__dirname)
const read = path => fs.readFileSync(path, 'utf8')
const json = path => JSON.parse(read(path))
for (const row of read('SHA256.tsv').trimEnd().split('\n').slice(1)) {
  const [path, digest] = row.split('\t')
  assert.equal(hash(read(path)), digest, path)
}
const log = json('audit.json')
const before = json('before.json')
for (const [path, digest] of Object.entries(before.files)) assert.equal(hash(read(path)), digest)
assert.equal(json('empty.json').complete, 0)
assert.equal(log.length, 4)
const totals = { a: [0, 0], b: [0, 0] }
for (const t of ['trial-107', 'trial-108']) {
  const ref = read(t + '/reference.tsv').trimEnd().split('\n').slice(1).map(line => line.split('\t'))
  const src = read(t + '/source.txt').split('\n')
  assert.equal(ref.length, t === 'trial-107' ? 8 : 6)
  for (const v of ['a', 'b']) {
    const n = t + '-' + v
    const event = log.find(x => x.id === n + '-1')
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
console.log(totals)
