'use strict';

/**
 * Sanitized, zero-storage-cost server request ring buffer and structured
 * runtime logger with sliding-window burst deduplication, slow-request
 * detection, and per-route statistics. Never records tokens, passwords,
 * cookies, session secrets, coordinates, IPs, raw user-agents, or user text.
 */
const SAFE_METHODS = new Set(['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS']);
const SAFE_LEVELS = new Set(['info', 'warning', 'error']);
const SAFE_CLIENTS = new Set(['web', 'ios', 'android', 'desktop', 'cli']);
const SAFE_AUTH_MODES = new Set(['admin', 'member', 'public', 'anonymous']);
const SAFE_ROUTE = /^[A-Za-z0-9/_.-]{1,64}$/;
const SAFE_ACTION = /^[a-z0-9_-]{1,48}$/;
const SAFE_ERROR = /^[A-Z0-9_-]{2,48}$/;
const SAFE_TRACE = /^[a-f0-9]{32}$/;
const SAFE_TRACE_PREFIX = /^[a-f0-9]{4,32}$/;
const DEDUPE_WINDOW_MS = 30000;
const DEDUPE_LOOKBACK = 5;
const SLOW_THRESHOLD_MS = 2000;

function computeP95(values) {
 if (!values.length) return null;
 const sorted = [...values].sort((a, b) => a - b);
 const idx = Math.min(sorted.length - 1, Math.max(0, Math.ceil(sorted.length * 0.95) - 1));
 return sorted[idx];
}

function sanitizeRoute(value) {
 if (typeof value !== 'string') return '/api/unknown';
 const base = value.split('?')[0].split('#')[0].trim();
 return SAFE_ROUTE.test(base) && !base.includes('..') ? base : '/api/unknown';
}

