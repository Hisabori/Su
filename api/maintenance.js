const vercelBlob=require('@vercel/blob');
const {createStorage}=require('../server/storage.cjs');
const {createMaintenance}=require('../server/maintenance.cjs');
const {defaultRequestLog}=require('../server/request_log.cjs');
const maintenance=createMaintenance({blob:createStorage({blob:vercelBlob})});
// Public availability flag only; never expose environment values or user data.
module.exports = async (req, res) => {
  const started = Date.now();
  res.setHeader('Cache-Control', 'private, no-store');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  if (req.method !== 'GET') {
    res.setHeader('Allow', 'GET');
    defaultRequestLog.record({method: req.method, route: '/api/maintenance', status: 405, durationMs: Date.now() - started, errorCode: 'METHOD_NOT_ALLOWED'});
    return res.status(405).end();
  }
  try {
    const state = await maintenance.get();
    defaultRequestLog.record({method: 'GET', route: '/api/maintenance', status: 200, durationMs: Date.now() - started});
    return res.status(200).json({active: state.active});
  } catch (_) {
    defaultRequestLog.record({method: 'GET', route: '/api/maintenance', status: 200, durationMs: Date.now() - started, errorCode: 'STORAGE_FALLBACK', level: 'warning'});
    console.warn(JSON.stringify({event: 'maintenance_storage_unavailable'}));
    return res.status(200).json({active: process.env.SITE_MAINTENANCE === 'true'});
  }
};
