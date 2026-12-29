#!/usr/bin/env node
'use strict';

/**
 * Unified Suho Angel Operations & Admin CLI (`suho`).
 *
 * Security invariants:
 * - Never accepts passwords or tokens on the command line (blocks `--password`
 *   / `--token` flags so secrets never leak to shell history or process lists).
 * - Hashes admin password with SHA-256 lowercase hex before network transport,
 *   matching the original server contract.
 * - Ephemeral admin sessions (`community_session`) are automatically logged out
 *   in a `finally` block after every admin/logs command.
 * - Never prints tokens, session secrets, service keys, or raw upstream bodies.
 */
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const readline = require('node:readline');
const { changeMode, publicStatus } = require('./maintenance-control.cjs');
const { migrateStorage, parseArgs: parseMigrateArgs } = require('./migrate-storage.cjs');
const { createSupabaseBlob } = require('../server/storage.cjs');

const DEFAULT_URL = 'https://suho-angel.vercel.app';
const ADMIN_USERNAME = 'cesco31';

class CliError extends Error {
 constructor(message, exitCode = 1) {
  super(message);
  this.exitCode = exitCode;
 }
}

function sha256Hex(value) {
 return createHash('sha256').update(String(value), 'utf8').digest('hex');
}

function validateBaseUrl(rawUrl) {
 let parsed;
 try {
  parsed = new URL(rawUrl || DEFAULT_URL);
 } catch {
  throw new CliError('유효하지 않은 서버 주소입니다. (--url=https://...)');
 }
 const isLocal =
  parsed.protocol === 'http:' &&
  ['127.0.0.1', 'localhost'].includes(parsed.hostname);
 if (parsed.protocol !== 'https:' && !isLocal) {
  throw new CliError('보안을 위해 https:// 주소(또는 로컬 127.0.0.1/localhost)만 허용됩니다.');
 }
 return parsed.origin;
}

function parseCliArgs(argv) {
 const positionals = [];
 const flags = {};
 for (const arg of argv) {
  if (
   arg === '--password' ||
   arg.startsWith('--password=') ||
   arg === '--token' ||
   arg.startsWith('--token=')
  ) {
   throw new CliError(
    '보안을 위해 비밀번호나 토큰은 명령줄 인자로 전달할 수 없습니다. 환경변수(SUHO_ADMIN_PASSWORD / VERCEL_TOKEN) 또는 보안 프롬프트를 사용해 주세요.'
   );
  }
  if (arg.startsWith('--')) {
   const eq = arg.indexOf('=');
   if (eq > 2) {
    flags[arg.slice(2, eq)] = arg.slice(eq + 1);
   } else {
    flags[arg.slice(2)] = true;
   }
  } else if (arg === '-h') {
   flags.help = true;
  } else {
   positionals.push(arg);
  }
 }
 return { positionals, flags };
}

function promptHiddenPassword(promptText = '관리자(cesco31) 비밀번호: ') {
 return new Promise((resolve, reject) => {
  if (!process.stdin.isTTY) {
   reject(
    new CliError(
     '비대화형 실행에서는 SUHO_ADMIN_PASSWORD 환경변수를 설정해 주세요.'
    )
   );
   return;
  }
  const rl = readline.createInterface({
   input: process.stdin,
   output: process.stderr,
   terminal: true,
  });
  process.stderr.write(promptText);
  rl._writeToOutput = () => {};
  rl.question('', answer => {
   process.stderr.write('\n');
   rl.close();
   if (!answer) {
    reject(new CliError('비밀번호가 입력되지 않았습니다.'));
    return;
   }
   resolve(answer);
  });
 });
}

