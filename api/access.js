const vercelBlob=require('@vercel/blob');
const {createStorage}=require('../server/storage.cjs');
const {createAccess,AccessError}=require('../server/access.cjs');
const {defaultRequestLog}=require('../server/request_log.cjs');
const blob=createStorage({blob:vercelBlob});
const access=createAccess({blob,adminIds:(process.env.COMMUNITY_ADMIN_IDS||'').split(',').map(Number).filter(n=>Number.isSafeInteger(n)&&n>0)});
module.exports=async(req,res)=>{
 const started=Date.now();
 res.setHeader('Cache-Control','private, no-store');res.setHeader('X-Content-Type-Options','nosniff');
 const origin=req.headers.origin;
 if(origin&&!['https://suho-angel.vercel.app','http://127.0.0.1:8765'].includes(origin)){
  defaultRequestLog.record({method:req.method,route:'/api/access',status:403,durationMs:Date.now()-started,errorCode:'ACC-403'});
  return res.status(403).json({message:'허용되지 않은 주소입니다.',error_code:'ACC-403'});
 }
 if(origin){res.setHeader('Access-Control-Allow-Origin',origin);res.setHeader('Vary','Origin');}
 res.setHeader('Access-Control-Allow-Headers','Content-Type, Authorization, X-Community-Session');res.setHeader('Access-Control-Allow-Methods','POST, OPTIONS');
 if(req.method==='OPTIONS')return res.status(204).end();
 if(req.method!=='POST'){
  defaultRequestLog.record({method:req.method,route:'/api/access',status:405,durationMs:Date.now()-started,errorCode:'METHOD_NOT_ALLOWED'});
  return res.status(405).end();
 }
 let action=null,trace=null;
 try {
  const body=typeof req.body==='string'?JSON.parse(req.body):req.body;
  action=body&&typeof body.action==='string'?body.action:null;
  trace=body&&typeof body.trace==='string'?body.trace:null;
  const result=await access.handle(body,req.headers);
  defaultRequestLog.record({method:'POST',route:'/api/access',action,status:result.status,durationMs:Date.now()-started,errorCode:result.data?.access_recorded===false?result.data?.error_code:null,trace});
  return res.status(result.status).json(result.data);
 }
 catch(error){
  const known=error instanceof AccessError;
  const code=known?error.code:error instanceof SyntaxError?'ACC-003':'ACC-202';
  const status=known?error.status:error instanceof SyntaxError?400:503;
  defaultRequestLog.record({method:'POST',route:'/api/access',action,status,durationMs:Date.now()-started,errorCode:code,trace});
  console.warn(JSON.stringify({event:'access_error',error_id:code}));
  return res.status(status).json({message:known?error.message:'접속 기록을 처리하지 못했습니다.',error_code:code});
 }
};
