'use strict';
// KMA credentials never enter the web bundle, response, or logs.
const HOST='https://apis.data.go.kr/1360000/VilageFcstInfoService_2.0/';
const {createHash}=require('node:crypto');
class WeatherError extends Error {
 constructor(code,status=503){super(code);this.code=code;this.status=status;}
}
function grid(lat,lon){
 if(!Number.isFinite(lat)||!Number.isFinite(lon)||lat<33||lat>39||lon<124||lon>132)throw new WeatherError('WX-COORDINATES',400);
 const rad=Math.PI/180,re=6371.00877/5,slat1=30*rad,slat2=60*rad,olon=126*rad,olat=38*rad;
 const sn=Math.log(Math.cos(slat1)/Math.cos(slat2))/Math.log(Math.tan(Math.PI*.25+slat2*.5)/Math.tan(Math.PI*.25+slat1*.5));
 const sf=Math.pow(Math.tan(Math.PI*.25+slat1*.5),sn)*Math.cos(slat1)/sn;
 const ro=re*sf/Math.pow(Math.tan(Math.PI*.25+olat*.5),sn);
 const ra=re*sf/Math.pow(Math.tan(Math.PI*.25+lat*rad*.5),sn),theta=(lon*rad-olon)*sn;
 return {nx:Math.floor(ra*Math.sin(theta)+43+.5),ny:Math.floor(ro-ra*Math.cos(theta)+136+.5)};
}
function kst(date){return new Date(date.getTime()+9*3600000);}
function stamp(date){const s=date.toISOString();return {date:s.slice(0,10).replaceAll('-',''),time:s.slice(11,16).replace(':','')};}
function publication(current,minutes,baseMinute){const d=kst(new Date(current.getTime()-minutes*60000));d.setUTCMinutes(baseMinute,0,0);return stamp(d);}
function daylight(date,lat,lon){
 const rad=Math.PI/180,yearStart=Date.UTC(date.getUTCFullYear(),0,0);
 const day=(date.getTime()-yearStart)/86400000;
 const gamma=2*Math.PI/365*(day-1);
 const decl=.006918-.399912*Math.cos(gamma)+.070257*Math.sin(gamma)-.006758*Math.cos(2*gamma)+.000907*Math.sin(2*gamma)-.002697*Math.cos(3*gamma)+.00148*Math.sin(3*gamma);
 const eq=229.18*(.000075+.001868*Math.cos(gamma)-.032077*Math.sin(gamma)-.014615*Math.cos(2*gamma)-.040849*Math.sin(2*gamma));
 const minute=date.getUTCHours()*60+date.getUTCMinutes();
 const angle=((minute+eq+4*lon)%1440/4-180)*rad;
 const altitude=Math.asin(Math.sin(lat*rad)*Math.sin(decl)+Math.cos(lat*rad)*Math.cos(decl)*Math.cos(angle));
 return altitude/rad>-.833;
}
function createWeather({key=process.env.KMA_SERVICE_KEY,fetcher=fetch,now=()=>new Date()}={}){
 const cache=new Map(),pending=new Map(),releases=new Map(),releasePending=new Map();
 async function load(lat,lon,g,key,current,digest){
  if(!key?.trim())throw new WeatherError('WX-NOT-CONFIGURED');
  const s=publication(current,40,0);
  async function readUpstream(method,date,time){
   const u=new URL(HOST+method);
   let decoded=key.trim();try{decoded=decodeURIComponent(decoded);}catch{throw new WeatherError('WX-KEY-FORMAT');}
   for(const [k,v] of Object.entries({serviceKey:decoded,dataType:'JSON',numOfRows:1000,pageNo:1,base_date:date,base_time:time,...g}))u.searchParams.set(k,v);
   let r;try{r=await fetcher(u,{signal:AbortSignal.timeout(8000),redirect:'error'});}catch{throw new WeatherError('WX-UPSTREAM');}
   if(!r.ok)throw new WeatherError('WX-UPSTREAM');
   let j;try{
    const text=await r.text();
    if(text.length>524288)throw new WeatherError('WX-RESPONSE');
    if(/SERVICE_ACCESS_DENIED|SERVICE_KEY_IS_NOT_REGISTERED|SERVICE_KEY_IS_NOT_REGISTERED_ERROR|DEADLINE_HAS_EXPIRED|UNREGISTERED_IP/.test(text))throw new WeatherError('WX-AUTH');
    j=JSON.parse(text);
   }catch(e){if(e instanceof WeatherError)throw e;throw new WeatherError('WX-RESPONSE');}
   const header=j?.response?.header;
   if(String(header?.resultCode)!=='00')throw new WeatherError(['20','30','31','32'].includes(String(header?.resultCode))?'WX-AUTH':'WX-NO-DATA');
   const items=j?.response?.body?.items?.item;
   if(!Array.isArray(items)||items.length>1000)throw new WeatherError('WX-RESPONSE');
   const matching=items.filter(x=>x.baseDate===date&&x.baseTime===time&&Number(x.nx)===g.nx&&Number(x.ny)===g.ny);
   if(method==='getUltraSrtNcst'){
    const selected=matching.filter(x=>['T1H','WSD','RN1','PTY','REH','VEC'].includes(x.category));
    const map=new Map(selected.map(x=>[x.category,x.obsrValue]));
    for(const category of ['T1H','WSD','RN1','PTY']){const v=map.get(category);if(v==null||String(v).trim()===''||!Number.isFinite(Number(v)))throw new WeatherError('WX-NO-DATA');}
    if(Number(map.get('T1H'))< -80||Number(map.get('T1H'))>60||Number(map.get('WSD'))<0||Number(map.get('RN1'))<0||![0,1,2,3,5,6,7].includes(Number(map.get('PTY'))))throw new WeatherError('WX-NO-DATA');
    return selected;
   }
   const skies=matching.filter(x=>x.category==='SKY'&&['1','3','4'].includes(String(x.fcstValue))&&/^[0-9]{8}$/.test(x.fcstDate)&&/^[0-9]{4}$/.test(x.fcstTime));
   if(!skies.length)throw new WeatherError('WX-NO-DATA');
   return skies;
  }
  async function request(method,date,time){
   const id=`${digest}:${g.nx},${g.ny}:${method}:${date}${time}`,saved=releases.get(id),at=now().getTime();
   if(saved&&at-saved.at>=0&&at-saved.at<90*60000)return saved.rows;
   if(releasePending.has(id))return releasePending.get(id);
   const task=readUpstream(method,date,time).then(rows=>{
    if(releases.size>=256)releases.delete(releases.keys().next().value);
    releases.set(id,{at:now().getTime(),rows});return rows;
   }).finally(()=>releasePending.delete(id));
   releasePending.set(id,task);return task;
  }
  const rows=await request('getUltraSrtNcst',s.date,s.time);
  const values=new Map();
  for(const row of rows){if(row.baseDate===s.date&&row.baseTime===s.time&&Number(row.nx)===g.nx&&Number(row.ny)===g.ny){const v=row.obsrValue;values.set(row.category,(typeof v==='number'||typeof v==='string'&&v.trim()!=='')?Number(v):NaN);}}
  const t=values.get('T1H'),wind=values.get('WSD'),rain=values.get('RN1'),pty=values.get('PTY');
  if(!Number.isFinite(t)||t< -80||t>60||!Number.isFinite(wind)||wind<0||!Number.isFinite(rain)||rain<0||![0,1,2,3,5,6,7].includes(pty))throw new WeatherError('WX-NO-DATA');
  // No sky observation in Ncst: lack of precipitation does not prove sunshine.
  let code=({1:61,2:-2,3:73,5:51,6:-2,7:77})[pty]??-1;
  let skyTime=null;
  if(pty===0){
   const f=publication(current,45,30);
   try{
    const forecast=await request('getUltraSrtFcst',f.date,f.time);
    const target=stamp(kst(current));const targetKey=target.date+target.time;
    const skies=forecast.filter(x=>x.category==='SKY'&&Number(x.nx)===g.nx&&Number(x.ny)===g.ny&&/^[0-9]{8}$/.test(x.fcstDate)&&/^[0-9]{4}$/.test(x.fcstTime)&&x.fcstDate+x.fcstTime>=targetKey).sort((a,b)=>(a.fcstDate+a.fcstTime).localeCompare(b.fcstDate+b.fcstTime));
    const chosen=skies[0];
    if(chosen&&['1','3','4'].includes(String(chosen.fcstValue))){code=({'1':0,'3':2,'4':3})[String(chosen.fcstValue)];skyTime=chosen.fcstDate+chosen.fcstTime;}
   }catch(e){if(e.code==='WX-AUTH')throw e;/* Keep genuine precipitation observation, sky unknown. */}
  }
  const optional=(category,max)=>{const value=values.get(category);return Number.isFinite(value)&&value>=0&&value<=max?value:null;};
  const time=Date.parse(`${s.date.slice(0,4)}-${s.date.slice(4,6)}-${s.date.slice(6,8)}T${s.time.slice(0,2)}:00:00+09:00`)/1000;
  return {source:'kma',sky_forecast_time:skyTime,current:{time,temperature_2m:t,apparent_temperature:null,relative_humidity_2m:optional('REH',100),wind_direction_10m:optional('VEC',360),wind_speed_10m:wind,precipitation:rain,weather_code:code,is_day:daylight(current,lat,lon)?1:0}};
 }
 async function get(lat,lon,sessionKey){
  if(sessionKey!==undefined&&(typeof sessionKey!=='string'||! /^[A-Za-z0-9+/=%_-]{20,400}$/.test(sessionKey)))throw new WeatherError('WX-KEY-FORMAT',400);
  const resolvedKey=sessionKey??key;
  const digest=createHash('sha256').update(resolvedKey||'').digest('hex');
  const current=now(),s=publication(current,40,0),f=publication(current,45,30);
  const g=grid(lat,lon),id=`${digest}:${g.nx},${g.ny}:${s.date}${s.time}:${f.date}${f.time}`,saved=cache.get(id),at=current.getTime();
  if(saved&&at-saved.at<600000)return saved.value;
  if(pending.has(id))return pending.get(id);
  const task=load(lat,lon,g,resolvedKey,current,digest).then(value=>{if(cache.size>=256)cache.delete(cache.keys().next().value);cache.set(id,{at:now().getTime(),value});return value;}).finally(()=>pending.delete(id));
  pending.set(id,task);return task;
 }
 return {get};
}
module.exports={createWeather,WeatherError,grid,daylight};