async function probeEndpoint(fetcher, { name, url, method = 'GET', body = null, accept, optional = false }) {
 const started = Date.now();
 try {
  const response = await fetcher(url, {
   method,
   cache: 'no-store',
   redirect: 'error',
   headers: body ? { 'Content-Type': 'application/json' } : undefined,
   body: body ? JSON.stringify(body) : undefined,
   signal: AbortSignal.timeout(10000),
  });
  const ms = Date.now() - started;
  let detail = `HTTP ${response.status}`;
  try {
   const ct = response.headers?.get?.('content-type') || '';
   if (ct.includes('application/json')) {
    const json = await response.json();
    if (typeof json?.active === 'boolean') {
     detail += ` (active=${json.active})`;
    } else if (typeof json?.source === 'string') {
     const temp = json?.current?.temperature_2m;
     detail += ` (source=${json.source}${Number.isFinite(temp) ? `, ${temp}°C` : ''})`;
    } else if (typeof json?.error_code === 'string' && /^[A-Z0-9_-]{2,40}$/.test(json.error_code)) {
     detail += ` (${json.error_code})`;
    }
   }
  } catch {
   // Ignore body inspection failure; HTTP status determines health.
  }
  const ok = accept(response.status);
  return { name, ok, optional, status: response.status, ms, detail };
 } catch (error) {
  const ms = Date.now() - started;
  const reason = error?.name === 'TimeoutError' || error?.name === 'AbortError'
   ? '시간 초과'
   : '연결 실패';
  return { name, ok: false, optional, status: null, ms, detail: reason };
 }
}

async function runHealth({ baseUrl, fetcher = fetch, strictOptional = false }) {
 const checks = await Promise.all([
  probeEndpoint(fetcher, {
   name: '앱 셸 (/)',
   url: `${baseUrl}/`,
   accept: s => s === 200,
  }),
  probeEndpoint(fetcher, {
   name: 'PWA 관리 콘솔 (/pwa-admin.html)',
   url: `${baseUrl}/pwa-admin.html`,
   accept: s => s === 200,
  }),
  probeEndpoint(fetcher, {
   name: '점검 게이트 (/api/maintenance)',
   url: `${baseUrl}/api/maintenance`,
   accept: s => s === 200,
  }),
  probeEndpoint(fetcher, {
   name: '커뮤니티 인증 게이트 (/api/community)',
   url: `${baseUrl}/api/community`,
   method: 'POST',
   body: { action: 'list' },
   accept: s => s === 401 || s === 403 || s === 200,
  }),
  probeEndpoint(fetcher, {
   name: '기상청 날씨 프록시 (/api/weather)',
   url: `${baseUrl}/api/weather?lat=37.57&lon=126.98`,
   accept: s => s === 200,
   optional: true,
  }),
  probeEndpoint(fetcher, {
   name: 'TAGO 버스 프록시 (/api/bus)',
   url: `${baseUrl}/api/bus?mode=stops&lat=37.57&lon=126.98`,
   accept: s => s === 200,
   optional: true,
  }),
 ]);

 const coreFailed = checks.filter(c => !c.optional && !c.ok).length;
 const optionalFailed = checks.filter(c => c.optional && !c.ok).length;
 const ok = coreFailed === 0 && (!strictOptional || optionalFailed === 0);
 return {
  checkedAt: new Date().toISOString(),
  target: baseUrl,
  ok,
  coreFailed,
  optionalFailed,
  checks,
 };
}

async function withAdminSession({ baseUrl, fetcher = fetch, env = process.env, promptPassword = promptHiddenPassword }, task) {
 const rawPassword =
  typeof env.SUHO_ADMIN_PASSWORD === 'string' && env.SUHO_ADMIN_PASSWORD.length > 0
   ? env.SUHO_ADMIN_PASSWORD
   : await promptPassword();
 const passwordHash = /^[a-f0-9]{64}$/.test(rawPassword)
  ? rawPassword
  : sha256Hex(rawPassword);

 async function callCommunity(action, payload = {}, auth = null) {
  const response = await fetcher(`${baseUrl}/api/community`, {
   method: 'POST',
   cache: 'no-store',
   redirect: 'error',
   headers: {
    'Content-Type': 'application/json',
    Origin: baseUrl,
    ...(auth
     ? {
        Authorization: `Bearer ${auth.token}`,
        'X-Community-Session': auth.session,
       }
     : {}),
   },
   body: JSON.stringify({ action, ...payload }),
   signal: AbortSignal.timeout(25000),
  });
  let data = {};
  try {
   data = await response.json();
  } catch {
   throw new CliError(`서버 응답을 해석하지 못했습니다. (HTTP ${response.status})`);
  }
  if (!response.ok) {
   throw new CliError(
    typeof data?.message === 'string'
     ? `${data.message} (HTTP ${response.status})`
     : `요청 실패 (HTTP ${response.status})`
   );
  }
  return data;
 }

 const login = await callCommunity('login', {
  username: ADMIN_USERNAME,
  password: passwordHash,
  client: 'desktop',
 });
 if (Number(login?.ret) !== 1) {
  throw new CliError('관리자 로그인에 실패했습니다. 계정 상태와 비밀번호를 확인해 주세요.');
 }
 if (login?.community_session_error_code === 'SESSION_STORAGE_UNAVAILABLE') {
  throw new CliError(
   '계정 인증은 완료됐지만 서버 저장소 오류로 관리 세션을 만들지 못했습니다.'
  );
 }
 const token = login?.access_token ?? login?.jwt_access_token;
 const session = login?.community_session;
 if (login?.pwa_admin !== true || typeof token !== 'string' || typeof session !== 'string') {
  throw new CliError('PWA 관리 권한 또는 관리 세션을 확인하지 못했습니다.');
 }

 const auth = { token, session };
 try {
  return await task((action, payload) => callCommunity(action, payload, auth));
 } finally {
  try {
   await callCommunity('logout', {}, auth);
  } catch {
   // Ephemeral session expires automatically if cleanup request fails.
  }
 }
}

