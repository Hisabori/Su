const {test}=require('node:test');
const assert=require('node:assert/strict');
const {createWeather,grid,daylight}=require('../server/weather.cjs');
const now=()=>new Date('2026-11-29T05:45:00Z');
function upstream({pty=0,sky=3,skyFail=false,auth=false,calls=[]}={}){
 return async url=>{
  const u=new URL(url);calls.push(u);
  assert.equal(u.hostname,'apis.data.go.kr');assert.equal(u.protocol,'https:');
  assert.equal(u.searchParams.get('serviceKey'),'test-only+key');
  const forecast=u.pathname.endsWith('getUltraSrtFcst');
  if(forecast&&skyFail)throw Error('no forecast');
  const base={baseDate:u.searchParams.get('base_date'),baseTime:u.searchParams.get('base_time'),nx:60,ny:127};
  const rows=forecast?Array.from({length:6},(_,i)=>({...base,category:'SKY',fcstDate:'20261129',fcstTime:`${15+i}00`,fcstValue:String(sky)})):Object.entries({T1H:6.2,WSD:3.3,RN1:pty?1.5:0,PTY:pty}).map(([category,value])=>({...base,category,obsrValue:String(value)}));
  return {ok:true,text:async()=>JSON.stringify({response:{header:{resultCode:auth?'30':'00'},body:{items:{item:rows}}}})};
 };
}
test('KMA grid and solar day/night',()=>{
 assert.deepEqual(grid(37.57,126.98),{nx:60,ny:127});
 assert.throws(()=>grid(0,0),{code:'WX-COORDINATES'});
 assert.equal(daylight(now(),37.57,126.98),true);
 assert.equal(daylight(new Date('2026-11-29T15:00:00Z'),37.57,126.98),false);
});
test('KMA uses actual observation; sky is forecast, no fabricated apparent temperature; cache coalesces requests',async()=>{
 const calls=[];const w=createWeather({key:'test-only%2Bkey',fetcher:upstream({calls}),now});
 const [a,b]=await Promise.all([w.get(37.57,126.98),w.get(37.57,126.98)]);
 assert.equal(a,b);assert.equal(calls.length,2);
 assert.equal(a.source,'kma');assert.equal(a.current.temperature_2m,6.2);
 assert.equal(a.current.apparent_temperature,null);assert.equal(a.current.weather_code,2);
 assert.equal(a.sky_forecast_time,'202611291500');
 assert.equal(calls[0].searchParams.get('base_date'),'20261129');assert.equal(calls[0].searchParams.get('base_time'),'1400');
 await w.get(37.57,126.98);assert.equal(calls.length,2);
 assert.equal(JSON.stringify(a).includes('test-only'),false);
});
test('missing sky does not turn dry observation into sunshine',async()=>{
 const w=createWeather({key:'test-only+key',fetcher:upstream({skyFail:true}),now});
 assert.equal((await w.get(37.57,126.98)).current.weather_code,-1);
});
test('rain and snow mixing maps distinctly without an extra forecast request',async()=>{
 for(const [pty,code] of [[1,61],[2,-2],[3,73],[5,51],[6,-2],[7,77]]){
  const calls=[];const w=createWeather({key:'test-only+key',fetcher:upstream({pty,calls}),now});
  assert.equal((await w.get(37.57,126.98)).current.weather_code,code);assert.equal(calls.length,1);
 }
});
test('missing credentials, access denial, network and wrong grid never produce success',async()=>{
 await assert.rejects(createWeather({key:'',now}).get(37.57,126.98),{code:'WX-NOT-CONFIGURED'});
 const calls=[];await assert.rejects(createWeather({key:'test-only+key',fetcher:upstream({auth:true,calls}),now}).get(37.57,126.98),{code:'WX-AUTH'});assert.equal(calls.length,1);
 await assert.rejects(createWeather({key:'x',fetcher:async()=>{throw Error('private upstream detail');},now}).get(37.57,126.98),{code:'WX-UPSTREAM'});
 await assert.rejects(createWeather({key:'test-only+key',fetcher:upstream(),now}).get(35.18,129.08),{code:'WX-NO-DATA'});
});
test('KST date rollover uses the previous date before observation publication',async()=>{
 const calls=[];const w=createWeather({key:'test-only+key',fetcher:upstream({pty:1,calls}),now:()=>new Date('2026-11-28T15:35:00Z')});
 const r=await w.get(37.57,126.98);
 assert.equal(calls[0].searchParams.get('base_date'),'20261128');assert.equal(calls[0].searchParams.get('base_time'),'2300');
 assert.equal(r.current.time,Date.parse('2026-11-28T14:00:00Z')/1000);
});
test('XML key denial is sanitized and never retried',async()=>{
 let calls=0;const w=createWeather({key:'private-test-only',now,fetcher:async()=>{calls++;return {ok:true,text:async()=>'<OpenAPI_ServiceResponse><returnAuthMsg>SERVICE_KEY_IS_NOT_REGISTERED_ERROR</returnAuthMsg></OpenAPI_ServiceResponse>'};}});
 await assert.rejects(w.get(37.57,126.98),{code:'WX-AUTH'});assert.equal(calls,1);
});
test('personal keys override server key and cannot share a cached authorization result',async()=>{
 let calls=0;
 const w=createWeather({key:'server-common-key',now,fetcher:async url=>{
  calls++;const u=new URL(url);const key=u.searchParams.get('serviceKey');
  assert.equal(['mock-personal-key-111111111','mock-personal-key-222222222'].includes(key),true);
  return {ok:true,text:async()=>JSON.stringify({response:{header:{resultCode:'00'},body:{items:{item:Object.entries({T1H:6,WSD:1,RN1:1,PTY:1}).map(([category,obsrValue])=>({category,obsrValue,baseDate:u.searchParams.get('base_date'),baseTime:u.searchParams.get('base_time'),nx:60,ny:127}))}}}})};
 }});
 await w.get(37.57,126.98,'mock-personal-key-111111111');
 await w.get(37.57,126.98,'mock-personal-key-111111111');assert.equal(calls,1);
 await w.get(37.57,126.98,'mock-personal-key-222222222');assert.equal(calls,2);
 await assert.rejects(w.get(37.57,126.98,'bad\r\nkey'),{code:'WX-KEY-FORMAT'});
});
test('six refreshes of the same publication reuse two upstream requests; new release invalidates immediately',async()=>{
 let at=new Date('2026-11-29T05:45:00Z');const calls=[];
 const w=createWeather({key:'test-only+key',fetcher:upstream({calls}),now:()=>new Date(at)});
 let result;
 for(let n=0;n<6;n++){at=new Date(Date.parse('2026-11-29T05:45:00Z')+n*10*60000);result=await w.get(37.57,126.98);}
 assert.equal(calls.length,2);
 assert.equal(result.sky_forecast_time,'202611291600');
 at=new Date('2026-11-29T06:40:00Z');const next=await w.get(37.57,126.98);
 assert.equal(calls.length,3);assert.equal(next.current.time,Date.parse('2026-11-29T06:00:00Z')/1000);
 at=new Date('2026-11-29T06:45:00Z');await w.get(37.57,126.98);assert.equal(calls.length,4);
});
test('a failed sky fetch retries without redownloading the valid observation',async()=>{
 let at=new Date('2026-11-29T05:45:00Z'),fail=true;const calls=[];
 const good=upstream({calls});
 const w=createWeather({key:'test-only+key',now:()=>new Date(at),fetcher:async u=>{
  if(new URL(u).pathname.endsWith('getUltraSrtFcst')&&fail){calls.push(new URL(u));throw Error('temporary');}
  return good(u);
 }});
 assert.equal((await w.get(37.57,126.98)).current.weather_code,-1);
 fail=false;at=new Date('2026-11-29T05:56:00Z');
 assert.equal((await w.get(37.57,126.98)).current.weather_code,2);
 assert.equal(calls.filter(u=>u.pathname.endsWith('getUltraSrtNcst')).length,1);
});
