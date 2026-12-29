const {createHash, randomBytes}=require('node:crypto');
const {createMaintenance}=require('./maintenance.cjs');
const {createCollector}=require('./collector.cjs');
const {createAccess}=require('./access.cjs');
const {createFeatures,validateImage}=require('./community_features.cjs');
const {createRequestLog}=require('./request_log.cjs');
const UPSTREAM='https://api-suho1004.innaim.com';
const sha=value=>createHash('sha256').update(value).digest('hex');
class CommunityError extends Error {constructor(status,message,errorCode){super(message);this.status=status;this.errorCode=errorCode;}}
const fail=(status,message,errorCode)=>{throw new CommunityError(status,message,errorCode);};
const authorFor=data=>{
 const userId=Number(data.user_id);
 if(!Number.isSafeInteger(userId)||userId<=0)fail(502,'로그인 사용자 정보를 확인하지 못했습니다.');
 // Only the authenticated server result determines the identity. Never use a username suffix.
 const name=typeof data.name==='string'?data.name.trim().slice(0,60):'';
 return {userId,name:name||`사용자 ${userId}`};
};
const publicPost=(post,userId)=>({id:post.id,title:post.title,body:post.body,author:post.author,
 updatedAt:post.updatedAt??null,hasImage:!!post.image,createdAt:post.createdAt,mine:post.ownerId===userId});