function inspectStorageEnv(env = process.env) {
 const explicitMode = (env.STORAGE_BACKEND || 'auto').trim().toLowerCase();
 const hasSupabaseUrl = Boolean(env.SUPABASE_URL?.trim());
 const hasSupabaseKey = Boolean(env.SUPABASE_SERVICE_ROLE_KEY?.trim());
 const hasBlobToken = Boolean(env.BLOB_READ_WRITE_TOKEN?.trim());
 const activeBackend =
  explicitMode === 'supabase'
   ? 'supabase'
   : explicitMode === 'blob'
    ? 'blob'
    : hasSupabaseUrl && hasSupabaseKey
     ? 'supabase'
     : 'blob';
 return {
  configuredMode: explicitMode,
  resolvedBackend: activeBackend,
  supabaseUrlConfigured: hasSupabaseUrl,
  supabaseServiceKeyConfigured: hasSupabaseKey,
  vercelBlobTokenConfigured: hasBlobToken,
  table: env.SUPABASE_KV_TABLE?.trim() || 'suho_kv',
 };
}

function readPubspecVersion(rootDir = path.resolve(__dirname, '..')) {
 try {
  const raw = fs.readFileSync(path.join(rootDir, 'pubspec.yaml'), 'utf8');
  const match = /^version:\s*(\S+)/m.exec(raw);
  return match ? match[1].trim() : null;
 } catch {
  return null;
 }
}

function readVerificationSummary(rootDir = path.resolve(__dirname, '..')) {
 const file = path.join(rootDir, 'verification.json');
 const raw = JSON.parse(fs.readFileSync(file, 'utf8'));
 return {
  version: raw.version,
  flutter: raw.flutter,
  dart: raw.dart,
  verifiedAt: raw.verified_at,
  analyze: raw.analyze,
  flutterTestsPassed: raw.flutter_tests_passed,
  nodeTestsPassed: raw.node_tests_passed,
  webBuild: raw.web_build,
 };
}

function helpText() {
 return [
  '수호천사 통합 운영·관리 CLI (suho)',
  '',
  '사용법:',
  '  node scripts/suho-cli.cjs <명령> [옵션]   (또는 .\\suho.cmd <명령>)',
  '',
  '주요 명령:',
  '  doctor [--url=<주소>] [--strict] [--json]',
  '      런타임·버전 정합성·스토리지 환경변수·6개 라이브 엔드포인트 응답속도 통합 진단',
  '',
  '  health [--url=<주소>] [--strict] [--json]',
  '      앱 셸·관리 콘솔·점검 게이트·커뮤니티·날씨·버스 6개 엔드포인트 상태 및 응답시간 점검',
  '',
  '  logs [--level=error|warning|info] [--route=/api/...] [--action=...] [--error=...] [--trace=...] [--slow] [--limit=50] [--json]',
  '      서버 런타임 요청 로그(상태분포·P95 지연시간·오류코드 순위·라우트별 상세 통계) 조회',
  '',
  '  maintenance [status|on|off|auto] [--via=admin|operator] [--json]',
  '      점검 모드 상태 확인 또는 전환 (기본 status; admin은 즉시 반영, operator는 Vercel 재배포)',
  '',
  '  admin <overview|status|access|posts|reports|pin|unpin|hide|unhide|resolve> [대상ID] [--json]',
  '      원격 PWA 관리자 통합 대시보드·조회 및 커뮤니티 공지·숨김·신고 처리 (종료 시 자동 로그아웃)',
  '',
  '  storage <status|migrate> [--dry-run|--apply] [--prefix=...] [--json]',
  '      스토리지 백엔드(Supabase KV / Vercel Blob) 설정 진단 및 데이터 마이그레이션',
  '',
  '  info [--json]',
  '      현재 앱 버전 및 최근 검증(verification.json) 요약 출력',
  '',
  '보안 안내:',
  '  - 비밀번호·토큰은 명령줄 인자로 받지 않습니다. SUHO_ADMIN_PASSWORD / VERCEL_TOKEN 환경변수',
  '    또는 실행 시 표시되는 숨김 프롬프트를 사용해 주세요.',
 ].join('\n');
}

