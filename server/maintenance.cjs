const PATH='pwa/settings/maintenance.json';
function createMaintenance({blob,enabled=()=>process.env.SITE_MAINTENANCE==='true',mode=()=>process.env.SITE_MAINTENANCE_MODE,now=Date.now}){
 async function get(){
  const forced=mode();
  if(forced==='on'||forced==='off')return {active:forced==='on',source:'operator'};
  const controller=new AbortController();
  let timer;
  const deadline=new Promise((_,reject)=>{timer=setTimeout(()=>{controller.abort();reject(Error('Maintenance storage timeout'));},1500);});
  let result;
  try { result=await Promise.race([blob.get(PATH,{access:'private',useCache:false,abortSignal:controller.signal}),deadline]); }
  finally {clearTimeout(timer);}

  if(!result||result.statusCode===404)return {active:enabled(),source:'environment'};
  if(result.statusCode!==200)throw Error('Maintenance storage unavailable');
  const data=JSON.parse(await new Response(result.stream).text());
  if(typeof data.active!=='boolean')throw Error('Invalid maintenance setting');
  return {active:data.active,source:'admin',updatedAt:data.updatedAt};
 }
 async function set(active,userId){
  if(typeof active!=='boolean')throw Error('Invalid maintenance flag');
  const forced=mode();
  if(forced==='on'||forced==='off'){
   const error=Error('CLI/API 운영 설정이 적용 중입니다. SITE_MAINTENANCE_MODE를 auto로 변경한 뒤 관리 화면에서 조정해 주세요.');
   error.code='MAINTENANCE_OPERATOR_OVERRIDE';throw error;
  }
  const data={active,updatedAt:now(),changedBy:userId};
  await blob.put(PATH,JSON.stringify(data),{access:'private',contentType:'application/json',addRandomSuffix:false,allowOverwrite:true});
  return {active,source:'admin',updatedAt:data.updatedAt};
 }
 return {get,set};
}
module.exports={createMaintenance};
