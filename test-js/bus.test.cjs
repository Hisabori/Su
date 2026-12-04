const test=require('node:test'),assert=require('node:assert/strict');
const {createBus}=require('../server/bus.cjs');
const response=(items,totalCount=items.length)=>({ok:true,text:async()=>JSON.stringify({response:{header:{resultCode:'00'},body:{totalCount,items:{item:items}}}})});
test('nearby stops use fixed TAGO host, whitelist fields, cache and coalesce',async()=>{
 let calls=0;const bus=createBus({key:'mock%2Bkey',fetcher:async u=>{
  calls++;assert.equal(u.hostname,'apis.data.go.kr');assert.equal(u.searchParams.get('serviceKey'),'mock+key');
  assert.equal(u.searchParams.get('gpsLati'),'37.30000');
  return response([{nodeid:'GGB123',nodenm:'정류장',nodeno:123,citycode:31220,private:'never'}]);
 }});
 const query={mode:'stops',lat:'37.3',lon:'127.64'};
 const [a,b]=await Promise.all([bus.get(query),bus.get(query)]);
 assert.equal(a,b);assert.equal(calls,1);assert.equal(a.items[0].number,'123');
 assert.equal(JSON.stringify(a).includes('never'),false);assert.equal(JSON.stringify(a).includes('mock'),false);
});
test('arrivals preserve unknown time and expire quickly',async()=>{
 let time=100000,calls=0;
 const bus=createBus({key:'mock',now:()=>time,fetcher:async()=>{calls++;return response([{routeno:'10',arrtime:0,arrprevstationcnt:0},{routeno:'20',arrtime:'',arrprevstationcnt:-1}]);}});
 const query={mode:'arrivals',cityCode:'25',nodeId:'DJB8001793'};
 const a=await bus.get(query);assert.equal(a.items[0].seconds,0);assert.equal(a.items[1].seconds,null);assert.equal(a.items[1].stopsAway,null);
 await bus.get(query);assert.equal(calls,1);time+=15000;await bus.get(query);assert.equal(calls,2);
});
test('errors cannot expose credentials and malformed responses are not empty success',async()=>{
 await assert.rejects(createBus({key:''}).get({mode:'stops',lat:'37.3',lon:'127.64'}),{code:'BUS-NOT-CONFIGURED'});
 const bus=createBus({key:'mock',fetcher:async()=>({ok:true,text:async()=>'<error>SERVICE_ACCESS_DENIED</error>'})});
 await assert.rejects(bus.get({mode:'arrivals',cityCode:'25',nodeId:'ABC'}),{code:'BUS-ACCESS-DENIED'});
 await assert.rejects(bus.get({mode:'stops',lat:'',lon:'127'}),{code:'BUS-LOCATION'});
 await assert.rejects(bus.get({mode:'arrivals',cityCode:'25',nodeId:'https://evil'}),{code:'BUS-STOP'});
 const malformed=createBus({key:'mock',fetcher:async()=>response([],1)});
 await assert.rejects(malformed.get({mode:'arrivals',cityCode:'25',nodeId:'ABC'}),{code:'BUS-RESPONSE'});
});

test('HTTP denial preserves fixed provider cause without exposing response content',async()=>{
 for(const [marker,code] of [['SERVICE_KEY_IS_NOT_REGISTERED','BUS-KEY-UNREGISTERED'],['UNREGISTERED_IP','BUS-IP-DENIED'],['DEADLINE_HAS_EXPIRED','BUS-KEY-EXPIRED'],['LIMITED_NUMBER_OF_SERVICE_REQUESTS','BUS-LIMIT']]){
  const bus=createBus({key:'mock',fetcher:async()=>({ok:false,status:403,text:async()=>JSON.stringify({error:marker,private:'not-for-client'})})});
  await assert.rejects(bus.get({mode:'arrivals',cityCode:'25',nodeId:'ABC'}),error=>{assert.equal(error.code,code);assert.equal(error.message.includes('not-for-client'),false);return true;});
 }
});
test('pending requests are bounded while identical requests still coalesce',async()=>{
 let release;const gate=new Promise(resolve=>release=resolve);let calls=0;
 const bus=createBus({key:'mock',fetcher:async()=>{calls++;await gate;return response([]);}});
 const tasks=Array.from({length:16},(_,i)=>bus.get({mode:'stops',lat:String(36+i/1000),lon:'127.38'}));
 const same=bus.get({mode:'stops',lat:'36',lon:'127.38'});
 await assert.rejects(bus.get({mode:'stops',lat:'37',lon:'127.38'}),{code:'BUS-BUSY'});
 release();await Promise.all([...tasks,same]);assert.equal(calls,16);
 await bus.get({mode:'stops',lat:'37',lon:'127.38'});assert.equal(calls,17);
});

test('blank dedicated configuration uses the existing general key without leaking it',async()=>{
 const saved={tago:process.env.TAGO_SERVICE_KEY,kma:process.env.KMA_SERVICE_KEY};
 try{
  process.env.TAGO_SERVICE_KEY='   ';process.env.KMA_SERVICE_KEY='test-default';
  const bus=createBus({fetcher:async url=>{assert.equal(url.searchParams.get('serviceKey'),'test-default');return response([]);}});
  assert.equal((await bus.get({mode:'stops',lat:'36.35',lon:'127.38'})).source,'tago');
 }finally{
  for(const [name,value] of [['TAGO_SERVICE_KEY',saved.tago],['KMA_SERVICE_KEY',saved.kma]]){
   if(value===undefined)delete process.env[name];else process.env[name]=value;
  }
 }
});
