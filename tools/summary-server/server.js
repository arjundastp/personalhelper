#!/usr/bin/env node
/**
 * DayMate summary endpoint, for your own server. Same API as the Cloudflare Worker
 * (tools/cloudflare-worker/worker.js), so the DayMate app and the Claude routine work unchanged.
 *
 *   POST /summaries                   Authorization: Bearer <WRITE_KEY>   body: one summary (JSON)
 *   GET  /summaries?since=YYYY-MM-DD  Authorization: Bearer <READ_KEY>    -> [summary, ...] newest first
 *   GET  /health                      -> {"ok":true}  (no secrets, no data)
 *
 * No dependencies: Node.js 18+ only. Summaries are stored as one JSON file per day in DATA_DIR
 * and deleted after KEEP_DAYS days.
 *
 * Settings (environment variables):
 *   WRITE_KEY   required  secret the Claude routine sends (32+ characters)
 *   READ_KEY    required  different secret the DayMate app sends (32+ characters)
 *   PORT        optional  default 8787
 *   HOST        optional  default 0.0.0.0
 *   DATA_DIR    optional  default ./data
 *   KEEP_DAYS   optional  default 2
 *   BASE_PATH   optional  e.g. /daymate when a reverse proxy serves it under a path prefix
 *
 * Serve it over HTTPS (DayMate only accepts https:// addresses): put it behind your company's
 * reverse proxy / load balancer / ingress with a TLS certificate.
 */
'use strict';

const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');

const WRITE_KEY = process.env.WRITE_KEY || '';
const READ_KEY = process.env.READ_KEY || '';
const PORT = Number(process.env.PORT || 8787);
const HOST = process.env.HOST || '0.0.0.0';
const DATA_DIR = path.resolve(process.env.DATA_DIR || path.join(__dirname, 'data'));
const KEEP_DAYS = Number(process.env.KEEP_DAYS || 2);
const BASE_PATH = (process.env.BASE_PATH || '').replace(/\/+$/, '');
const MAX_BYTES = 200_000;
const DATE = /^\d{4}-\d{2}-\d{2}$/;

if (WRITE_KEY.length < 16 || READ_KEY.length < 16 || WRITE_KEY === READ_KEY) {
  console.error('Set WRITE_KEY and READ_KEY: two different secrets, at least 16 (better 32+) characters each.');
  process.exit(1);
}
fs.mkdirSync(DATA_DIR, { recursive: true, mode: 0o700 });

function json(res, status, body) {
  const text = JSON.stringify(body);
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'Content-Length': Buffer.byteLength(text),
  });
  res.end(text);
}

/** Constant-time comparison of the Bearer token with the expected secret. */
function authorised(req, secret) {
  const header = req.headers.authorization || '';
  const given = Buffer.from(header.startsWith('Bearer ') ? header.slice(7) : '');
  const want = Buffer.from(secret);
  return given.length === want.length && crypto.timingSafeEqual(given, want);
}

function validate(s) {
  if (!s || typeof s !== 'object' || Array.isArray(s)) return 'summary must be an object';
  if (typeof s.date !== 'string' || !DATE.test(s.date) || Number.isNaN(Date.parse(s.date))) return 'date must be YYYY-MM-DD';
  for (const k of ['highlights', 'actions', 'chats']) {
    if (s[k] !== undefined && !Array.isArray(s[k])) return `${k} must be a list`;
  }
  return null;
}

const fileFor = (date) => path.join(DATA_DIR, `summary-${date}.json`);

/** Deletes summaries older than KEEP_DAYS (by the time they were received). */
function prune() {
  const cutoff = Date.now() - KEEP_DAYS * 24 * 3600 * 1000;
  for (const name of fs.readdirSync(DATA_DIR)) {
    if (!/^summary-\d{4}-\d{2}-\d{2}\.json$/.test(name)) continue;
    const f = path.join(DATA_DIR, name);
    try {
      if (fs.statSync(f).mtimeMs < cutoff) fs.unlinkSync(f);
    } catch {}
  }
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size <= MAX_BYTES) chunks.push(c); // past the limit: keep reading (so the client gets an answer) but discard
    });
    req.on('end', () => (size > MAX_BYTES ? reject(Object.assign(new Error('too large'), { status: 413 })) : resolve(Buffer.concat(chunks).toString('utf8'))));
    req.on('error', reject);
  });
}

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url, 'http://local');
    let p = url.pathname;
    if (BASE_PATH && p.startsWith(BASE_PATH)) p = p.slice(BASE_PATH.length) || '/';

    if (p === '/health' && req.method === 'GET') return json(res, 200, { ok: true });

    if (p === '/summaries' && req.method === 'POST') {
      if (!authorised(req, WRITE_KEY)) return json(res, 401, { error: 'unauthorised' });
      let s;
      try {
        s = JSON.parse(await readBody(req));
      } catch (e) {
        if (e.status === 413) return json(res, 413, { error: 'too large' });
        return json(res, 400, { error: 'body must be JSON' });
      }
      const problem = validate(s);
      if (problem) return json(res, 400, { error: problem });
      s.receivedAt = Date.now();
      const f = fileFor(s.date);
      const tmp = `${f}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(s), { mode: 0o600 });
      fs.renameSync(tmp, f);
      prune();
      return json(res, 200, { ok: true, date: s.date });
    }

    if (p === '/summaries' && req.method === 'GET') {
      if (!authorised(req, READ_KEY)) return json(res, 401, { error: 'unauthorised' });
      prune();
      const since = url.searchParams.get('since') || '0000-00-00';
      const out = [];
      for (const name of fs.readdirSync(DATA_DIR)) {
        const m = /^summary-(\d{4}-\d{2}-\d{2})\.json$/.exec(name);
        if (!m || m[1] < since) continue;
        try {
          out.push(JSON.parse(fs.readFileSync(path.join(DATA_DIR, name), 'utf8')));
        } catch {}
      }
      out.sort((a, b) => (a.date < b.date ? 1 : -1));
      return json(res, 200, out);
    }

    return json(res, 404, { error: 'not found' });
  } catch (e) {
    console.error(new Date().toISOString(), 'error', e && e.message);
    return json(res, 500, { error: 'server error' });
  }
});

server.requestTimeout = 30_000; // also bounds how long an oversized upload can keep a connection busy
server.listen(PORT, HOST, () => {
  console.log(`DayMate summary endpoint on http://${HOST}:${PORT}${BASE_PATH || ''} (data: ${DATA_DIR}, keep ${KEEP_DAYS} days)`);
});
setInterval(prune, 3600 * 1000).unref();
