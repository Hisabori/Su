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
 await assert.rejects(bus.get({mode:'arrivals',cityCode:'25',nodeId:'ABC'}),{code:'BUS-AUTH'});
 await assert.rejects(bus.get({mode:'stops',lat:'',lon:'127'}),{code:'BUS-LOCATION'});
 await assert.rejects(bus.get({mode:'arrivals',cityCode:'25',nodeId:'https://evil'}),{code:'BUS-STOP'});
 const malformed=createBus({key:'mock',fetcher:async()=>response([],1)});
 await assert.rejects(malformed.get({mode:'arrivals',cityCode:'25',nodeId:'ABC'}),{code:'BUS-RESPONSE'});
});
