'use strict';

/**
 * Pluggable private key-value storage adapter compatible with the @vercel/blob
 * subset ({ get, put, list, del }) used by community, access, collector, and
 * maintenance services.
 *
 * Modes (via STORAGE_BACKEND):
 * - 'blob' (default when Supabase env vars are absent): uses @vercel/blob
 * - 'supabase': uses Supabase PostgREST table (`suho_kv` by default)
 * - 'auto' (default): uses Supabase when SUPABASE_URL and
 *   SUPABASE_SERVICE_ROLE_KEY are both configured, otherwise @vercel/blob
 */
const SAFE_PATH = /^[A-Za-z0-9/_.-]{1,1024}$/;
const SAFE_TABLE = /^[A-Za-z_][A-Za-z0-9_]{0,62}$/;

class StorageError extends Error {
 constructor(code, status = 503) {
  super(code);
  this.code = code;
  this.status = status;
 }
}

function validatePath(pathname, { allowEmpty = false } = {}) {
 if (allowEmpty && pathname === '') return '';
 if (typeof pathname !== 'string' || !SAFE_PATH.test(pathname) || pathname.includes('..')) {
  throw new StorageError('STORAGE_INVALID_PATH', 400);
 }
 return pathname;
}

function nextPrefix(prefix) {
 if (!prefix) return null;
 const last = prefix.charCodeAt(prefix.length - 1);
 return prefix.slice(0, -1) + String.fromCharCode(last + 1);
}

function createSupabaseBlob({ url, serviceKey, table = 'suho_kv', fetcher = fetch } = {}) {
 const rawUrl = typeof url === 'string' ? url.trim().replace(/\/+$/, '') : '';
 const key = typeof serviceKey === 'string' ? serviceKey.trim() : '';
 if (!rawUrl || !key) throw new StorageError('STORAGE_NOT_CONFIGURED', 503);
 let parsed;
 try {
  parsed = new URL(rawUrl);
 } catch {
  throw new StorageError('STORAGE_INVALID_URL', 503);
 }
 const isLocal = parsed.protocol === 'http:' && ['127.0.0.1', 'localhost'].includes(parsed.hostname);
 if (parsed.protocol !== 'https:' && !isLocal) {
  throw new StorageError('STORAGE_INSECURE_URL', 503);
 }
 if (typeof table !== 'string' || !SAFE_TABLE.test(table)) {
  throw new StorageError('STORAGE_INVALID_TABLE', 503);
 }
 const endpoint = `${parsed.origin}${parsed.pathname.replace(/\/+$/, '')}/rest/v1/${table}`;

 function authHeaders(extra = {}) {
  return {
   apikey: key,
   Authorization: `Bearer ${key}`,
   Accept: 'application/json',
   ...extra,
  };
 }

 async function request(queryUrl, options) {
  let response;
  try {
   response = await fetcher(queryUrl, {
    ...options,
    signal: options?.signal ?? AbortSignal.timeout(10000),
    redirect: 'error',
   });
  } catch (error) {
   if (error?.name === 'AbortError') throw error;
   throw new StorageError('STORAGE_UNAVAILABLE', 503);
  }
  return response;
 }

 return {
  backend: 'supabase',

  async get(pathname, options = {}) {
   const safe = validatePath(pathname);
   const u = new URL(endpoint);
   u.searchParams.set('select', 'content');
   u.searchParams.set('pathname', `eq.${safe}`);
   u.searchParams.set('limit', '1');
   const r = await request(u.href, {
    method: 'GET',
    headers: authHeaders(),
    signal: options.abortSignal,
   });
   if (!r.ok) throw new StorageError('STORAGE_READ_FAILED', 503);
   let rows;
   try {
    rows = await r.json();
   } catch {
    throw new StorageError('STORAGE_READ_FAILED', 503);
   }
   if (!Array.isArray(rows) || !rows.length || typeof rows[0]?.content !== 'string') {
    return null;
   }
   return { statusCode: 200, stream: new Response(rows[0].content).body };
  },

  async put(pathname, content, options = {}) {
   const safe = validatePath(pathname);
   const text = typeof content === 'string' ? content : JSON.stringify(content);
   const overwrite = options.allowOverwrite === true;
   const u = new URL(endpoint);
   if (overwrite) u.searchParams.set('on_conflict', 'pathname');
   const prefer = overwrite
    ? 'resolution=merge-duplicates,return=minimal'
    : 'return=minimal';
   const r = await request(u.href, {
    method: 'POST',
    headers: authHeaders({
     'Content-Type': 'application/json',
     Prefer: prefer,
    }),
    body: JSON.stringify({
     pathname: safe,
     content: text,
     updated_at: new Date().toISOString(),
    }),
   });
   if (r.status === 409) throw new StorageError('STORAGE_CONFLICT', 409);
   if (!r.ok) throw new StorageError('STORAGE_WRITE_FAILED', 503);
   return { pathname: safe };
  },

  async list({ prefix = '', limit = 1000, cursor } = {}) {
   const safePrefix = validatePath(prefix, { allowEmpty: true });
   const safeLimit = Math.max(1, Math.min(1000, Number(limit) || 1000));
   const u = new URL(endpoint);
   u.searchParams.set('select', 'pathname');
   if (cursor != null) {
    const safeCursor = validatePath(cursor);
    if (safePrefix && !safeCursor.startsWith(safePrefix)) {
     throw new StorageError('STORAGE_INVALID_CURSOR', 400);
    }
    u.searchParams.append('pathname', `gt.${safeCursor}`);
   } else if (safePrefix) {
    u.searchParams.append('pathname', `gte.${safePrefix}`);
   }
   const upper = nextPrefix(safePrefix);
   if (upper) u.searchParams.append('pathname', `lt.${upper}`);
   u.searchParams.set('order', 'pathname.asc');
   u.searchParams.set('limit', String(safeLimit + 1));
   const r = await request(u.href, { method: 'GET', headers: authHeaders() });
   if (!r.ok) throw new StorageError('STORAGE_LIST_FAILED', 503);
   let rows;
   try {
    rows = await r.json();
   } catch {
    throw new StorageError('STORAGE_LIST_FAILED', 503);
   }
   if (!Array.isArray(rows)) throw new StorageError('STORAGE_LIST_FAILED', 503);
   const hasMore = rows.length > safeLimit;
   const slice = hasMore ? rows.slice(0, safeLimit) : rows;
   const blobs = slice
    .filter(x => typeof x?.pathname === 'string')
    .map(x => ({ pathname: x.pathname }));
   return {
    blobs,
    hasMore,
    ...(hasMore && blobs.length ? { cursor: blobs[blobs.length - 1].pathname } : {}),
   };
  },

  async del(pathname) {
   const safe = validatePath(pathname);
   const u = new URL(endpoint);
   u.searchParams.set('pathname', `eq.${safe}`);
   const r = await request(u.href, {
    method: 'DELETE',
    headers: authHeaders({ Prefer: 'return=minimal' }),
   });
   if (!r.ok) throw new StorageError('STORAGE_DELETE_FAILED', 503);
  },
 };
}