function createRequestLog({ maxEntries = 200, now = Date.now, emit = false, sink = console, slowThresholdMs = SLOW_THRESHOLD_MS } = {}) {
 const cap = Number.isSafeInteger(maxEntries) && maxEntries > 0 ? Math.min(maxEntries, 500) : 200;
 const entries = [];
 const routeStats = new Map();
 const errorCounts = new Map();
 const statusBuckets = { ok_2xx: 0, redirect_3xx: 0, client_4xx: 0, server_5xx: 0, network_err: 0 };
 let total = 0;
 let errors = 0;
 let warnings = 0;
 let slowRequests = 0;
 let durationSum = 0;
 let durationCount = 0;
 let minDurationMs = null;
 let maxDurationMs = null;

 function updateRouteStats(route, level, duration, isSlow) {
  let stat = routeStats.get(route);
  if (!stat) {
   if (routeStats.size >= 32) routeStats.delete(routeStats.keys().next().value);
   stat = { count: 0, errors: 0, warnings: 0, slow: 0, durationSum: 0, durationCount: 0, maxDurationMs: null };
   routeStats.set(route, stat);
  }
  stat.count++;
  if (level === 'error') stat.errors++;
  else if (level === 'warning') stat.warnings++;
  if (isSlow) stat.slow++;
  if (duration !== null) {
   stat.durationSum += duration;
   stat.durationCount++;
   if (stat.maxDurationMs === null || duration > stat.maxDurationMs) {
    stat.maxDurationMs = duration;
   }
  }
 }

 function updateStatusAndErrors(safeStatus, safeError) {
  if (safeStatus === null) statusBuckets.network_err++;
  else if (safeStatus >= 500) statusBuckets.server_5xx++;
  else if (safeStatus >= 400) statusBuckets.client_4xx++;
  else if (safeStatus >= 300) statusBuckets.redirect_3xx++;
  else if (safeStatus >= 200) statusBuckets.ok_2xx++;
  if (safeError) {
   if (!errorCounts.has(safeError) && errorCounts.size >= 64) {
    errorCounts.delete(errorCounts.keys().next().value);
   }
   errorCounts.set(safeError, (errorCounts.get(safeError) || 0) + 1);
  }
 }

 function record({
  method,
  route,
  action = null,
  status = null,
  durationMs = null,
  errorCode = null,
  level = null,
  trace = null,
  client = null,
  authMode = null,
 } = {}) {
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
  const safeClient = typeof client === 'string' && SAFE_CLIENTS.has(client) ? client : null;
  const safeAuth = typeof authMode === 'string' && SAFE_AUTH_MODES.has(authMode) ? authMode : null;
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
   if (minDurationMs === null || safeDuration < minDurationMs) minDurationMs = safeDuration;
   if (maxDurationMs === null || safeDuration > maxDurationMs) maxDurationMs = safeDuration;
  }
  updateRouteStats(safeRoute, resolvedLevel, safeDuration, isSlow);
  updateStatusAndErrors(safeStatus, safeError);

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
     const prevMin = prev.min_duration_ms ?? prev.duration_ms;
     const nextPeak = safeDuration === null
      ? prevPeak
      : prevPeak === null
       ? safeDuration
       : Math.max(prevPeak, safeDuration);
     const nextMin = safeDuration === null
      ? prevMin
      : prevMin === null
       ? safeDuration
       : Math.min(prevMin, safeDuration);
     const nextCount = (prev.count || 1) + 1;
     const prevAvg = prev.avg_duration_ms ?? prev.duration_ms;
     const nextAvg = safeDuration === null
      ? prevAvg
      : prevAvg === null
       ? safeDuration
       : Math.round((prevAvg * (nextCount - 1) + safeDuration) / nextCount);
     entry = Object.freeze({
      at: timestamp,
      first_at: prev.first_at || prev.at,
      method: safeMethod,
      route: safeRoute,
      action: safeAction,
      status: safeStatus,
      duration_ms: safeDuration ?? prev.duration_ms,
      min_duration_ms: nextMin,
      avg_duration_ms: nextAvg,
      max_duration_ms: nextPeak,
      count: nextCount,
      slow: Boolean(prev.slow || isSlow),
      level: resolvedLevel,
      error_code: safeError,
      trace: safeTrace ?? prev.trace,
      client: safeClient ?? prev.client ?? null,
      auth_mode: safeAuth ?? prev.auth_mode ?? null,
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
    first_at: timestamp,
    method: safeMethod,
    route: safeRoute,
    action: safeAction,
    status: safeStatus,
    duration_ms: safeDuration,
    min_duration_ms: safeDuration,
    avg_duration_ms: safeDuration,
    max_duration_ms: safeDuration,
    count: 1,
    slow: isSlow,
    level: resolvedLevel,
    error_code: safeError,
    trace: safeTrace,
    client: safeClient,
    auth_mode: safeAuth,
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

 function list({
  limit = 100,
  level = null,
  route = null,
  action = null,
  errorCode = null,
  slowOnly = false,
  trace = null,
 } = {}) {
  const count = Number.isInteger(limit) && limit > 0 ? Math.min(limit, cap) : Math.min(100, cap);
  let filtered = entries;
  if (typeof level === 'string' && SAFE_LEVELS.has(level)) {
   filtered = filtered.filter(e => e.level === level);
  }
  if (typeof route === 'string' && route.trim()) {
   const clean = sanitizeRoute(route);
   filtered = filtered.filter(e => e.route === clean);
  }
  if (typeof action === 'string' && SAFE_ACTION.test(action.trim())) {
   const cleanAction = action.trim();
   filtered = filtered.filter(e => e.action === cleanAction);
  }
  if (typeof errorCode === 'string' && SAFE_ERROR.test(errorCode.trim().toUpperCase())) {
   const cleanErr = errorCode.trim().toUpperCase();
   filtered = filtered.filter(e => e.error_code === cleanErr);
  }
  if (slowOnly === true) {
   filtered = filtered.filter(e => e.slow === true);
  }
  if (typeof trace === 'string' && SAFE_TRACE_PREFIX.test(trace.trim().toLowerCase())) {
   const prefix = trace.trim().toLowerCase();
   filtered = filtered.filter(e => typeof e.trace === 'string' && e.trace.startsWith(prefix));
  }
  return filtered.slice(0, count);
 }

 function summary() {
  const byRoute = {};
  for (const [route, stat] of routeStats.entries()) {
   byRoute[route] = {
    count: stat.count,
    errors: stat.errors,
    warnings: stat.warnings,
    slow: stat.slow,
    avg_duration_ms: stat.durationCount === 0 ? null : Math.round(stat.durationSum / stat.durationCount),
    max_duration_ms: stat.maxDurationMs,
   };
  }
  const bufferedDurations = entries
   .map(e => e.max_duration_ms ?? e.duration_ms)
   .filter(d => typeof d === 'number' && Number.isFinite(d));
  const topErrors = [...errorCounts.entries()]
   .sort((a, b) => b[1] - a[1])
   .slice(0, 5)
   .map(([code, count]) => ({ code, count }));
  return {
   total,
   buffered: entries.length,
   errors,
   warnings,
   slow_requests: slowRequests,
   min_duration_ms: minDurationMs,
   avg_duration_ms: durationCount === 0 ? null : Math.round(durationSum / durationCount),
   p95_duration_ms: computeP95(bufferedDurations),
   max_duration_ms: maxDurationMs,
   status_buckets: { ...statusBuckets },
   top_errors: topErrors,
   by_route: byRoute,
  };
 }

 function clear() {
  entries.length = 0;
  routeStats.clear();
  errorCounts.clear();
  statusBuckets.ok_2xx = 0;
  statusBuckets.redirect_3xx = 0;
  statusBuckets.client_4xx = 0;
  statusBuckets.server_5xx = 0;
  statusBuckets.network_err = 0;
  total = 0;
  errors = 0;
  warnings = 0;
  slowRequests = 0;
  durationSum = 0;
  durationCount = 0;
  minDurationMs = null;
  maxDurationMs = null;
 }

 return Object.freeze({ record, list, summary, clear });
}

const defaultRequestLog = createRequestLog({ emit: true });

module.exports = { createRequestLog, defaultRequestLog, sanitizeRoute };
