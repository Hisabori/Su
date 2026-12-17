const vercelBlob=require('@vercel/blob');
const {createStorage}=require('../server/storage.cjs');
const {createMaintenance}=require('../server/maintenance.cjs');
const maintenance=createMaintenance({blob:createStorage({blob:vercelBlob})});
// Public availability flag only; never expose environment values or user data.
module.exports = async (req, res) => {
  res.setHeader('Cache-Control', 'private, no-store');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  if (req.method !== 'GET') {
    res.setHeader('Allow', 'GET');
    return res.status(405).end();
  }
  try { const state=await maintenance.get(); return res.status(200).json({active:state.active}); }
  catch (_) {
    console.warn(JSON.stringify({event:'maintenance_storage_unavailable'}));
    return res.status(200).json({active:process.env.SITE_MAINTENANCE==='true'});
  }
};
