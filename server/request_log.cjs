'use strict';

/**
 * Sanitized, zero-storage-cost server request ring buffer and structured
 * runtime logger with sliding-window burst deduplication, slow-request
 * detection, and per-route statistics. Never records tokens, passwords,
 * cookies, session secrets, coordinates, IPs, raw user-agents, or user text.
 */
const SAFE_METHODS = new Set(['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS']);
const SAFE_LEVELS = new Set(['info', 'warning', 'error']);
const SAFE_ROUTE = /^[A-Za-z0-9/_.-]{1,64}$/;
const SAFE_ACTION = /^[a-z0-9_-]{1,48}$/;
const SAFE_ERROR = /^[A-Z0-9_-]{2,48}$/;
const SAFE_TRACE = /^[a-f0-9]{32}$/;
const DEDUPE_WINDOW_MS = 30000;
const DEDUPE_LOOKBACK = 5;
const SLOW_THRESHOLD_MS = 2000;

function sanitizeRoute(value) {
 if (typeof value !== 'string') return '/api/unknown';
 const base = value.split('?')[0].split('#')[0].trim();
 return SAFE_ROUTE.test(base) && !base.includes('..') ? base : '/api/unknown';
}

function createRequestLog({ maxEntries = 200, now = Date.now, emit = false, sink = console, slowThresholdMs = SLOW_THRESHOLD_MS } = {}) {
 const cap = Number.isSafeInteger(maxEntries) && maxEntries > 0 ? Math.min(maxEntries, 500) : 200;
 const entries = [];
 const routeStats = new Map();
 let total = 0;
 let errors = 0;
 let warnings = 0;
 let slowRequests = 0;
 let durationSum = 0;
 let durationCount = 0;
 let maxDurationMs = null;

 function updateRouteStats(route, level, duration) {
  let stat = routeStats.get(route);
  if (!stat) {
   if (routeStats.size >= 32) routeStats.delete(routeStats.keys().next().value);
   stat = { count: 0, errors: 0, durationSum: 0, durationCount: 0 };
   routeStats.set(route, stat);
  }
  stat.count++;
  if (level === 'error') stat.errors++;
  if (duration !== null) {
   stat.durationSum += duration;
   stat.durationCount++;
  }
 }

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

  const nowMs = typeof now === 'function' ? now() : Date.now();
  const timestamp = new Date(nowMs).toISOString();
  const isSlow = safeDuration !== null && safeDuration >= slowThresholdMs;

  total++;
  if (resolvedLevel === 'error') errors++;
  else if (resolvedLevel === 'warning') warnings++;
  if (isSlow) slowRequests++;
  if (safeDuration !== null) {
   durationSum += safeDuration;
   durationCount++;
   if (maxDurationMs === null || safeDuration > maxDurationMs) maxDurationMs = safeDuration;
  }
  updateRouteStats(safeRoute, resolvedLevel, safeDuration);

  let entry = null;
  const lookback = Math.min(entries.length, DEDUPE_LOOKBACK);
  for (let i = 0; i < lookback; i++) {
   const prev = entries[i];
   if (
    prev.method === safeMethod &&
    prev.route === safeRoute &&
    prev.action === safeAction &&
    prev.status === safeStatus &&
    prev.level === resolvedLevel &&
    prev.error_code === safeError
   ) {
    const prevMs = Date.parse(prev.at);
    if (Number.isFinite(prevMs) && nowMs - prevMs >= 0 && nowMs - prevMs < DEDUPE_WINDOW_MS) {
     const prevPeak = prev.max_duration_ms ?? prev.duration_ms;
     const nextPeak = safeDuration === null
      ? prevPeak
      : prevPeak === null
       ? safeDuration
       : Math.max(prevPeak, safeDuration);
     entry = Object.freeze({
      at: timestamp,
      method: safeMethod,
      route: safeRoute,
      action: safeAction,
      status: safeStatus,
      duration_ms: safeDuration ?? prev.duration_ms,
      max_duration_ms: nextPeak,
      count: (prev.count || 1) + 1,
      slow: Boolean(prev.slow || isSlow),
      level: resolvedLevel,
      error_code: safeError,
      trace: safeTrace ?? prev.trace,
     });
     entries.splice(i, 1);
     entries.unshift(entry);
    }
    break;
   }
  }

  if (!entry) {
   entry = Object.freeze({
    at: timestamp,
    method: safeMethod,
    route: safeRoute,
    action: safeAction,
    status: safeStatus,
    duration_ms: safeDuration,
    max_duration_ms: safeDuration,
    count: 1,
    slow: isSlow,
    level: resolvedLevel,
    error_code: safeError,
    trace: safeTrace,
   });
   entries.unshift(entry);
   if (entries.length > cap) entries.length = cap;
  }

  if (emit && sink) {
   const payload = JSON.stringify({ event: 'server_request', ...entry });
   if (resolvedLevel === 'error' && typeof sink.warn === 'function') sink.warn(payload);
   else if (typeof sink.info === 'function') sink.info(payload);
  }
  return entry;
 }

 function list({ limit = 100, level = null, route = null } = {}) {
  const count = Number.isInteger(limit) && limit > 0 ? Math.min(limit, cap) : Math.min(100, cap);
  let filtered = entries;
  if (typeof level === 'string' && SAFE_LEVELS.has(level)) {
   filtered = filtered.filter(e => e.level === level);
  }
  if (typeof route === 'string' && route.trim()) {
   const clean = sanitizeRoute(route);
   filtered = filtered.filter(e => e.route === clean);
  }
  return filtered.slice(0, count);
 }

 function summary() {
  const byRoute = {};
  for (const [route, stat] of routeStats.entries()) {
   byRoute[route] = {
    count: stat.count,
    errors: stat.errors,
    avg_duration_ms: stat.durationCount === 0 ? null : Math.round(stat.durationSum / stat.durationCount),
   };
  }
  return {
   total,
   buffered: entries.length,
   errors,
   warnings,
   slow_requests: slowRequests,
   avg_duration_ms: durationCount === 0 ? null : Math.round(durationSum / durationCount),
   max_duration_ms: maxDurationMs,
   by_route: byRoute,
  };
 }

 function clear() {
  entries.length = 0;
  routeStats.clear();
  total = 0;
  errors = 0;
  warnings = 0;
  slowRequests = 0;
  durationSum = 0;
  durationCount = 0;
  maxDurationMs = null;
 }

 return Object.freeze({ record, list, summary, clear });
}

const defaultRequestLog = createRequestLog({ emit: true });

module.exports = { createRequestLog, defaultRequestLog, sanitizeRoute };