function printOutput(data, { json = false, stdout = console.log }, formatter) {
 if (json) {
  stdout(JSON.stringify(data, null, 2));
 } else {
  stdout(formatter(data));
 }
}

async function runCli(argv, deps = {}) {
 const {
  fetcher = fetch,
  env = process.env,
  promptPassword = promptHiddenPassword,
  stdout = line => console.log(line),
  rootDir = path.resolve(__dirname, '..'),
 } = deps;

 const { positionals, flags } = parseCliArgs(argv);
 const command = positionals[0] || 'help';
 const asJson = flags.json === true;

 if (flags.help || command === 'help') {
  stdout(helpText());
  return { exitCode: 0 };
 }

 const baseUrl = validateBaseUrl(
  typeof flags.url === 'string' ? flags.url : env.SUHO_BASE_URL || DEFAULT_URL
 );

 if (command === 'info') {
  const info = readVerificationSummary(rootDir);
  printOutput(info, { json: asJson, stdout }, d => [
   `[수호천사 프로젝트 정보] v${d.version}`,
   `- SDK: Flutter ${d.flutter} / Dart ${d.dart}`,
   `- 최근 검증일: ${d.verifiedAt} (정적분석: ${d.analyze}, 웹빌드: ${d.webBuild})`,
   `- 통과 테스트: Flutter ${d.flutterTestsPassed}개 · Node ${d.nodeTestsPassed}개`,
  ].join('\n'));
  return { exitCode: 0, data: info };
 }

 if (command === 'doctor') {
  const nodeMajor = Number(process.versions.node.split('.')[0]);
  const nodeOk = Number.isFinite(nodeMajor) && nodeMajor >= 22;
  const verification = readVerificationSummary(rootDir);
  const pubspecVersion = readPubspecVersion(rootDir);
  const versionSynced = !pubspecVersion || pubspecVersion === verification.version;
  const storage = inspectStorageEnv(env);
  const warnings = [];
  if (!nodeOk) {
   warnings.push(`Node.js 22 이상이 권장됩니다. (현재 v${process.versions.node})`);
  }
  if (!versionSynced) {
   warnings.push(`pubspec.yaml(${pubspecVersion})과 verification.json(${verification.version}) 버전이 다릅니다.`);
  }
  if (!['auto', 'supabase', 'blob'].includes(storage.configuredMode)) {
   warnings.push(`알 수 없는 STORAGE_BACKEND 값입니다: ${storage.configuredMode}`);
  }
  if (storage.supabaseUrlConfigured !== storage.supabaseServiceKeyConfigured) {
   warnings.push('SUPABASE_URL과 SUPABASE_SERVICE_ROLE_KEY 중 하나만 설정되어 있습니다.');
  }
  if (storage.configuredMode === 'supabase' && (!storage.supabaseUrlConfigured || !storage.supabaseServiceKeyConfigured)) {
   warnings.push('STORAGE_BACKEND=supabase 모드이나 필수 Supabase 환경변수가 누락되었습니다.');
  }
  const health = await runHealth({
   baseUrl,
   fetcher,
   strictOptional: flags.strict === true,
  });
  for (const item of health.checks) {
   if (!item.ok && item.detail.includes('BUS-KEY-UNREGISTERED')) {
    warnings.push('TAGO 버스 API 키가 미등록 상태입니다. [BUS-KEY-UNREGISTERED] (Vercel TAGO_SERVICE_KEY 활용승인 확인)');
   } else if (!item.ok && item.detail.includes('WX-NOT-CONFIGURED')) {
    warnings.push('기상청 날씨 API 키(KMA_SERVICE_KEY)가 설정되지 않았습니다. [WX-NOT-CONFIGURED]');
   }
  }
  const timings = health.checks.map(c => c.ms).filter(n => Number.isFinite(n));
  const avgMs = timings.length
   ? Math.round(timings.reduce((a, b) => a + b, 0) / timings.length)
   : 0;
  const slowest = health.checks.reduce(
   (prev, cur) => (!prev || cur.ms > prev.ms ? cur : prev),
   null
  );
  const ok = nodeOk && versionSynced && health.ok;
  const report = {
   checkedAt: health.checkedAt,
   ok,
   runtime: { node: process.versions.node, nodeOk },
   project: {
    version: verification.version,
    pubspecVersion,
    versionSynced,
    flutterTestsPassed: verification.flutterTestsPassed,
    nodeTestsPassed: verification.nodeTestsPassed,
   },
   storage,
   latency: {
    avgMs,
    maxMs: slowest ? slowest.ms : 0,
    slowestEndpoint: slowest ? slowest.name : null,
   },
   health,
   warnings,
  };
  printOutput(report, { json: asJson, stdout }, r => {
   const lines = [
    `[수호천사 통합 운영 진단 (doctor)] ${r.ok ? '양호' : '점검 필요'}`,
    `- 런타임: Node v${r.runtime.node} (${r.runtime.nodeOk ? '정상' : '업그레이드 권장'})`,
    `- 버전 정합성: v${r.project.version} (${r.project.versionSynced ? '일치' : '불일치'}) · 테스트 Flutter ${r.project.flutterTestsPassed} / Node ${r.project.nodeTestsPassed}`,
    `- 로컬 스토리지 모드: ${r.storage.resolvedBackend} (설정=${r.storage.configuredMode})`,
    `- 라이브 헬스체크 (${r.health.target}): 필수 실패 ${r.health.coreFailed}건 · 선택 미준비 ${r.health.optionalFailed}건`,
    `- 응답 속도: 평균 ${r.latency.avgMs}ms · 최대 ${r.latency.maxMs}ms${r.latency.slowestEndpoint ? ` (${r.latency.slowestEndpoint})` : ''}`,
   ];
   if (r.warnings.length) {
    lines.push('', '참고 및 권장 조치:');
    for (const w of r.warnings) lines.push(`  * ${w}`);
   }
   return lines.join('\n');
  });
  return { exitCode: ok ? 0 : 1, data: report };
 }

 if (command === 'health') {
  const report = await runHealth({
   baseUrl,
   fetcher,
   strictOptional: flags.strict === true,
  });
  printOutput(report, { json: asJson, stdout }, r => {
   const lines = [
    `[수호천사 서비스 헬스체크] ${r.target}`,
    `상태: ${r.ok ? '정상' : '확인 필요'} (필수 실패 ${r.coreFailed}건 · 선택 API 미준비 ${r.optionalFailed}건)`,
    '',
   ];
   for (const item of r.checks) {
    const mark = item.ok ? '[정상]' : item.optional ? '[참고]' : '[오류]';
    lines.push(`${mark} ${item.name} — ${item.detail} · ${item.ms}ms`);
   }
   return lines.join('\n');
  });
  return { exitCode: report.ok ? 0 : 1, data: report };
 }

 if (command === 'logs') {
  const limit = flags.limit == null ? 30 : Number(flags.limit);
  if (!Number.isInteger(limit) || limit < 1 || limit > 200) {
   throw new CliError('--limit 값은 1~200 사이의 정수여야 합니다.');
  }
  const level = typeof flags.level === 'string' ? flags.level : undefined;
  if (level && !['info', 'warning', 'error'].includes(level)) {
   throw new CliError('--level 값은 info, warning, error 중 하나여야 합니다.');
  }
  const route = typeof flags.route === 'string' ? flags.route : undefined;
  const filterAction = typeof flags.action === 'string' ? flags.action : undefined;
  const errorCode = typeof flags.error === 'string' ? flags.error : undefined;
  const filterTrace = typeof flags.trace === 'string' ? flags.trace : undefined;
  const slowOnly = flags.slow === true;

  const data = await withAdminSession(
   { baseUrl, fetcher, env, promptPassword },
   call =>
    call('pwa_admin_requests', {
     limit,
     ...(level ? { level } : {}),
     ...(route ? { route } : {}),
     ...(filterAction ? { filterAction } : {}),
     ...(errorCode ? { errorCode } : {}),
     ...(filterTrace ? { filterTrace } : {}),
     ...(slowOnly ? { slowOnly: true } : {}),
    })
  );

  printOutput(data, { json: asJson, stdout }, d => {
   const s = d.summary || {};
   const sb = s.status_buckets;
   const lines = [
    `[서버 요청 로그] 누적 ${s.total ?? 0}건 (버퍼 ${s.buffered ?? 0}건 · 오류 ${s.errors ?? 0}건 · 주의 ${s.warnings ?? 0}건 · 지연 ${s.slow_requests ?? 0}건)`,
    `응답시간: 최소 ${s.min_duration_ms ?? '-'}ms · 평균 ${s.avg_duration_ms ?? '-'}ms · P95 ${s.p95_duration_ms ?? '-'}ms · 최대 ${s.max_duration_ms ?? '-'}ms`,
   ];
   if (sb) {
    lines.push(
     `HTTP 분포: 2xx ${sb.ok_2xx ?? 0}건 · 3xx ${sb.redirect_3xx ?? 0}건 · 4xx ${sb.client_4xx ?? 0}건 · 5xx ${sb.server_5xx ?? 0}건 · 연결실패 ${sb.network_err ?? 0}건`
    );
   }
   if (Array.isArray(s.top_errors) && s.top_errors.length) {
    lines.push(
     `주요 오류 코드: ${s.top_errors.map(e => `${e.code}(${e.count}건)`).join(', ')}`
    );
   }
   if (s.by_route && Object.keys(s.by_route).length) {
    lines.push('라우트별 요약:');
    for (const [rt, st] of Object.entries(s.by_route)) {
     const maxTail = st.max_duration_ms != null ? `, 최대 ${st.max_duration_ms}ms` : '';
     const slowTail = st.slow > 0 ? `, 지연 ${st.slow}건` : '';
     lines.push(
      `  ${rt}: ${st.count}건 (오류 ${st.errors}건${slowTail}, 평균 ${st.avg_duration_ms ?? '-'}ms${maxTail})`
     );
    }
   }
   lines.push('');
   const rows = Array.isArray(d.records) ? d.records : [];
   if (!rows.length) {
    lines.push('조건에 일치하는 서버 요청 로그가 없습니다.');
   } else {
    for (const row of rows) {
     const tag = row.level === 'error' ? '오류' : row.level === 'warning' ? '주의' : '정상';
     const target = [row.route, row.action].filter(Boolean).join(' · ');
     const count = row.count > 1 ? ` x${row.count}회` : '';
     const timing =
      row.duration_ms != null
       ? row.count > 1 && row.min_duration_ms != null && row.max_duration_ms != null
        ? ` ${row.duration_ms}ms(${row.min_duration_ms}~${row.max_duration_ms}ms)`
        : ` ${row.duration_ms}ms`
       : '';
     const meta = [row.auth_mode, row.client].filter(Boolean).join('/');
     const metaTag = meta ? ` (${meta})` : '';
     const err = row.error_code ? ` [${row.error_code}]` : '';
     const tr = row.trace ? ` trace=${row.trace.slice(0, 8)}` : '';
     lines.push(`[${row.at}] [${tag}] ${row.method} ${target} → HTTP ${row.status ?? '-'}${timing}${count}${metaTag}${err}${tr}`);
    }
   }
   return lines.join('\n');
  });
  return { exitCode: 0, data };
 }

 if (command === 'maintenance') {
  const mode = positionals[1] || 'status';
  const via = typeof flags.via === 'string' ? flags.via : null;
  if (!['status', 'on', 'off', 'auto'].includes(mode)) {
   throw new CliError('사용법: suho maintenance [status|on|off|auto] [--via=admin|operator]');
  }
  if (mode === 'status') {
   if (baseUrl === DEFAULT_URL) {
    const status = await publicStatus(fetcher);
    printOutput(status, { json: asJson, stdout }, s =>
     `[점검 상태] ${s.active ? '점검 모드 켜짐 (active=true)' : '정상 운영 중 (active=false)'}`
    );
    return { exitCode: 0, data: status };
   }
   const res = await fetcher(`${baseUrl}/api/maintenance`, {
    cache: 'no-store',
    signal: AbortSignal.timeout(10000),
   });
   if (!res.ok) throw new CliError(`점검 상태 조회 실패 (HTTP ${res.status})`);
   const status = await res.json();
   printOutput(status, { json: asJson, stdout }, s =>
    `[점검 상태] ${s.active ? '점검 모드 켜짐 (active=true)' : '정상 운영 중 (active=false)'}`
   );
   return { exitCode: 0, data: status };
  }

  const useAdmin = via === 'admin' || (!via && mode !== 'auto' && !env.VERCEL_TOKEN && Boolean(env.SUHO_ADMIN_PASSWORD || process.stdin.isTTY));
  if (useAdmin) {
   if (mode === 'auto') {
    throw new CliError('auto 모드는 운영자 환경변수 제어(--via=operator, VERCEL_TOKEN 필요) 전용입니다.');
   }
   const active = mode === 'on';
   const updated = await withAdminSession(
    { baseUrl, fetcher, env, promptPassword },
    call => call('pwa_admin_maintenance', { active })
   );
   printOutput(updated, { json: asJson, stdout }, u =>
    `[관리자 점검 설정 완료] ${u.active ? '점검 모드 켜짐' : '점검 모드 꺼짐'} (즉시 반영)`
   );
   return { exitCode: 0, data: updated };
  }

  const changed = await changeMode(mode, { token: env.VERCEL_TOKEN, fetcher });
  printOutput(changed, { json: asJson, stdout }, c =>
   `[운영자 점검 모드 배포 요청] mode=${c.mode} · deploymentId=${c.deploymentId}`
  );
  return { exitCode: 0, data: changed };
 }

 if (command === 'admin') {
  const sub = positionals[1] || 'status';
  const targetId = positionals[2];

  const data = await withAdminSession(
   { baseUrl, fetcher, env, promptPassword },
   async call => {
    if (sub === 'overview') {
     const [status, reports, requests, access] = await Promise.all([
      call('pwa_admin_status'),
      call('pwa_admin_reports'),
      call('pwa_admin_requests', { limit: 15 }),
      call('pwa_admin_access'),
     ]);
     return {
      status,
      openReports: (reports.reports || []).length,
      reports: (reports.reports || []).slice(0, 5),
      requestSummary: requests.summary || {},
      recentAccessCount: (access.records || []).length,
      recentAccess: (access.records || []).slice(0, 5),
     };
    }
    if (sub === 'status') return call('pwa_admin_status');
    if (sub === 'access') return call('pwa_admin_access');
    if (sub === 'posts') return call('pwa_admin_posts');
    if (sub === 'reports') return call('pwa_admin_reports');
    if (sub === 'pin' || sub === 'unpin') {
     if (!targetId) throw new CliError('게시글 ID를 입력해 주세요. (예: suho admin pin <postId>)');
     return call('pwa_admin_pin', { id: targetId, enabled: sub === 'pin' });
    }
    if (sub === 'hide' || sub === 'unhide') {
     if (!targetId) throw new CliError('게시글 ID를 입력해 주세요. (예: suho admin hide <postId>)');
     return call('pwa_admin_hide', { id: targetId, enabled: sub === 'hide' });
    }
    if (sub === 'resolve') {
     if (!targetId) throw new CliError('신고 key를 입력해 주세요. (예: suho admin resolve <reportKey>)');
     return call('pwa_admin_resolve', { key: targetId });
    }
    throw new CliError(
     '지원하지 않는 admin 하위 명령입니다. (overview|status|access|posts|reports|pin|unpin|hide|unhide|resolve)'
    );
   }
  );

  printOutput(data, { json: asJson, stdout }, d => {
   if (sub === 'overview') {
    const st = d.status || {};
    const rs = d.requestSummary || {};
    const lines = [
     `[PWA 관리자 통합 대시보드] 운영: ${st.active ? '점검 중' : '정상'} · 저장소: ${st.storageBackend || 'blob'} (${st.source || 'default'})`,
     `- 미처리 신고: ${d.openReports}건`,
     `- 서버 요청 요약: 누적 ${rs.total ?? 0}건 · 오류 ${rs.errors ?? 0}건 · 지연 ${rs.slow_requests ?? 0}건 · 평균 ${rs.avg_duration_ms ?? '-'}ms`,
     `- 최근 접속 기록: ${d.recentAccessCount}건 조회됨`,
    ];
    for (const r of d.recentAccess || []) {
     lines.push(`  · [${r.at}] UID ${r.user_id} (${r.name || '이름 미확인'}) · ${r.kind}`);
    }
    return lines.join('\n');
   }
   if (sub === 'status') {
    return `[PWA 관리 상태] 운영: ${d.active ? '점검 중' : '정상'} · 저장소: ${d.storageBackend || 'blob'} · 제어 기준: ${d.source || 'default'}`;
   }
   if (sub === 'access') {
    const rows = (d.records || []).slice(0, Number(flags.limit) || 20);
    return [
     `[최근 접속 기록] 표시 ${rows.length}건`,
     ...rows.map(
      r => `- [${r.at}] UID ${r.user_id} (${r.name || '이름 미확인'}) · ${r.kind} · ${r.client || r.platform || 'unknown'}`
     ),
    ].join('\n');
   }
   if (sub === 'posts') {
    const rows = (d.posts || []).slice(0, Number(flags.limit) || 20);
    return [
     `[커뮤니티 게시글] 표시 ${rows.length}건`,
     ...rows.map(
      p => `- ${p.id} | ${p.author}: ${p.title}${p.pinned ? ' [공지]' : ''}${p.hidden ? ' [숨김]' : ''}${p.hasImage ? ' [사진]' : ''}${p.updatedAt ? ' [수정됨]' : ''}`
     ),
    ].join('\n');
   }
   if (sub === 'reports') {
    const rows = d.reports || [];
    return [
     `[신고 목록] ${rows.length}건`,
     ...rows.map(r => `- key=${r.key} | post=${r.postId} | 신고자=${r.reporter} | 사유=${r.reason}`),
    ].join('\n');
   }
   return `[관리 작업 완료] ${sub} (${targetId})`;
  });
  return { exitCode: 0, data };
 }

 if (command === 'storage') {
  const sub = positionals[1] || 'status';
  if (sub === 'status') {
   const status = inspectStorageEnv(env);
   printOutput(status, { json: asJson, stdout }, s => [
    `[스토리지 설정 상태] 활성 백엔드: ${s.resolvedBackend} (모드: ${s.configuredMode})`,
    `- Supabase URL 설정됨: ${s.supabaseUrlConfigured ? '예' : '아니오'}`,
    `- Supabase Service Key 설정됨: ${s.supabaseServiceKeyConfigured ? '예' : '아니오'} (테이블: ${s.table})`,
    `- Vercel Blob Token 설정됨: ${s.vercelBlobTokenConfigured ? '예' : '아니오'}`,
   ].join('\n'));
   return { exitCode: 0, data: status };
  }
  if (sub === 'migrate') {
   const rawMigrateArgs = argv.slice(2).filter(a => a !== '--json');
   const options = parseMigrateArgs(rawMigrateArgs);
   if (!env.BLOB_READ_WRITE_TOKEN?.trim()) {
    throw new CliError('BLOB_READ_WRITE_TOKEN 환경변수가 필요합니다.');
   }
   const vercelBlob = deps.blobSource || require('@vercel/blob');
   const target = options.dryRun
    ? null
    : deps.supabaseTarget ||
      createSupabaseBlob({
       url: env.SUPABASE_URL,
       serviceKey: env.SUPABASE_SERVICE_ROLE_KEY,
       table: env.SUPABASE_KV_TABLE?.trim() || 'suho_kv',
      });
   const result = await migrateStorage({
    source: vercelBlob,
    target,
    prefixes: options.prefixes,
    dryRun: options.dryRun,
    overwriteSettings: options.overwriteSettings,
   });
   printOutput(result, { json: asJson, stdout }, r =>
    `[스토리지 마이그레이션 · ${r.mode}] 스캔 ${r.scanned}건 · 복사 ${r.copied}건 · 기존 유지 ${r.skippedExisting}건`
   );
   return { exitCode: 0, data: result };
  }
  throw new CliError('사용법: suho storage <status|migrate> [옵션]');
 }

 throw new CliError(`알 수 없는 명령입니다: ${command}\n도움말을 보려면 'suho --help'를 실행하세요.`);
}

if (require.main === module) {
 runCli(process.argv.slice(2))
  .then(result => {
   if (result?.exitCode) process.exitCode = result.exitCode;
  })
  .catch(error => {
   console.error(error?.message || 'CLI 실행 중 오류가 발생했습니다.');
   process.exitCode = error instanceof CliError ? error.exitCode : 1;
  });
}

module.exports = {
 runCli,
 runHealth,
 withAdminSession,
 inspectStorageEnv,
 parseCliArgs,
 validateBaseUrl,
 CliError,
};
