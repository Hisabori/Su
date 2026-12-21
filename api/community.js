const vercelBlob=require('@vercel/blob');
const {createStorage}=require('../server/storage.cjs');
const {createCommunity,CommunityError}=require('../server/community.cjs');
const {defaultRequestLog}=require('../server/request_log.cjs');
const blob=createStorage({blob:vercelBlob});
const handler=createCommunity({blob,requestLog:defaultRequestLog,adminIds:(process.env.COMMUNITY_ADMIN_IDS||'').split(',').map(Number).filter(n=>Number.isSafeInteger(n)&&n>0)});
module.exports=async(req,res)=>{
 const started=Date.now();
 res.setHeader('Cache-Control','private, no-store');
 res.setHeader('X-Content-Type-Options','nosniff');
 const origin=req.headers.origin;
 const allowed=['https://suho-angel.vercel.app','http://127.0.0.1:8765'];
 if(origin&&!allowed.includes(origin)){
  defaultRequestLog.record({method:req.method,route:'/api/community',status:403,durationMs:Date.now()-started,errorCode:'ORIGIN_DENIED'});
  return res.status(403).json({message:'이 주소에서는 요청할 수 없습니다.'});
 }
 if(origin){res.setHeader('Access-Control-Allow-Origin',origin);res.setHeader('Vary','Origin');}
 res.setHeader('Access-Control-Allow-Methods','POST, OPTIONS');
 res.setHeader('Access-Control-Allow-Headers','Content-Type, Authorization, X-Community-Session, X-Diagnostic-Trace');
 if(req.method==='OPTIONS')return res.status(204).end();
 if(req.method!=='POST'){
  res.setHeader('Allow','POST, OPTIONS');
  defaultRequestLog.record({method:req.method,route:'/api/community',status:405,durationMs:Date.now()-started,errorCode:'METHOD_NOT_ALLOWED'});
  return res.status(405).json({message:'지원하지 않는 요청입니다.'});
 }
 try {
  const body=typeof req.body==='string'?JSON.parse(req.body):req.body;
  const reply=await handler(body,req.headers);
  return res.status(reply.status).json(reply.data);
 }catch(error){
  if(error instanceof SyntaxError){
   defaultRequestLog.record({method:'POST',route:'/api/community',status:400,durationMs:Date.now()-started,errorCode:'INVALID_JSON'});
  }
  if(error instanceof CommunityError&&/^DVC-\d{3}$/.test(error.errorCode||''))console.warn(JSON.stringify({event:'collector_error',source:'server',trace:/^[a-f0-9]{32}$/.test(req.headers['x-diagnostic-trace']||'')?req.headers['x-diagnostic-trace']:null,error_id:error.errorCode,stage:error.errorCode==='DVC-201'?'history_read':error.errorCode==='DVC-202'?'storage_write':error.errorCode==='DVC-001'?'authentication':'assignment_or_request'}));
  const status=error instanceof CommunityError?error.status:error instanceof SyntaxError?400:503;
  return res.status(status).json({message:error instanceof CommunityError?error.message:status===400?'요청 내용을 확인해 주세요.':'커뮤니티에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.',...(error instanceof CommunityError&&error.errorCode?{error_code:error.errorCode}:{})});
 }
};
