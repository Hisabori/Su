'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { runCli, CliError } = require('../scripts/suho-cli.cjs');

test('suho CLI blocks command-line secrets and insecure non-local URLs', async () => {
 let networkCalls = 0;
 const fetcher = async () => {
  networkCalls++;
  return Response.json({});
 };
 await assert.rejects(
  runCli(['logs', '--password=my-secret'], { fetcher }),
  err => err instanceof CliError && /명령줄 인자/.test(err.message)
 );
 await assert.rejects(
  runCli(['maintenance', 'off', '--token=my-vercel-token'], { fetcher }),
  err => err instanceof CliError && /명령줄 인자/.test(err.message)
 );
 await assert.rejects(
  runCli(['health', '--url=http://example.com'], { fetcher }),
  err => err instanceof CliError && /https:\/\//.test(err.message)
 );
 assert.equal(networkCalls, 0);
});

test('suho health distinguishes core endpoints from optional public API keys', async () => {
 const lines = [];
 const fetcher = async url => {
  const u = new URL(url);
  if (u.pathname === '/') return new Response('ok', { status: 200 });
  if (u.pathname === '/pwa-admin.html') return new Response('ok', { status: 200 });
  if (u.pathname === '/api/maintenance') {
   return Response.json({ active: false }, { status: 200 });
  }
  if (u.pathname === '/api/community') {
   return Response.json({ message: 'auth' }, { status: 401 });
  }
  if (u.pathname === '/api/weather') {
   return Response.json(
    { source: 'kma', current: { temperature_2m: 4.2 } },
    { status: 200 }
   );
  }
  if (u.pathname === '/api/bus') {
   return Response.json({ error_code: 'BUS-KEY-UNREGISTERED' }, { status: 503 });
  }
  return new Response('not found', { status: 404 });
 };

 const normal = await runCli(['health'], {
  fetcher,
  stdout: l => lines.push(l),
 });
 assert.equal(normal.exitCode, 0);
 assert.equal(normal.data.coreFailed, 0);
 assert.equal(normal.data.optionalFailed, 1);
 assert.ok(lines.join('\n').includes('BUS-KEY-UNREGISTERED'));

 const strict = await runCli(['health', '--strict', '--json'], {
  fetcher,
  stdout: () => {},
 });
 assert.equal(strict.exitCode, 1);
});

test('suho logs and admin hash password with SHA-256 and always logout ephemeral session', async () => {
 const actions = [];
 const rawSecret = 'admin-pass-1234!';
 const expectedHash = createHash('sha256').update(rawSecret).digest('hex');

 const fetcher = async (url, options) => {
  assert.equal(url, 'https://suho-angel.vercel.app/api/community');
  const body = JSON.parse(options.body);
  actions.push(body.action);
  if (body.action === 'login') {
   assert.equal(body.username, 'cesco31');
   assert.equal(body.password, expectedHash);
   assert.notEqual(body.password, rawSecret);
   return Response.json({
    ret: 1,
    pwa_admin: true,
    access_token: 'ephemeral-jwt',
    community_session: 'f'.repeat(64),
   });
  }
  assert.equal(options.headers.Authorization, 'Bearer ephemeral-jwt');
  assert.equal(options.headers['X-Community-Session'], 'f'.repeat(64));
  if (body.action === 'pwa_admin_requests') {
   return Response.json({
    summary: {
     total: 12,
     buffered: 1,
     errors: 0,
     warnings: 0,
     slow_requests: 0,
     avg_duration_ms: 21,
     max_duration_ms: 45,
     by_route: { '/api/weather': { count: 12, errors: 0, avg_duration_ms: 21 } },
    },
    records: [
     {
      at: '2026-12-29T01:00:00.000Z',
      method: 'GET',
      route: '/api/weather',
      action: null,
      status: 200,
      duration_ms: 21,
      count: 3,
      level: 'info',
     },
    ],
   });
  }
  if (body.action === 'pwa_admin_hide') {
   return Response.json({ message: '글을 찾을 수 없습니다.' }, { status: 404 });
  }
  if (body.action === 'logout') {
   return Response.json({ loggedOut: true });
  }
  return Response.json({ active: false, storageBackend: 'supabase', source: 'admin' });
 };

 const printed = [];
 const res = await runCli(['logs', '--limit=10'], {
  fetcher,
  env: { SUHO_ADMIN_PASSWORD: rawSecret },
  stdout: l => printed.push(l),
 });
 assert.equal(res.exitCode, 0);
 assert.deepEqual(actions, ['login', 'pwa_admin_requests', 'logout']);
 assert.ok(printed.join('\n').includes('/api/weather'));
 assert.equal(printed.join('\n').includes('ephemeral-jwt'), false);

 // Even when an admin mutation fails (404), logout must still run in finally.
 actions.length = 0;
 await assert.rejects(
  runCli(['admin', 'hide', 'missing-post-id'], {
   fetcher,
   env: { SUHO_ADMIN_PASSWORD: rawSecret },
   stdout: () => {},
  }),
  /HTTP 404/
 );
 assert.deepEqual(actions, ['login', 'pwa_admin_hide', 'logout']);
});

