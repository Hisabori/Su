'use strict';

/**
 * Sanitized, zero-storage-cost server request ring buffer and structured
 * runtime logger. Never records tokens, passwords, cookies, session secrets,
 * coordinates, IPs, raw user-agents, or user-submitted text bodies.
 */
const SAFE_METHODS = new Set(['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS']);
const SAFE_LEVELS = new Set(['info', 'warning', 'error']);
const SAFE_ROUTE = /^[A-Za-z0-9/_.-]{1,64}$/;
const SAFE_ACTION = /^[a-z0-9_-]{1,48}$/;
const SAFE_ERROR = /^[A-Z0-9_-]{2,48}$/;
const SAFE_TRACE = /^[a-f0-9]{32}$/;

function sanitizeRoute(value) {
 if (typeof value !== 'string') return '/api/unknown';
 const base = value.split('?')[0].split('#')[0].trim();
 return SAFE_ROUTE.test(base) && !base.includes('..') ? base : '/api/unknown';
}

function createRequestLog({ maxEntries = 200, now = Date.now, emit = false, sink = console } = {}) {
 const cap = Number.isSafeInteger(maxEntries) && maxEntries > 0 ? Math.min(maxEntries, 500) : 200;
 const entries = [];
 let total = 0;
 let errors = 0;
 let warnings = 0;
 let durationSum = 0;
 let durationCount = 0;

 function record({ method, route, action = null, status = null, durationMs = null, errorCode = null, level = null, trace = null } = {}) {
  const safeMethod = typeof method === 'string' && SAFE_METHODS.has(method.toUpperCase())
   ? method.toUpperCase()
   : 'OTHER';
  const safeRoute = sanitizeRoute(route);
  const safeAction = typeof action === 'string' && SAFE_ACTION.test(action) ? action : null;
  const safeStatus = Number.isInteger(status) && status >= 100 && status <= 599 ? status : null;
  const safeDuration = typeof durationMs === 'number' && Number.isFinite(durationMs) && durationMs >= 0
   ? Math.min(600000, Math.round(durationMs))
   : null;
  const safeError = typeof errorCode === 'string' && SAFE_ERROR.test(errorCode) ? errorCode : null;
  const safeTrace = typeof trace === 'string' && SAFE_TRACE.test(trace) ? trace : null;
  const resolvedLevel = SAFE_LEVELS.has(level)
   ? level
   : safeStatus === null || safeStatus >= 500
    ? 'error'
    : safeStatus >= 400
     ? 'warning'
     : 'info';

  const timestamp = new Date(typeof now === 'function' ? now() : Date.now()).toISOString();
  const entry = Object.freeze({
   at: timestamp,
   method: safeMethod,
   route: safeRoute,
   action: safeAction,
   status: safeStatus,
   duration_ms: safeDuration,
   level: resolvedLevel,
   error_code: safeError,
   trace: safeTrace,
  });

  entries.unshift(entry);
  if (entries.length > cap) entries.length = cap;
  total++;
  if (resolvedLevel === 'error') errors++;
  else if (resolvedLevel === 'warning') warnings++;
  if (safeDuration !== null) {
   durationSum += safeDuration;
   durationCount++;
  }

  if (emit && sink) {
   const payload = JSON.stringify({ event: 'server_request', ...entry });
   if (resolvedLevel === 'error' && typeof sink.warn === 'function') sink.warn(payload);
   else if (typeof sink.info === 'function') sink.info(payload);
  }
  return entry;
 }

 function list({ limit = 100 } = {}) {
  const count = Number.isInteger(limit) && limit > 0 ? Math.min(limit, cap) : Math.min(100, cap);
  return entries.slice(0, count);
 }

 function summary() {
  return {
   total,
   buffered: entries.length,
   errors,
   warnings,
   avg_duration_ms: durationCount === 0 ? null : Math.round(durationSum / durationCount),
  };
 }

 function clear() {
  entries.length = 0;
  total = 0;
  errors = 0;
  warnings = 0;
  durationSum = 0;
  durationCount = 0;
 }

 return Object.freeze({ record, list, summary, clear });
}

const defaultRequestLog = createRequestLog({ emit: true });

module.exports = { createRequestLog, defaultRequestLog, sanitizeRoute };
