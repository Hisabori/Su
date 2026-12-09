const PATH='pwa/settings/maintenance.json';
function createMaintenance({blob,enabled=()=>process.env.SITE_MAINTENANCE==='true',now=Date.now}){
 async function get(){
  const result=await blob.get(PATH,{access:'private',useCache:false});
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