test('suho storage status and info never print raw credentials', async () => {
 const out = [];
 const storageRes = await runCli(['storage', 'status', '--json'], {
  env: {
   STORAGE_BACKEND: 'auto',
   SUPABASE_URL: 'https://proj.supabase.co',
   SUPABASE_SERVICE_ROLE_KEY: 'super-secret-supabase-role-key',
  },
  stdout: l => out.push(l),
 });
 assert.equal(storageRes.exitCode, 0);
 assert.equal(storageRes.data.resolvedBackend, 'supabase');
 assert.equal(out.join('\n').includes('super-secret-supabase-role-key'), false);

 const infoOut = [];
 const infoRes = await runCli(['info'], { stdout: l => infoOut.push(l) });
 assert.equal(infoRes.exitCode, 0);
 assert.ok(infoOut.join('\n').includes('1.31.0+62'));
});

test('suho doctor checks version sync, partial storage env warnings, and endpoint latency', async () => {
 const fetcher = async url => {
  const u = new URL(url);
  if (u.pathname === '/') return new Response('ok', { status: 200 });
  if (u.pathname === '/pwa-admin.html') return new Response('ok', { status: 200 });
  if (u.pathname === '/api/maintenance') return Response.json({ active: false });
  if (u.pathname === '/api/community') return Response.json({ message: 'auth' }, { status: 401 });
  if (u.pathname === '/api/weather') return Response.json({ source: 'kma', current: { temperature_2m: 2.5 } });
  return Response.json({ error_code: 'BUS-KEY-UNREGISTERED' }, { status: 503 });
 };
 const lines = [];
 const res = await runCli(['doctor'], {
  fetcher,
  env: { SUPABASE_URL: 'https://only-url.supabase.co' },
  stdout: l => lines.push(l),
 });
 assert.equal(res.exitCode, 0);
 assert.equal(res.data.project.versionSynced, true);
 assert.ok(res.data.warnings.some(w => w.includes('SUPABASE_URL')));
 assert.ok(res.data.warnings.some(w => w.includes('BUS-KEY-UNREGISTERED')));
 assert.ok(lines.join('\n').includes('통합 운영 진단'));
});

