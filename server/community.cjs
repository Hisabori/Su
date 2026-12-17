const {createHash, randomBytes}=require('node:crypto');
const {createMaintenance}=require('./maintenance.cjs');
const {createCollector}=require('./collector.cjs');
const {createAccess}=require('./access.cjs');
const {createFeatures,validateImage}=require('./community_features.cjs');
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
function createCommunity({blob,fetcher=fetch,now=Date.now,adminIds=[]}){
 async function read(path){
  const result=await blob.get(path,{access:'private',useCache:false});
  if(!result||result.statusCode!==200)return null;
  return JSON.parse(await new Response(result.stream).text());
 }
 async function write(path,data){return blob.put(path,JSON.stringify(data),{access:'private',contentType:'application/json',addRandomSuffix:false,allowOverwrite:false});}
 async function upstream(path,body,token,packet=true){
  let response;
  try {response=await fetcher(UPSTREAM+path,{method:'PUT',headers:{'Content-Type':'application/json; charset=utf-8','Accept':'application/json',...(token?{Authorization:`Bearer ${token}`}:{})},body:JSON.stringify({... (packet?{packetid:`${path.split('/').pop()}_${now()}`} : {}), ...body}),signal:AbortSignal.timeout(20000)});}
  catch {fail(502,'로그인 서버에 연결하지 못했습니다. 다시 시도해 주세요.');}
  let data;
  try{data=await response.json();if(typeof data==='string')data=JSON.parse(data);}catch{fail(502,'로그인 서버 응답을 확인하지 못했습니다.');}
  if(!data||typeof data!=='object'||Array.isArray(data))fail(502,'로그인 서버 응답을 확인하지 못했습니다.');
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
 async function authenticate(headers,{collectorOnly=false}={}){
  const match=/^Bearer (\S+)$/.exec(headers.authorization||'');
  const secret=headers['x-community-session'];
  if(!match||typeof secret!=='string'||!/^[a-f0-9]{64}$/.test(secret))fail(401,'커뮤니티를 이용하려면 다시 로그인해 주세요.');
  const path=`community/sessions/${sha(secret)}.json`,session=await read(path);
  if(!session)fail(401,'서버 기기 연결 정보가 없습니다. 근무를 마친 뒤 다시 로그인해 주세요.',collectorOnly?'DVC-001':undefined);
  if(session.tokenHash!==sha(match[1]))fail(401,'로그인 계정의 연결 정보가 일치하지 않습니다. 근무를 마친 뒤 다시 로그인해 주세요.',collectorOnly?'DVC-004':undefined);
  if(!collectorOnly&&session.expiresAt<=now())fail(401,'커뮤니티 로그인이 만료되었습니다. 다시 로그인해 주세요.');
  const verified=await upstream('/api/user/validate_token',{token:match[1]},match[1]);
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
 return async function handle(body,headers={}){
  if(!body||typeof body!=='object'||Array.isArray(body)||Buffer.byteLength(JSON.stringify(body))>(body.action==='create'?750000:16384))fail(400,'요청 내용을 확인해 주세요.');
  if(body.action==='login')return login(body,headers);
  let session;
  try {session=await authenticate(headers,{collectorOnly:['device_history','device_sample'].includes(body.action)});}catch(error){
   if(['device_history','device_sample'].includes(body.action)){
    if(error instanceof CommunityError)error.errorCode=error.errorCode||(error.status>=500?'DVC-104':'DVC-001');
    else throw new CommunityError(503,'서버 기기 세션을 확인하지 못했습니다.','DVC-001');
   }
   throw error;
  }
  if(typeof body.action==='string'&&body.action.startsWith('pwa_admin_')){
   if(session.pwaAdmin!==true)fail(403,'PWA 관리 권한이 없습니다. cesco31 계정으로 다시 로그인해 주세요.');
   if(body.action==='pwa_admin_status')return {status:200,data:{...await maintenance.get(),storageBackend:blob.backend||'blob'}};
   if(body.action==='pwa_admin_maintenance'){
    if(typeof body.active!=='boolean')fail(400,'점검 상태를 확인해 주세요.');
    try{return {status:200,data:await maintenance.set(body.active,session.userId)};}
    catch(error){if(error.code==='MAINTENANCE_OPERATOR_OVERRIDE')fail(409,error.message);throw error;}
   }
   if(body.action==='pwa_admin_access')return createAccess({blob,fetcher,now,adminIds:[session.userId]}).handle({action:'list',cursor:body.cursor},headers);
   const moderation=createFeatures({blob,read,write,postPath,publicPost,fail,now,adminIds:[session.userId]});
   if(body.action==='pwa_admin_posts'){
    if(body.cursor!=null&&(typeof body.cursor!=='string'||body.cursor.length>2048))fail(400,'목록 위치를 확인해 주세요.');
    const page=await blob.list({prefix:'community/posts/',limit:20,...(body.cursor?{cursor:body.cursor}:{})});
    const values=[];
    for(let i=0;i<page.blobs.length;i+=10)values.push(...await Promise.all(page.blobs.slice(i,i+10).map(item=>read(item.pathname))));
    const posts=values.filter(Boolean);
    return {status:200,data:{posts:posts.map(p=>publicPost(p,session.userId)),cursor:page.hasMore?page.cursor:null}};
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
   const prior=await read(path);
   if(prior){if(prior.ownerId!==session.userId)fail(409,'글 번호가 중복되었습니다. 다시 시도해 주세요.');return {status:200,data:{post:publicPost(prior,session.userId)}};}
   if(Math.abs(now()-Number(body.id.slice(0,13)))>10*60*1000)fail(400,'기기 시간을 확인한 뒤 글쓰기를 다시 열어 주세요.');
   if(typeof body.title!=='string'||!body.title.trim()||body.title.trim().length>80||typeof body.body!=='string'||!body.body.trim()||body.body.trim().length>2000)fail(400,'제목은 80자, 내용은 2,000자 이내로 입력해 주세요.');
   const post={id:body.id,title:body.title.trim(),body:body.body.trim(),author:session.name,ownerId:session.userId,createdAt:now(),image:validateImage(body.image,fail)};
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
 };
}
module.exports={createCommunity,CommunityError,authorFor};
