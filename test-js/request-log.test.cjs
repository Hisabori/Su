'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { createRequestLog } = require('../server/request_log.cjs');

test('request log sanitizes routes, strips query secrets, classifies levels, and caps ring buffer', () => {
 let clock = 1700000000000;
 const emitted = [];
 const log = createRequestLog({
  maxEntries: 3,
  now: () => (clock += 1000),
  emit: true,
  sink: {
   info: line => emitted.push({ stream: 'info', data: JSON.parse(line) }),
   warn: line => emitted.push({ stream: 'warn', data: JSON.parse(line) }),
  },
 });

 log.record({
  method: 'get',
  route: '/api/weather?lat=37.56&lon=126.97&serviceKey=SUPER_SECRET',
  status: 200,
  durationMs: 42.4,
  trace: '0123456789abcdef0123456789abcdef',
 });
 log.record({
  method: 'POST',
  route: '/api/community',
  action: 'list',
  status: 401,
  durationMs: 18,
  errorCode: 'HTTP_401',
 });
 log.record({
  method: 'PUT',
  route: '../etc/passwd',
  action: 'Bearer secret-token',
  status: 503,
  durationMs: 2400,
  errorCode: 'DVC-202',
 });
 log.record({
  method: 'GET',
  route: '/api/bus?lat=37.1&lon=127.1',
  action: 'stops',
  status: 200,
  durationMs: 60,
 });

 const rows = log.list();
 assert.equal(rows.length, 3);
 assert.equal(rows[0].route, '/api/bus');
 assert.equal(rows[0].action, 'stops');
 assert.equal(rows[1].route, '/api/unknown');
 assert.equal(rows[1].action, null);
 assert.equal(rows[1].level, 'error');
 assert.equal(rows[1].slow, true);
 assert.equal(rows[2].route, '/api/community');
 assert.equal(rows[2].level, 'warning');

 assert.equal(log.list({ level: 'error' }).length, 1);
 assert.equal(log.list({ route: '/api/bus' }).length, 1);

 const serialized = JSON.stringify({ rows, emitted });
 assert.equal(serialized.includes('SUPER_SECRET'), false);
 assert.equal(serialized.includes('37.56'), false);
 assert.equal(serialized.includes('secret-token'), false);

 const sum = log.summary();
 assert.equal(sum.total, 4);
 assert.equal(sum.buffered, 3);
 assert.equal(sum.errors, 1);
 assert.equal(sum.warnings, 1);
 assert.equal(sum.slow_requests, 1);
 assert.equal(sum.avg_duration_ms, 630);
 assert.equal(sum.max_duration_ms, 2400);
 assert.equal(sum.by_route['/api/weather'].count, 1);
 assert.equal(sum.by_route['/api/unknown'].errors, 1);

 assert.equal(emitted.filter(e => e.stream === 'warn').length, 1);
 assert.equal(emitted.filter(e => e.stream === 'info').length, 3);
});

test('request log coalesces interleaved identical requests within 30s and tracks max_duration_ms', () => {
 let clock = 1700000000000;
 const log = createRequestLog({
  now: () => (clock += 5000),
 });

 log.record({ method: 'GET', route: '/api/maintenance', status: 200, durationMs: 25 });
 log.record({ method: 'GET', route: '/api/weather', status: 200, durationMs: 140 });
 log.record({ method: 'GET', route: '/api/maintenance', status: 200, durationMs: 95 });

 const rows = log.list();
 assert.equal(rows.length, 2);
 assert.equal(rows[0].route, '/api/maintenance');
 assert.equal(rows[0].count, 2);
 assert.equal(rows[0].duration_ms, 95);
 assert.equal(rows[0].min_duration_ms, 25);
 assert.equal(rows[0].avg_duration_ms, 60);
 assert.equal(rows[0].max_duration_ms, 95);
 assert.equal(rows[0].first_at !== rows[0].at, true);
 assert.equal(log.summary().total, 3);
 assert.equal(log.summary().buffered, 2);
});

test('request log computes status buckets, P95, top errors, and filters by action/error/slow/trace while sanitizing client/auth enums', () => {
 let clock = 1700000000000;
 const log = createRequestLog({ now: () => (clock += 2000) });

 log.record({
  method: 'POST',
  route: '/api/community',
  action: 'list',
  status: 200,
  durationMs: 40,
  client: 'ios',
  authMode: 'member',
  trace: 'aaaa1111bbbb2222cccc3333dddd4444',
 });
 log.record({
  method: 'POST',
  route: '/api/community',
  action: 'device_sample',
  status: 503,
  durationMs: 2500,
  errorCode: 'DVC-202',
  client: 'Mozilla/5.0 raw-ua-must-drop',
  authMode: 'Bearer secret-must-drop',
  trace: 'ffff9999eeee8888dddd7777cccc6666',
 });
 log.record({
  method: 'GET',
  route: '/api/bus',
  action: 'stops',
  status: 503,
  durationMs: 120,
  errorCode: 'BUS-KEY-UNREGISTERED',
 });
 log.record({
  method: 'POST',
  route: '/api/access',
  action: 'open',
  status: null,
  durationMs: 3100,
  errorCode: 'ACC-203',
 });

 assert.equal(log.list({ slowOnly: true }).length, 2);
 assert.equal(log.list({ action: 'device_sample' }).length, 1);
 assert.equal(log.list({ errorCode: 'dvc-202' }).length, 1);
 assert.equal(log.list({ trace: 'aaaa1111' }).length, 1);

 const memberRow = log.list({ trace: 'aaaa1111' })[0];
 assert.equal(memberRow.client, 'ios');
 assert.equal(memberRow.auth_mode, 'member');

 const sanitizedRow = log.list({ action: 'device_sample' })[0];
 assert.equal(sanitizedRow.client, null);
 assert.equal(sanitizedRow.auth_mode, null);

 const s = log.summary();
 assert.deepEqual(s.status_buckets, {
  ok_2xx: 1,
  redirect_3xx: 0,
  client_4xx: 0,
  server_5xx: 2,
  network_err: 1,
 });
 assert.equal(s.min_duration_ms, 40);
 assert.equal(s.max_duration_ms, 3100);
 assert.equal(s.p95_duration_ms, 3100);
 assert.equal(s.top_errors.length, 3);
 assert.equal(s.by_route['/api/community'].max_duration_ms, 2500);
 assert.equal(s.by_route['/api/community'].slow, 1);
});
