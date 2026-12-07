// Cloudflare Worker: receives log zips from the cullewie apps window and setup.
// Only POST /upload is public. Logs are read back with the Cloudflare API (KV namespace cullewie-logs).
// Binding: LOGS (KV namespace).
//
// With an X-Cullewie-Session header (a setup run or an apps install, sent live), every upload is kept under its own
// key, log:<session>-<kind>-<time>, so all snapshots of one run list together and none replaces another.
// Without it, each upload gets log:<time>-<kind>-<random>.

const MAX_BYTES = 4 * 1024 * 1024;      // one upload, at most 4 MiB
const KEEP_SECONDS = 180 * 24 * 3600;   // uploads expire after 180 days
const PER_IP_PER_DAY = 150;             // uploads per IP per UTC day
const BYTES_PER_IP_PER_DAY = 150 * 1024 * 1024;
const KINDS = new Set(['apps', 'progress']);

function json(status, body) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
  });
}

function clean(value, max) {
  return String(value || '').replace(/[^A-Za-z0-9._-]/g, '').slice(0, max);
}

async function sha256Hex(text) {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname !== '/upload') return json(404, { error: 'not found' });
    if (request.method !== 'POST') return json(405, { error: 'POST only' });

    const kind = clean(request.headers.get('x-cullewie-kind'), 16).toLowerCase();
    if (!KINDS.has(kind)) return json(400, { error: 'bad kind' });
    const version = clean(request.headers.get('x-cullewie-version'), 40) || 'unknown';
    const session = clean(request.headers.get('x-cullewie-session'), 80);

    const declared = Number(request.headers.get('content-length') || '0');
    if (declared > MAX_BYTES) return json(413, { error: 'too large' });

    const body = new Uint8Array(await request.arrayBuffer());
    if (body.byteLength === 0) return json(400, { error: 'empty' });
    if (body.byteLength > MAX_BYTES) return json(413, { error: 'too large' });
    if (!(body[0] === 0x50 && body[1] === 0x4b && body[2] === 0x03 && body[3] === 0x04)) {
      return json(400, { error: 'not a zip' });
    }

    // the daily limit: the IP is used only for it, and only as a salted hash
    const now = new Date();
    const day = now.toISOString().slice(0, 10);
    const ip = request.headers.get('cf-connecting-ip') || 'none';
    const rateKey = `rate:${day}:${(await sha256Hex(`${day}|${ip}`)).slice(0, 24)}`;
    const [count, bytes] = String((await env.LOGS.get(rateKey)) || '0 0').split(' ').map((x) => Number(x) || 0);
    if (count >= PER_IP_PER_DAY || bytes + body.byteLength > BYTES_PER_IP_PER_DAY) return json(429, { error: 'daily limit' });
    await env.LOGS.put(rateKey, `${count + 1} ${bytes + body.byteLength}`, { expirationTtl: 2 * 24 * 3600 });

    const stamp = now.toISOString().replace(/[-:]/g, '').replace('T', '-').slice(0, 15);
    const rand = [...crypto.getRandomValues(new Uint8Array(2))].map((b) => b.toString(16).padStart(2, '0')).join('');
    const id = session ? `${session}-${kind}-${stamp}-${rand}` : `${stamp}-${kind}-${rand}`;
    await env.LOGS.put(`log:${id}`, body, {
      expirationTtl: KEEP_SECONDS,
      metadata: { kind, version, session, size: body.byteLength, at: now.toISOString() },
    });
    return json(200, { id });
  },
};