function resolveStorage({ blob, env = process.env, fetcher = fetch } = {}) {
 const mode = (env.STORAGE_BACKEND || 'auto').trim().toLowerCase();
 const hasSupabase = !!(env.SUPABASE_URL?.trim() && env.SUPABASE_SERVICE_ROLE_KEY?.trim());
 if (mode === 'supabase' || (mode === 'auto' && hasSupabase)) {
  return createSupabaseBlob({
   url: env.SUPABASE_URL,
   serviceKey: env.SUPABASE_SERVICE_ROLE_KEY,
   table: env.SUPABASE_KV_TABLE?.trim() || 'suho_kv',
   fetcher,
  });
 }
 if (mode !== 'blob' && mode !== 'auto') {
  throw new StorageError('STORAGE_INVALID_BACKEND', 503);
 }
 if (!blob) throw new StorageError('STORAGE_NOT_CONFIGURED', 503);
 return blob;
}

function createStorage(options = {}) {
 let cached = null;
 const target = () => (cached ??= resolveStorage(options));
 return {
  get backend() {
   return target().backend || 'blob';
  },
  get: (...args) => Promise.resolve().then(() => target().get(...args)),
  put: (...args) => Promise.resolve().then(() => target().put(...args)),
  list: (...args) => Promise.resolve().then(() => target().list(...args)),
  del: (...args) => Promise.resolve().then(() => target().del(...args)),
 };
}

module.exports = {
 createStorage,
 createSupabaseBlob,
 StorageError,
 nextPrefix,
};