test('suho admin overview runs parallel queries inside one ephemeral session', async () => {
 const actions = [];
 const fetcher = async (_url, options) => {
  const body = JSON.parse(options.body);
  actions.push(body.action);
  if (body.action === 'login') {
   return Response.json({
    ret: 1,
    pwa_admin: true,
    access_token: 'ephemeral-jwt',
    community_session: 'e'.repeat(64),
   });
  }
  if (body.action === 'pwa_admin_status') {
   return Response.json({ active: false, storageBackend: 'blob', source: 'admin' });
  }
  if (body.action === 'pwa_admin_reports') {
   return Response.json({ reports: [{ key: 'k1', postId: 'p1', reporter: '동료', reason: '확인 요청' }] });
  }
  if (body.action === 'pwa_admin_requests') {
   return Response.json({ summary: { total: 42, errors: 1, slow_requests: 0, avg_duration_ms: 19 }, records: [] });
  }
  if (body.action === 'pwa_admin_access') {
   return Response.json({ records: [{ at: '2026-12-29T01:00:00Z', user_id: 31, name: '관리자', kind: 'password_login' }] });
  }
  return Response.json({ loggedOut: true });
 };

 const out = [];
 const res = await runCli(['admin', 'overview'], {
  fetcher,
  env: { SUHO_ADMIN_PASSWORD: 'admin-secret-password' },
  stdout: l => out.push(l),
 });
 assert.equal(res.exitCode, 0);
 assert.equal(actions.filter(a => a === 'login').length, 1);
 assert.equal(actions.filter(a => a === 'logout').length, 1);
 assert.equal(res.data.openReports, 1);
 assert.equal(res.data.recentAccessCount, 1);
 assert.ok(out.join('\n').includes('미처리 신고: 1건'));
});

test('suho logs forwards detailed filters (--slow, --action, --error, --trace) and prints status buckets and P95', async () => {
 let receivedPayload = null;
 const fetcher = async (_url, options) => {
  const body = JSON.parse(options.body);
  if (body.action === 'login') {
   return Response.json({
    ret: 1,
    pwa_admin: true,
    access_token: 'ephemeral-jwt',
    community_session: 'c'.repeat(64),
   });
  }
  if (body.action === 'pwa_admin_requests') {
   receivedPayload = body;
   return Response.json({
    summary: {
     total: 20,
     buffered: 2,
     errors: 2,
     warnings: 1,
     slow_requests: 1,
     min_duration_ms: 12,
     avg_duration_ms: 180,
     p95_duration_ms: 2450,
     max_duration_ms: 2450,
     status_buckets: { ok_2xx: 17, redirect_3xx: 0, client_4xx: 1, server_5xx: 2, network_err: 0 },
     top_errors: [{ code: 'DVC-202', count: 2 }],
     by_route: { '/api/community': { count: 20, errors: 2, slow: 1, avg_duration_ms: 180, max_duration_ms: 2450 } },
    },
    records: [
     {
      at: '2026-12-29T02:00:00.000Z',
      first_at: '2026-12-29T01:59:40.000Z',
      method: 'POST',
      route: '/api/community',
      action: 'device_sample',
      status: 503,
      duration_ms: 2450,
      min_duration_ms: 2100,
      max_duration_ms: 2450,
      count: 2,
      slow: true,
      level: 'error',
      error_code: 'DVC-202',
      auth_mode: 'member',
      client: 'ios',
      trace: 'abcd1234abcd1234abcd1234abcd1234',
     },
    ],
   });
  }
  return Response.json({ loggedOut: true });
 };

 const lines = [];
 const res = await runCli(
  ['logs', '--slow', '--action=device_sample', '--error=DVC-202', '--trace=abcd1234'],
  {
   fetcher,
   env: { SUHO_ADMIN_PASSWORD: 'admin-secret-password' },
   stdout: l => lines.push(l),
  }
 );
 assert.equal(res.exitCode, 0);
 assert.equal(receivedPayload.slowOnly, true);
 assert.equal(receivedPayload.filterAction, 'device_sample');
 assert.equal(receivedPayload.errorCode, 'DVC-202');
 assert.equal(receivedPayload.filterTrace, 'abcd1234');
 const text = lines.join('\n');
 assert.ok(text.includes('P95 2450ms'));
 assert.ok(text.includes('HTTP 분포: 2xx 17건'));
 assert.ok(text.includes('주요 오류 코드: DVC-202(2건)'));
 assert.ok(text.includes('2450ms(2100~2450ms)'));
});
