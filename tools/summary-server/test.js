// Starts the server on a free port with temp data and checks the whole API.
'use strict';
const { test, before, after } = require('node:test');
const assert = require('node:assert');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const W = 'w'.repeat(40), R = 'r'.repeat(40), PORT = 18787 + Math.floor(Math.random() * 1000);
const base = `http://127.0.0.1:${PORT}/daymate`;
let proc, dir;

before(async () => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'daymate-'));
  proc = spawn(process.execPath, [path.join(__dirname, 'server.js')], {
    env: { ...process.env, WRITE_KEY: W, READ_KEY: R, PORT: String(PORT), HOST: '127.0.0.1', DATA_DIR: dir, BASE_PATH: '/daymate' },
    stdio: 'ignore',
  });
  for (let i = 0; i < 50; i++) {
    try { if ((await fetch(`${base}/health`)).ok) return; } catch {}
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error('server did not start');
});
after(() => { proc.kill(); fs.rmSync(dir, { recursive: true, force: true }); });

const post = (body, key = W) => fetch(`${base}/summaries`, {
  method: 'POST', headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' }, body: typeof body === 'string' ? body : JSON.stringify(body),
});
const get = (q = '', key = R) => fetch(`${base}/summaries${q}`, { headers: { Authorization: `Bearer ${key}` } });

test('health', async () => assert.deepStrictEqual(await (await fetch(`${base}/health`)).json(), { ok: true }));
test('write needs the write key; the read key cannot write', async () => {
  assert.strictEqual((await post({ date: '2026-11-29' }, R)).status, 401);
  assert.strictEqual((await post({ date: '2026-11-29' }, '')).status, 401);
});
test('read needs the read key; the write key cannot read', async () => {
  assert.strictEqual((await get('', W)).status, 401);
});
test('rejects bad input', async () => {
  assert.strictEqual((await post('not json')).status, 400);
  assert.strictEqual((await post({ date: '29-11-2026' })).status, 400);
  assert.strictEqual((await post({ date: '2026-11-29', actions: 'x' })).status, 400);
  assert.strictEqual((await post({ date: '2026-11-29', highlights: ['x'.repeat(210000)] })).status, 413);
});
test('stores, replaces same date, lists newest first, filters by since', async () => {
  assert.deepStrictEqual(await (await post({ date: '2026-11-28', highlights: ['a'] })).json(), { ok: true, date: '2026-11-28' });
  await post({ date: '2026-11-29', highlights: ['old'] });
  await post({ date: '2026-11-29', highlights: ['new'], actions: [{ text: 't', source: 'Email · Priya' }], chats: [] });
  const all = await (await get()).json();
  assert.deepStrictEqual(all.map((s) => s.date), ['2026-11-29', '2026-11-28']);
  assert.deepStrictEqual(all[0].highlights, ['new']);
  assert.ok(all[0].receivedAt > 0);
  const since = await (await get('?since=2026-11-29')).json();
  assert.deepStrictEqual(since.map((s) => s.date), ['2026-11-29']);
});
test('unknown paths are 404', async () => assert.strictEqual((await fetch(`${base}/nope`)).status, 404));
