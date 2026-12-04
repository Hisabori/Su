'use strict';
class BusError extends Error {
 constructor(code,status=503){super(code);this.code=code;this.status=status;}
}
function createBus({key=process.env.TAGO_SERVICE_KEY?.trim()||process.env.KMA_SERVICE_KEY?.trim(),fetcher=fetch,now=Date.now}={}){
 const cache=new Map(),pending=new Map();
 async function get(query){
  let path,params,ttl;
  if(query.mode==='stops'){
   const lat=Number(query.lat),lon=Number(query.lon);
   if(typeof query.lat!=='string'||typeof query.lon!=='string'||!query.lat.trim()||!query.lon.trim()||!Number.isFinite(lat)||!Number.isFinite(lon)||lat<33||lat>39||lon<124||lon>132)throw new BusError('BUS-LOCATION',400);
   path='BusSttnInfoInqireService/getCrdntPrxmtSttnList';params={gpsLati:lat.toFixed(5),gpsLong:lon.toFixed(5)};ttl=60000;
  }else if(query.mode==='arrivals'){
   if(typeof query.cityCode!=='string'||!/^\d{1,9}$/.test(query.cityCode)||typeof query.nodeId!=='string'||!/^[A-Za-z0-9_-]{1,60}$/.test(query.nodeId))throw new BusError('BUS-STOP',400);
   path='ArvlInfoInqireService/getSttnAcctoArvlPrearngeInfoList';params={cityCode:query.cityCode,nodeId:query.nodeId};ttl=15000;
  }else throw new BusError('BUS-REQUEST',400);
  if(!key?.trim())throw new BusError('BUS-NOT-CONFIGURED');
  const id=path+JSON.stringify(params),saved=cache.get(id);
  if(saved&&now()-saved.at>=0&&now()-saved.at<ttl)return saved.data;
  if(pending.has(id))return pending.get(id);
  if(pending.size>=16)throw new BusError('BUS-BUSY');
  const task=(async()=>{
   const u=new URL('https://apis.data.go.kr/1613000/'+path);
   let decoded;try{decoded=decodeURIComponent(key.trim());}catch{throw new BusError('BUS-KEY-FORMAT');}
   for(const [k,v] of Object.entries({serviceKey:decoded,_type:'json',numOfRows:100,pageNo:1,...params}))u.searchParams.set(k,v);
   let r;try{r=await fetcher(u,{signal:AbortSignal.timeout(8000),redirect:'error'});}catch{throw new BusError('BUS-UPSTREAM');}
   const raw=await r.text();
   if(raw.length>524288)throw new BusError('BUS-RESPONSE');
   // Only fixed provider codes may leave this proxy. Never return raw bodies.
   for(const [marker,code] of [['SERVICE_KEY_IS_NOT_REGISTERED','BUS-KEY-UNREGISTERED'],['SERVICE_ACCESS_DENIED','BUS-ACCESS-DENIED'],['UNREGISTERED_IP','BUS-IP-DENIED'],['DEADLINE_HAS_EXPIRED','BUS-KEY-EXPIRED'],['LIMITED_NUMBER_OF_SERVICE_REQUESTS','BUS-LIMIT']]){
    if(raw.includes(marker))throw new BusError(code);
   }
   if(!r.ok)throw new BusError(r.status===429?'BUS-LIMIT':[401,403].includes(r.status)?'BUS-AUTH':'BUS-UPSTREAM');
   let j;try{j=JSON.parse(raw);}catch{throw new BusError('BUS-RESPONSE');}
   const code=String(j?.response?.header?.resultCode);
   if(code!=='00')throw new BusError(['20','30','31','32'].includes(code)?'BUS-AUTH':code==='22'||code==='23'?'BUS-LIMIT':'BUS-UPSTREAM');
   const body=j?.response?.body;
   if(!body||!Number.isFinite(Number(body.totalCount)))throw new BusError('BUS-RESPONSE');
   const item=body.items?.item;
   const rows=Array.isArray(item)?item:item&&typeof item==='object'?[item]:[];
   if(rows.length>100||(!rows.length&&Number(body.totalCount)>0))throw new BusError('BUS-RESPONSE');
   const text=v=>typeof v==='string'||typeof v==='number'?String(v).slice(0,100):'';
   const number=v=>v!==null&&v!==undefined&&String(v).trim()!==''&&Number.isFinite(Number(v))&&Number(v)>=0?Number(v):null;
   const items=query.mode==='stops'?rows.map(x=>({nodeId:text(x.nodeid),name:text(x.nodenm),number:text(x.nodeno),cityCode:text(x.citycode)})).filter(x=>x.name&&/^[A-Za-z0-9_-]{1,60}$/.test(x.nodeId)&&/^\d{1,9}$/.test(x.cityCode)):
    rows.map(x=>({route:text(x.routeno),type:text(x.routetp),seconds:number(x.arrtime),stopsAway:number(x.arrprevstationcnt),vehicle:text(x.vehicletp)})).filter(x=>x.route);
   if(rows.length&&!items.length)throw new BusError('BUS-RESPONSE');
   const data={source:'tago',fetchedAt:new Date(now()).toISOString(),items,truncated:Number(body.totalCount)>rows.length};
   if(cache.size>=128)cache.delete(cache.keys().next().value);
   cache.set(id,{at:now(),data});return data;
  })().finally(()=>pending.delete(id));
  pending.set(id,task);return task;
 }
 return {get};
}
module.exports={createBus,BusError};
