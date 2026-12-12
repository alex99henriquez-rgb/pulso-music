// Pulso Music · pulso-music-sync
// Cuenta en la nube opcional: guarda un snapshot JSON liviano de la biblioteca
// y los gustos del usuario (nunca audio ni cookies de Google/Spotify).

const PBKDF2_ITER = 100000; // máximo permitido por Workers
const SESSION_DAYS = 180;
const MAX_SNAPSHOT_BYTES = 5 * 1024 * 1024;
const MAX_ATTEMPTS = 10; // por IP+email cada 15 min
const ATTEMPT_WINDOW_MS = 15 * 60 * 1000;

const enc = new TextEncoder();

function json(data, status = 200, extra = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      'access-control-allow-origin': '*',
      'access-control-allow-headers': 'authorization, content-type',
      'access-control-allow-methods': 'GET, POST, PUT, DELETE, OPTIONS',
      ...extra,
    },
  });
}
const err = (status, message) => json({ ok: false, error: message }, status);

const b64 = (buf) => btoa(String.fromCharCode(...new Uint8Array(buf)));
const hex = (buf) => [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('');
const randomBytes = (n) => crypto.getRandomValues(new Uint8Array(n));

async function pbkdf2(password, saltB64, iterations) {
  const salt = Uint8Array.from(atob(saltB64), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('raw', enc.encode(password), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations }, key, 256);
  return b64(bits);
}

function timingSafeEqual(a, b) {
  if (a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

const sha256 = async (s) => hex(await crypto.subtle.digest('SHA-256', enc.encode(s)));
const nowIso = () => new Date().toISOString();
const normEmail = (e) => String(e || '').trim().toLowerCase();
const validEmail = (e) => /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(e) && e.length <= 254;

async function readJson(request, limit = 64 * 1024) {
  const len = Number(request.headers.get('content-length') || 0);
  if (len > limit) throw new HttpError(413, 'Solicitud demasiado grande');
  const text = await request.text();
  if (text.length > limit) throw new HttpError(413, 'Solicitud demasiado grande');
  try {
    return JSON.parse(text || '{}');
  } catch {
    throw new HttpError(400, 'JSON inválido');
  }
}

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

async function throttle(env, key) {
  const now = Date.now();
  const row = await env.DB.prepare('SELECT count, window_start FROM login_attempts WHERE key = ?').bind(key).first();
  if (row && now - row.window_start < ATTEMPT_WINDOW_MS) {
    if (row.count >= MAX_ATTEMPTS) throw new HttpError(429, 'Demasiados intentos. Espera unos minutos.');
    await env.DB.prepare('UPDATE login_attempts SET count = count + 1 WHERE key = ?').bind(key).run();
  } else {
    await env.DB.prepare('INSERT OR REPLACE INTO login_attempts (key, count, window_start) VALUES (?, 1, ?)')
      .bind(key, now)
      .run();
  }
}

async function newSession(env, userId) {
  const token = b64(randomBytes(32)).replace(/[+/=]/g, (c) => ({ '+': '-', '/': '_', '=': '' })[c]);
  const expires = new Date(Date.now() + SESSION_DAYS * 864e5).toISOString();
  await env.DB.prepare('INSERT INTO sessions (token_hash, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)')
    .bind(await sha256(token), userId, nowIso(), expires)
    .run();
  return { token, expires_at: expires };
}

async function auth(request, env) {
  const h = request.headers.get('authorization') || '';
  const m = h.match(/^Bearer\s+([A-Za-z0-9_\-]{20,})$/);
  if (!m) throw new HttpError(401, 'Falta la sesión');
  const tokenHash = await sha256(m[1]);
  const row = await env.DB.prepare(
    'SELECT s.user_id, s.expires_at, u.email, u.name FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token_hash = ?',
  )
    .bind(tokenHash)
    .first();
  if (!row || row.expires_at < nowIso()) throw new HttpError(401, 'Sesión vencida. Inicia sesión de nuevo.');
  return { userId: row.user_id, email: row.email, name: row.name, tokenHash };
}

async function register(request, env) {
  const body = await readJson(request);
  const email = normEmail(body.email);
  const password = String(body.password || '');
  const name = body.name ? String(body.name).trim().slice(0, 80) : null;
  if (!validEmail(email)) throw new HttpError(400, 'Correo no válido');
  if (password.length < 8 || password.length > 200) throw new HttpError(400, 'La contraseña debe tener al menos 8 caracteres');
  await throttle(env, `reg:${request.headers.get('cf-connecting-ip') || '?'}`);
  const exists = await env.DB.prepare('SELECT 1 FROM users WHERE email = ?').bind(email).first();
  if (exists) throw new HttpError(409, 'Ese correo ya tiene una cuenta. Inicia sesión.');
  const salt = b64(randomBytes(16));
  const hash = await pbkdf2(password, salt, PBKDF2_ITER);
  const id = crypto.randomUUID();
  await env.DB.prepare(
    'INSERT INTO users (id, email, name, pw_hash, pw_salt, pw_iter, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
  )
    .bind(id, email, name, hash, salt, PBKDF2_ITER, nowIso())
    .run();
  const s = await newSession(env, id);
  return json({ ok: true, user: { id, email, name }, ...s }, 201);
}

async function login(request, env) {
  const body = await readJson(request);
  const email = normEmail(body.email);
  const password = String(body.password || '');
  await throttle(env, `login:${request.headers.get('cf-connecting-ip') || '?'}:${email}`);
  const u = await env.DB.prepare('SELECT id, email, name, pw_hash, pw_salt, pw_iter FROM users WHERE email = ?')
    .bind(email)
    .first();
  // Siempre derivar para no revelar por tiempo si el correo existe.
  const hash = await pbkdf2(password, u ? u.pw_salt : b64(randomBytes(16)), u ? u.pw_iter : PBKDF2_ITER);
  if (!u || !timingSafeEqual(hash, u.pw_hash)) throw new HttpError(401, 'Correo o contraseña incorrectos');
  const s = await newSession(env, u.id);
  return json({ ok: true, user: { id: u.id, email: u.email, name: u.name }, ...s });
}

async function logout(request, env) {
  const a = await auth(request, env);
  await env.DB.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(a.tokenHash).run();
  return json({ ok: true });
}

async function getSync(request, env) {
  const a = await auth(request, env);
  const row = await env.DB.prepare('SELECT data, size, updated_at FROM snapshots WHERE user_id = ?').bind(a.userId).first();
  return json({
    ok: true,
    user: { id: a.userId, email: a.email, name: a.name },
    snapshot: row ? JSON.parse(row.data) : null,
    size: row ? row.size : 0,
    updated_at: row ? row.updated_at : null,
  });
}

function stripPrivate(obj, depth = 0) {
  // Nunca guardar cookies/tokens de terceros aunque lleguen por error.
  if (depth > 12 || obj === null || typeof obj !== 'object') return obj;
  if (Array.isArray(obj)) return obj.map((v) => stripPrivate(v, depth + 1));
  const out = {};
  for (const [k, v] of Object.entries(obj)) {
    if (/^(cookie|cookies|sp_dc|sapisid|token|access_?token|password)$/i.test(k)) continue;
    out[k] = stripPrivate(v, depth + 1);
  }
  return out;
}

async function putSync(request, env) {
  const a = await auth(request, env);
  const body = await readJson(request, MAX_SNAPSHOT_BYTES + 1024);
  const snapshot = body && typeof body === 'object' && body.snapshot ? body.snapshot : body;
  if (!snapshot || typeof snapshot !== 'object' || Array.isArray(snapshot)) throw new HttpError(400, 'Snapshot inválido');
  const data = JSON.stringify(stripPrivate(snapshot));
  const size = enc.encode(data).length;
  if (size > MAX_SNAPSHOT_BYTES) throw new HttpError(413, 'El respaldo supera 5 MB');
  const updated = nowIso();
  await env.DB.prepare(
    `INSERT INTO snapshots (user_id, data, size, updated_at) VALUES (?, ?, ?, ?)
     ON CONFLICT(user_id) DO UPDATE SET data = excluded.data, size = excluded.size, updated_at = excluded.updated_at`,
  )
    .bind(a.userId, data, size, updated)
    .run();
  return json({ ok: true, size, updated_at: updated });
}

async function deleteAccount(request, env) {
  const a = await auth(request, env);
  const body = await readJson(request);
  const u = await env.DB.prepare('SELECT pw_hash, pw_salt, pw_iter FROM users WHERE id = ?').bind(a.userId).first();
  const hash = await pbkdf2(String(body.password || ''), u.pw_salt, u.pw_iter);
  if (!timingSafeEqual(hash, u.pw_hash)) throw new HttpError(401, 'Contraseña incorrecta');
  await env.DB.batch([
    env.DB.prepare('DELETE FROM snapshots WHERE user_id = ?').bind(a.userId),
    env.DB.prepare('DELETE FROM sessions WHERE user_id = ?').bind(a.userId),
    env.DB.prepare('DELETE FROM users WHERE id = ?').bind(a.userId),
  ]);
  return json({ ok: true, deleted: true });
}

// ------------------------------------------------ v1.0.10 · Voz del DJ (TTS)
// Genera la voz del DJ con ElevenLabs y la guarda para siempre en D1: una
// frase ya generada nunca vuelve a gastar créditos.
const TTS_DEFAULT_VOICE = 'b2htR0pMe28pYwCY9gnP'; // Sofía - Confianza & Calidez
const TTS_VOICES = new Set([TTS_DEFAULT_VOICE]);
const TTS_MAX_CHARS = 220;
const TTS_MISS_LIMIT = 60; // generaciones nuevas por IP cada 15 min

const normText = (t) => String(t || '').replace(/\s+/g, ' ').trim();

function bytesToB64(bytes) {
  let s = '';
  for (let i = 0; i < bytes.length; i += 0x8000) {
    s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
  }
  return btoa(s);
}
const b64ToBytes = (b) => Uint8Array.from(atob(b), (c) => c.charCodeAt(0));

function audio(bytes, cache, hash) {
  return new Response(bytes, {
    status: 200,
    headers: {
      'content-type': 'audio/mpeg',
      'x-cache': cache,
      'x-tts-hash': hash,
      'cache-control': 'public, max-age=31536000, immutable',
      'access-control-allow-origin': '*',
      'access-control-expose-headers': 'x-cache, x-tts-hash',
    },
  });
}

async function ensureTtsTable(env) {
  await env.DB.prepare(
    `CREATE TABLE IF NOT EXISTS dj_tts_cache (
      hash TEXT PRIMARY KEY,
      voice_id TEXT NOT NULL,
      text TEXT NOT NULL,
      audio_b64 TEXT NOT NULL,
      created_at INTEGER NOT NULL
    )`,
  ).run();
}

async function djTts(request, env) {
  const body = await readJson(request, 8 * 1024);
  const text = normText(body.text);
  const voiceId = String(body.voiceId || TTS_DEFAULT_VOICE);
  if (!text) throw new HttpError(400, 'Falta el texto');
  if (text.length > TTS_MAX_CHARS) throw new HttpError(400, `Máximo ${TTS_MAX_CHARS} caracteres`);
  if (!TTS_VOICES.has(voiceId)) throw new HttpError(400, 'Voz no permitida');
  const hash = await sha256(`${voiceId}:${text}`);
  let row;
  try {
    row = await env.DB.prepare('SELECT audio_b64 FROM dj_tts_cache WHERE hash = ?').bind(hash).first();
  } catch (e) {
    await ensureTtsTable(env);
  }
  if (row) return audio(b64ToBytes(row.audio_b64), 'HIT', hash);
  if (!env.ELEVENLABS_API_KEY) throw new HttpError(503, 'Voz no configurada');
  await throttleTts(env, `tts:${request.headers.get('cf-connecting-ip') || '?'}`);
  const r = await fetch(`https://api.elevenlabs.io/v1/text-to-speech/${voiceId}?output_format=mp3_44100_64`, {
    method: 'POST',
    headers: { 'xi-api-key': env.ELEVENLABS_API_KEY, 'content-type': 'application/json', accept: 'audio/mpeg' },
    body: JSON.stringify({
      text,
      model_id: 'eleven_multilingual_v2',
      voice_settings: { stability: 0.45, similarity_boost: 0.8, style: 0.25, use_speaker_boost: true },
    }),
  });
  if (!r.ok) {
    console.error('elevenlabs', r.status, (await r.text()).slice(0, 200));
    throw new HttpError(502, 'No se pudo generar la voz');
  }
  const bytes = new Uint8Array(await r.arrayBuffer());
  if (bytes.length < 1000) throw new HttpError(502, 'Audio vacío');
  await env.DB.prepare(
    'INSERT OR IGNORE INTO dj_tts_cache (hash, voice_id, text, audio_b64, created_at) VALUES (?, ?, ?, ?, ?)',
  )
    .bind(hash, voiceId, text, bytesToB64(bytes), Date.now())
    .run();
  return audio(bytes, 'MISS', hash);
}

async function throttleTts(env, key) {
  const now = Date.now();
  const row = await env.DB.prepare('SELECT count, window_start FROM login_attempts WHERE key = ?').bind(key).first();
  if (row && now - row.window_start < ATTEMPT_WINDOW_MS) {
    if (row.count >= TTS_MISS_LIMIT) throw new HttpError(429, 'Demasiadas frases nuevas. Espera unos minutos.');
    await env.DB.prepare('UPDATE login_attempts SET count = count + 1 WHERE key = ?').bind(key).run();
  } else {
    await env.DB.prepare('INSERT OR REPLACE INTO login_attempts (key, count, window_start) VALUES (?, 1, ?)')
      .bind(key, now)
      .run();
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const route = `${request.method} ${url.pathname.replace(/\/+$/, '') || '/'}`;
    if (request.method === 'OPTIONS') return json({ ok: true });
    try {
      switch (route) {
        case 'GET /api/health':
          return json({ ok: true, service: 'pulso-music-sync' });
        case 'POST /api/auth/register':
          return await register(request, env);
        case 'POST /api/auth/login':
          return await login(request, env);
        case 'POST /api/auth/logout':
          return await logout(request, env);
        case 'GET /api/sync':
          return await getSync(request, env);
        case 'PUT /api/sync':
          return await putSync(request, env);
        case 'DELETE /api/account':
          return await deleteAccount(request, env);
        case 'POST /api/dj/tts':
          return await djTts(request, env);
        default:
          return err(404, 'Ruta no encontrada');
      }
    } catch (e) {
      if (e instanceof HttpError) return err(e.status, e.message);
      console.error(e);
      return err(500, 'Error interno');
    }
  },
};
