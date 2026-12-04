// Read-only TAGO check against public sample coordinates. Never logs keys/URLs/bodies.
const {createBus,BusError}=require('../server/bus.cjs');
const markers=['SERVICE_KEY_IS_NOT_REGISTERED','SERVICE_ACCESS_DENIED','UNREGISTERED_IP','DEADLINE_HAS_EXPIRED','LIMITED_NUMBER_OF_SERVICE_REQUESTS'];
async function main(){
 const results=[];
 let query={mode:'arrivals',cityCode:'25',nodeId:'DJB8001793'};
 for(const request of [{mode:'stops',lat:'36.35',lon:'127.38'},null]){
  const parameters=request||query;
  const result={service:parameters.mode,httpStatus:null,providerCode:null};
  const fetcher=async(...args)=>{
   const response=await fetch(...args);
   result.httpStatus=response.status;
   const text=await response.clone().text();
   result.providerCode=markers.find(marker=>text.includes(marker))||null;
   return response;
  };
  try{
   const data=await createBus({fetcher}).get(parameters);
   result.ok=true;result.count=data.items.length;
   if(parameters.mode==='stops'&&data.items.length){
    query={mode:'arrivals',cityCode:data.items[0].cityCode,nodeId:data.items[0].nodeId};
   }
  }catch(error){result.ok=false;result.code=error instanceof BusError?error.code:'BUS-UPSTREAM';}
  results.push(result);
 }
 console.log(JSON.stringify({checkedAt:new Date().toISOString(),keySource:process.env.TAGO_SERVICE_KEY?.trim()?'TAGO_SERVICE_KEY':process.env.KMA_SERVICE_KEY?.trim()?'KMA_SERVICE_KEY':'not_configured',results},null,2));
 if(results.some(result=>!result.ok))process.exitCode=1;
}
main().catch(()=>{console.error('Public bus API check failed');process.exitCode=1;});
