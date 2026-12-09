const PATH='pwa/settings/maintenance.json';
function createMaintenance({blob,enabled=()=>process.env.SITE_MAINTENANCE==='true',now=Date.now}){
 async function get(){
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
  const data={active,updatedAt:now(),changedBy:userId};
  await blob.put(PATH,JSON.stringify(data),{access:'private',contentType:'application/json',addRandomSuffix:false,allowOverwrite:true});
  return {active,source:'admin',updatedAt:data.updatedAt};
 }
 return {get,set};
}
module.exports={createMaintenance};
