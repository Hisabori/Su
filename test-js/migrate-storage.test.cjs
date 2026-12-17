const { test } = require('node:test');
const assert = require('node:assert/strict');
const { migrateStorage, parseArgs } = require('../scripts/migrate-storage.cjs');
const { StorageError } = require('../server/storage.cjs');

function memoryStore(initial = {}) {
 const map = new Map(Object.entries(initial));
 let puts = 0, gets = 0;
 return {
  map,
  get stats() { return { puts, gets }; },
  async get(key) {
   gets++;
   return map.has(key)
    ? { statusCode: 200, stream: new Response(map.get(key)).body }
    : null;
  },
  async put(key, value, { allowOverwrite = false } = {}) {
   puts++;
   if (map.has(key) && !allowOverwrite) throw new StorageError('STORAGE_CONFLICT', 409);
   map.set(key, value);
   return { pathname: key };
  },
  async list({ prefix = '', limit = 500, cursor } = {}) {
   const keys = [...map.keys()].filter(k => k.startsWith(prefix)).sort();
   const start = cursor ? keys.findIndex(k => k > cursor) : 0;
   const slice = start < 0 ? [] : keys.slice(start, start + limit);
   const hasMore = start >= 0 && start + limit < keys.length;
   return {
    blobs: slice.map(pathname => ({ pathname })),
    hasMore,
    ...(hasMore ? { cursor: slice[slice.length - 1] } : {}),
   };
  },
 };
}

test('parseArgs defaults to dry-run, excludes transient sessions by default, and rejects bad prefixes', () => {
 const def = parseArgs([]);
 assert.equal(def.dryRun, true);
 assert.equal(def.prefixes.includes('community/sessions/'), false);
 const applied = parseArgs(['--apply', '--include-sessions', '--overwrite-settings']);
 assert.equal(applied.dryRun, false);
 assert.equal(applied.overwriteSettings, true);
 assert.equal(applied.prefixes.includes('community/sessions/'), true);
 assert.throws(() => parseArgs(['--prefix=../escape']));
 assert.throws(() => parseArgs(['--unknown']));
});

test('migrateStorage dry-run scans without reading payloads or writing to target', async () => {
 const source = memoryStore({
  'community/posts/001.json': '{"id":"1"}',
  'access/v1/001.json': '{"event_id":"e1"}',
  'community/sessions/s1.json': '{"secret":true}',
 });
 const target = memoryStore();
 const report = await migrateStorage({ source, target, dryRun: true });
 assert.equal(report.mode, 'dry-run');
 assert.equal(report.scanned, 2);
 assert.equal(report.copied, 0);
 assert.equal(source.stats.gets, 0);
 assert.equal(target.stats.puts, 0);
});

test('migrateStorage apply copies idempotently and skips existing immutable keys on resume', async () => {
 const source = memoryStore({
  'pwa/settings/maintenance.json': '{"active":true}',
  'community/posts/001.json': '{"id":"1"}',
  'community/posts/002.json': '{"id":"2"}',
  'collectors/v1/dev/001.json': '{"current":100}',
 });
 const target = memoryStore({
  'pwa/settings/maintenance.json': '{"active":false}',
  'community/posts/001.json': '{"id":"1-existing"}',
 });
 const first = await migrateStorage({ source, target, dryRun: false });
 assert.equal(first.scanned, 4);
 assert.equal(first.copied, 2);
 assert.equal(first.skippedExisting, 2);
 assert.equal(target.map.get('community/posts/001.json'), '{"id":"1-existing"}');
 assert.equal(target.map.get('pwa/settings/maintenance.json'), '{"active":false}');
 assert.equal(target.map.get('community/posts/002.json'), '{"id":"2"}');
 assert.equal(target.map.get('collectors/v1/dev/001.json'), '{"current":100}');

 const withOverwrite = await migrateStorage({
  source,
  target,
  dryRun: false,
  overwriteSettings: true,
 });
 assert.equal(withOverwrite.copied, 1);
 assert.equal(withOverwrite.skippedExisting, 3);
 assert.equal(target.map.get('pwa/settings/maintenance.json'), '{"active":true}');
});
