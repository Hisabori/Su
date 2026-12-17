'use strict';

/**
 * Safe, resumable migration CLI from Vercel Blob to Supabase KV (`suho_kv`).
 * Defaults to dry-run unless `--apply` is explicitly passed.
 * Never logs credentials, URLs, session tokens, or record bodies.
 */
const { createSupabaseBlob, StorageError } = require('../server/storage.cjs');

const DEFAULT_PREFIXES = [
 'pwa/settings/',
 'community/posts/',
 'community/pins/',
 'community/hidden/',
 'community/reports/',
 'community/revisions/',
 'community/activity/',
 'collectors/v1/',
 'access/v1/',
];

function parseArgs(argv) {
 let apply = false;
 let includeSessions = false;
 let overwriteSettings = false;
 const prefixes = [];
 for (const arg of argv) {
  if (arg === '--apply') apply = true;
  else if (arg === '--dry-run') apply = false;
  else if (arg === '--include-sessions') includeSessions = true;
  else if (arg === '--overwrite-settings') overwriteSettings = true;
  else if (arg.startsWith('--prefix=')) {
   const value = arg.slice('--prefix='.length).trim();
   if (!value || !/^[A-Za-z0-9/_.-]+$/.test(value) || value.includes('..')) {
    throw new Error('Invalid --prefix value.');
   }
   prefixes.push(value);
  } else {
   throw new Error(
    'Usage: node scripts/migrate-storage.cjs [--dry-run|--apply] [--prefix=<path>] [--include-sessions] [--overwrite-settings]'
   );
  }
 }
 const resolvedPrefixes = prefixes.length
  ? prefixes
  : [...DEFAULT_PREFIXES, ...(includeSessions ? ['community/sessions/'] : [])];
 return {
  dryRun: !apply,
  includeSessions,
  overwriteSettings,
  prefixes: resolvedPrefixes,
 };
}

async function readText(source, pathname) {
 const result = await source.get(pathname, { access: 'private', useCache: false });
 if (!result || result.statusCode !== 200) return null;
 return new Response(result.stream).text();
}

async function migrateStorage({
 source,
 target,
 prefixes = DEFAULT_PREFIXES,
 dryRun = true,
 overwriteSettings = false,
 batchSize = 5,
} = {}) {
 if (!source || typeof source.list !== 'function' || typeof source.get !== 'function') {
  throw new Error('Source storage with list/get is required.');
 }
 if (!dryRun && (!target || typeof target.put !== 'function')) {
  throw new Error('Target storage with put is required for --apply.');
 }
 const summary = {
  mode: dryRun ? 'dry-run' : 'apply',
  prefixes,
  scanned: 0,
  copied: 0,
  skippedExisting: 0,
  missingOnRead: 0,
 };

 for (const prefix of prefixes) {
  let cursor;
  do {
   const page = await source.list({
    prefix,
    limit: 500,
    ...(cursor ? { cursor } : {}),
   });
   const items = Array.isArray(page?.blobs) ? page.blobs : [];
   summary.scanned += items.length;
   if (!dryRun && items.length) {
    for (let i = 0; i < items.length; i += batchSize) {
     const chunk = items.slice(i, i + batchSize);
     await Promise.all(
      chunk.map(async item => {
       const pathname = item.pathname;
       const text = await readText(source, pathname);
       if (text == null) {
        summary.missingOnRead++;
        return;
       }
       const allowOverwrite =
        overwriteSettings && pathname.startsWith('pwa/settings/');
       try {
        await target.put(pathname, text, {
         access: 'private',
         contentType: 'application/json',
         addRandomSuffix: false,
         allowOverwrite,
        });
        summary.copied++;
       } catch (error) {
        const isConflict =
         (error instanceof StorageError && error.status === 409) ||
         error?.code === 'STORAGE_CONFLICT' ||
         error?.status === 409;
        if (isConflict) {
         summary.skippedExisting++;
         return;
        }
        throw new Error(`Migration write failed (${error?.code || 'STORAGE_WRITE_FAILED'}).`);
       }
      })
     );
    }
   }
   cursor = page?.hasMore ? page.cursor : null;
  } while (cursor);
 }
 return summary;
}

async function main() {
 const options = parseArgs(process.argv.slice(2));
 if (!process.env.BLOB_READ_WRITE_TOKEN?.trim()) {
  throw new Error('BLOB_READ_WRITE_TOKEN is required to read from Vercel Blob.');
 }
 const vercelBlob = require('@vercel/blob');
 const target = options.dryRun
  ? null
  : createSupabaseBlob({
     url: process.env.SUPABASE_URL,
     serviceKey: process.env.SUPABASE_SERVICE_ROLE_KEY,
     table: process.env.SUPABASE_KV_TABLE?.trim() || 'suho_kv',
    });
 const result = await migrateStorage({
  source: vercelBlob,
  target,
  prefixes: options.prefixes,
  dryRun: options.dryRun,
  overwriteSettings: options.overwriteSettings,
 });
 console.log(JSON.stringify({ finishedAt: new Date().toISOString(), ...result }, null, 2));
}

if (require.main === module) {
 main().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
 });
}

module.exports = { migrateStorage, parseArgs, DEFAULT_PREFIXES };