function createCommunity({blob,fetcher=fetch,now=Date.now,adminIds=[],requestLog}){
 const logs=requestLog||createRequestLog({now});
 const inflightValidations=new Map();
 const adminServices=new Map();
 async function read(path){
  const result=await blob.get(path,{access:'private',useCache:false});
  if(!result||result.statusCode!==200)return null;
  return JSON.parse(await new Response(result.stream).text());
 }
 async function write(path,data){return blob.put(path,JSON.stringify(data),{access:'private',contentType:'application/json',addRandomSuffix:false,allowOverwrite:false});}
 async function upstream(path,body,token,packet=true,silentOk=false){
  const started=now(),route='upstream/'+(path.split('/').filter(Boolean).pop()||'api');
  let response;
  try {response=await fetcher(UPSTREAM+path,{method:'PUT',headers:{'Content-Type':'application/json; charset=utf-8','Accept':'application/json',...(token?{Authorization:`Bearer ${token}`}:{})},body:JSON.stringify({... (packet?{packetid:`${path.split('/').pop()}_${now()}`} : {}), ...body}),signal:AbortSignal.timeout(20000)});}
  catch {logs.record({method:'PUT',route,status:null,durationMs:now()-started,errorCode:'UPSTREAM_UNREACHABLE',level:'error'});fail(502,'로그인 서버에 연결하지 못했습니다. 다시 시도해 주세요.');}
  let data;
  try{data=await response.json();if(typeof data==='string')data=JSON.parse(data);}catch{logs.record({method:'PUT',route,status:response.status,durationMs:now()-started,errorCode:'UPSTREAM_INVALID_BODY',level:'error'});fail(502,'로그인 서버 응답을 확인하지 못했습니다.');}
  if(!data||typeof data!=='object'||Array.isArray(data)){logs.record({method:'PUT',route,status:response.status,durationMs:now()-started,errorCode:'UPSTREAM_INVALID_BODY',level:'error'});fail(502,'로그인 서버 응답을 확인하지 못했습니다.');}
  const ret=Number(data.ret),ok=response.status>=200&&response.status<300&&(!Number.isFinite(ret)||ret===0||ret===1);
  if(!(silentOk&&ok))logs.record({method:'PUT',route,action:Number.isFinite(ret)?`ret_${ret}`:null,status:response.status,durationMs:now()-started,level:response.status>=500?'error':ok?'info':'warning'});
  return {status:response.status,data};
 }
 async function login(body,headers){
  if(typeof body.username!=='string'||body.username.length>100||!body.username.trim()||!/^([a-f0-9]{64})$/.test(body.password||''))fail(400,'로그인 정보를 확인해 주세요.');
  const result=await upstream('/api/user/login',{username:body.username.trim(),password:body.password});
  if(result.status<200||result.status>=300||Number(result.data.ret)!==1)return result;
  const {userId,name}=authorFor(result.data), token=result.data.access_token??result.data.jwt_access_token;
  if(typeof token!=='string'||!token)fail(502,'로그인 응답을 확인하지 못했습니다.');
  const accessResult=await access.recordLogin({userId,name},{platform:body.client,agent:headers['user-agent'],trace:/^[a-f0-9]{32}$/.test(body.trace||'')?body.trace:null});
  // Community provisioning cannot turn a successful work login into a failed login.
  try {
   const secret=randomBytes(32).toString('hex');
   const partner=result.data.company_device_name==null?'':String(result.data.company_device_name).trim(),kiosk=result.data.kiosk_id==null?'':String(result.data.kiosk_id).trim();
   await write(`community/sessions/${sha(secret)}.json`,{userId,name,partner,kiosk,pwaAdmin:body.username.trim()==='cesco31',tokenHash:sha(token),expiresAt:now()+12*60*60*1000});
   return {status:result.status,data:{...result.data,community_session:secret,pwa_admin:body.username.trim()==='cesco31',device_history_enabled:!!(partner&&kiosk),access_recorded:accessResult.access_recorded,access_error_code:accessResult.error_code}};
  }catch{return {status:result.status,data:{...result.data,community_session_error_code:'SESSION_STORAGE_UNAVAILABLE',access_recorded:accessResult.access_recorded,access_error_code:accessResult.error_code}};}
 }
 async function authenticate(headers,{collectorOnly=false,silentOk=false}={}){
  const match=/^Bearer (\S+)$/.exec(headers.authorization||'');
  const secret=headers['x-community-session'];
  if(!match||typeof secret!=='string'||!/^[a-f0-9]{64}$/.test(secret))fail(401,'커뮤니티를 이용하려면 다시 로그인해 주세요.');
  const path=`community/sessions/${sha(secret)}.json`,session=await read(path);
  if(!session)fail(401,'서버 기기 연결 정보가 없습니다. 근무를 마친 뒤 다시 로그인해 주세요.',collectorOnly?'DVC-001':undefined);
  if(session.tokenHash!==sha(match[1]))fail(401,'로그인 계정의 연결 정보가 일치하지 않습니다. 근무를 마친 뒤 다시 로그인해 주세요.',collectorOnly?'DVC-004':undefined);
  if(!collectorOnly&&session.expiresAt<=now())fail(401,'커뮤니티 로그인이 만료되었습니다. 다시 로그인해 주세요.');
  const vKey=`${session.tokenHash}:${silentOk?1:0}`;
  let pending=inflightValidations.get(vKey);
  if(!pending){
   pending=upstream('/api/user/validate_token',{token:match[1]},match[1],true,silentOk).finally(()=>inflightValidations.delete(vKey));
   inflightValidations.set(vKey,pending);
  }
  const verified=await pending;
  if(verified.status!==200||Number(verified.data.ret)!==1)fail(401,'서버 로그인이 만료되었거나 해제되었습니다. 근무를 마친 뒤 다시 로그인해 주세요.',collectorOnly?'DVC-005':undefined);
  return {...session,path};
 }
 function postPath(id){
  if(typeof id!=='string'||!/^\d{13}-[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/.test(id))fail(400,'글 번호를 확인해 주세요.');
  return `community/posts/${String(9999999999999-Number(id.slice(0,13))).padStart(13,'0')}-${id.slice(14)}.json`;
 }
 const maintenance=createMaintenance({blob,now});
 const access=createAccess({blob,fetcher,now,adminIds});
 const collector=createCollector({blob,read,write,upstream,fail,now});
 const features=createFeatures({blob,read,write,postPath,publicPost,fail,now,adminIds});
 async function coreHandle(body,headers={}){
  if(!body||typeof body!=='object'||Array.isArray(body)||Buffer.byteLength(JSON.stringify(body))>(body.action==='create'?750000:16384))fail(400,'요청 내용을 확인해 주세요.');
  if(body.action==='login')return login(body,headers);
  let session;
  try {session=await authenticate(headers,{collectorOnly:['device_history','device_sample'].includes(body.action),silentOk:body.action==='pwa_admin_requests'});}catch(error){
   if(['device_history','device_sample'].includes(body.action)){
    if(error instanceof CommunityError)error.errorCode=error.errorCode||(error.status>=500?'DVC-104':'DVC-001');
    else throw new CommunityError(503,'서버 기기 세션을 확인하지 못했습니다.','DVC-001');
   }
   throw error;
  }
  if(typeof body.action==='string'&&body.action.startsWith('pwa_admin_')){
   if(session.pwaAdmin!==true)fail(403,'PWA 관리 권한이 없습니다. cesco31 계정으로 다시 로그인해 주세요.');
   if(body.action==='pwa_admin_status')return {status:200,data:{...await maintenance.get(),storageBackend:blob.backend||'blob'}};
   if(body.action==='pwa_admin_requests'){
    const limit=body.limit==null?100:Number(body.limit);
    if(!Number.isInteger(limit)||limit<1||limit>200)fail(400,'조회 개수를 확인해 주세요.');
    return {
     status:200,
     data:{
      records:logs.list({
       limit,
       level:body.level,
       route:body.route,
       action:body.filterAction,
       errorCode:body.errorCode,
       slowOnly:body.slowOnly===true,
       trace:body.filterTrace,
      }),
      summary:logs.summary(),
     },
    };
   }
   if(body.action==='pwa_admin_maintenance'){
    if(typeof body.active!=='boolean')fail(400,'점검 상태를 확인해 주세요.');
    try{return {status:200,data:await maintenance.set(body.active,session.userId)};}
    catch(error){if(error.code==='MAINTENANCE_OPERATOR_OVERRIDE')fail(409,error.message);throw error;}
   }
   let scoped=adminServices.get(session.userId);
   if(!scoped){
    if(adminServices.size>=16)adminServices.delete(adminServices.keys().next().value);
    scoped={
     access:createAccess({blob,fetcher,now,adminIds:[session.userId]}),
     moderation:createFeatures({blob,read,write,postPath,publicPost,fail,now,adminIds:[session.userId]}),
    };
    adminServices.set(session.userId,scoped);
   }
   if(body.action==='pwa_admin_access')return scoped.access.handle({action:'list',cursor:body.cursor},headers);
   const moderation=scoped.moderation;
   if(body.action==='pwa_admin_posts'){
    if(body.cursor!=null&&(typeof body.cursor!=='string'||body.cursor.length>2048))fail(400,'목록 위치를 확인해 주세요.');
    const page=await blob.list({prefix:'community/posts/',limit:20,...(body.cursor?{cursor:body.cursor}:{})});
    const values=[];
    for(let i=0;i<page.blobs.length;i+=10)values.push(...await Promise.all(page.blobs.slice(i,i+10).map(item=>read(item.pathname))));
    const posts=values.filter(Boolean);
    const decorated=await moderation.buildAdminPosts(posts,session);
    return {status:200,data:{posts:decorated,cursor:page.hasMore?page.cursor:null}};
   }
   const actions={pwa_admin_reports:'reports',pwa_admin_resolve:'report_resolve',pwa_admin_hide:'hide',pwa_admin_pin:'pin'};
   if(actions[body.action])return moderation.handle({...body,action:actions[body.action]},session);
   fail(400,'지원하지 않는 관리 요청입니다.');
  }
  const trace=/^[a-f0-9]{32}$/.test(headers['x-diagnostic-trace']||'')?headers['x-diagnostic-trace']:null;
  const deviceReply=await collector(body,{...session,trace},(headers.authorization||'').slice(7));if(deviceReply)return deviceReply;
  const feature=await features.handle(body,session);if(feature)return feature;
  if(body.action==='list'){
   if(body.cursor!=null&&(typeof body.cursor!=='string'||body.cursor.length>2048))fail(400,'목록 위치를 확인해 주세요.');
   const result=await blob.list({prefix:'community/posts/',limit:20,...(body.cursor?{cursor:body.cursor}:{})});
   const values=[];
   for(let i=0;i<result.blobs.length;i+=10)values.push(...await Promise.all(result.blobs.slice(i,i+10).map(item=>read(item.pathname))));
   const posts=values.filter(Boolean).sort((a,b)=>b.createdAt-a.createdAt);
   const combined=await features.buildList(posts,session,{includeNotices:!body.cursor});
   return {status:200,data:{posts:combined,me:{name:session.name,isAdmin:features.admin(session)},cursor:result.hasMore?result.cursor:null}};
  }
  if(body.action==='create'){
   const path=postPath(body.id);
   if(typeof body.title!=='string'||!body.title.trim()||body.title.trim().length>80||typeof body.body!=='string'||!body.body.trim()||body.body.trim().length>2000)fail(400,'제목은 80자, 내용은 2,000자 이내로 입력해 주세요.');
   const validatedImage=validateImage(body.image,fail);
   const prior=await read(path);
   if(prior){if(prior.ownerId!==session.userId)fail(409,'글 번호가 중복되었습니다. 다시 시도해 주세요.');return {status:200,data:{post:publicPost(prior,session.userId)}};}
   if(Math.abs(now()-Number(body.id.slice(0,13)))>10*60*1000)fail(400,'기기 시간을 확인한 뒤 글쓰기를 다시 열어 주세요.');
   const post={id:body.id,title:body.title.trim(),body:body.body.trim(),author:session.name,ownerId:session.userId,createdAt:now(),image:validatedImage};
   try {await write(path,post);}catch(error){const existing=await read(path);if(!existing||existing.ownerId!==session.userId)throw error;return {status:200,data:{post:publicPost(existing,session.userId)}};}
   return {status:201,data:{post:publicPost(post,session.userId)}};
  }
  if(body.action==='delete'){
   const path=postPath(body.id),post=await read(path);
   if(!post)return {status:200,data:{deleted:true}};
   if(post.ownerId!==session.userId)fail(403,'내가 작성한 글만 삭제할 수 있습니다.');
   await blob.del(path);return {status:200,data:{deleted:true}};
  }
  if(body.action==='logout'){await blob.del(session.path);return {status:200,data:{loggedOut:true}};}
  fail(400,'지원하지 않는 요청입니다.');
 }
 return async function handle(body,headers={}){
  const started=now();
  const action=body&&typeof body==='object'&&!Array.isArray(body)&&typeof body.action==='string'&&/^[a-z0-9_]{1,48}$/.test(body.action)?body.action:null;
  const rawClient=body&&typeof body==='object'&&typeof body.client==='string'?body.client:null;
  const safeClient=['web','ios','android','desktop','cli'].includes(rawClient)?rawClient:null;
  const authMode=action==='login'?'public':action&&action.startsWith('pwa_admin_')?'admin':headers&&headers.authorization?'member':'anonymous';
  const rawTrace=(headers&&headers['x-diagnostic-trace'])||(body&&typeof body==='object'?body.trace:null)||'';
  const trace=/^[a-f0-9]{32}$/.test(rawTrace)?rawTrace:null;
  try{
   const reply=await coreHandle(body,headers);
   if(!(action==='pwa_admin_requests'&&reply.status===200)){
    const loginRejected=action==='login'&&Number(reply.data?.ret)!==1;
    const errorCode=reply.data?.community_session_error_code||(reply.status>=400?reply.data?.error_code:null)||(loginRejected&&Number.isInteger(Number(reply.data?.ret))?`LOGIN_RET_${Number(reply.data.ret)}`:null);
    logs.record({method:'POST',route:'/api/community',action,status:reply.status,durationMs:now()-started,errorCode,level:loginRejected?'warning':null,trace,client:safeClient,authMode});
   }
   return reply;
  }catch(error){
   const status=error instanceof CommunityError?error.status:503;
   const errorCode=error instanceof CommunityError&&error.errorCode?error.errorCode:`HTTP_${status}`;
   logs.record({method:'POST',route:'/api/community',action,status,durationMs:now()-started,errorCode,trace,client:safeClient,authMode});
   throw error;
  }
 };
}
module.exports={createCommunity,CommunityError,authorFor};
