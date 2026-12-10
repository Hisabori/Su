const test=require('node:test'),assert=require('node:assert/strict');
const {createMaintenance}=require('../server/maintenance.cjs');
const {changeMode,publicStatus}=require('../scripts/maintenance-control.cjs');

test('operator on/off ignores unavailable or stale storage and prevents misleading admin writes',async()=>{
 for(const mode of ['on','off']){
  let calls=0;
  const maintenance=createMaintenance({mode:()=>mode,blob:{get:async()=>{calls++;throw Error('suspended');},put:async()=>{calls++;}}});
  assert.deepEqual(await maintenance.get(),{active:mode==='on',source:'operator'});
  await assert.rejects(maintenance.set(mode!=='on',69),error=>error.code==='MAINTENANCE_OPERATOR_OVERRIDE');
  assert.equal(calls,0);
 }
 const maintenance=createMaintenance({mode:()=> 'auto',enabled:()=>false,blob:{get:async()=>({statusCode:200,stream:new Response(JSON.stringify({active:true,updatedAt:1})).body})}});
 assert.deepEqual(await maintenance.get(),{active:true,source:'admin',updatedAt:1});
});

test('CLI authenticates only to Vercel and redeploys the existing production release after scoped mode update',async()=>{
 const calls=[];
 const fetcher=async(url,options)=>{
  calls.push({url,options});assert.equal(options.headers.Authorization,'Bearer fixture-token');
  if(calls.length===1)return Response.json({id:'dpl_live',projectId:'prj_ktZmDdjPDkJuCzt2NC1LHBB10ubX',readyState:'READY'});
  if(calls.length===2)return Response.json({created:true});
  return Response.json({id:'dpl_new'});
 };
 assert.deepEqual(await changeMode('off',{token:'fixture-token',fetcher}),{deploymentId:'dpl_new',mode:'off'});
 assert.ok(calls.every(c=>new URL(c.url).origin==='https://api.vercel.com'));
 assert.ok(calls[1].url.includes('upsert=true'));
 assert.deepEqual(JSON.parse(calls[1].options.body),{key:'SITE_MAINTENANCE_MODE',value:'off',type:'plain',target:['production']});
 assert.equal(JSON.parse(calls[2].options.body).deploymentId,'dpl_live');
});

test('invalid mode, missing token, wrong project and API rejection never trigger a deployment',async()=>{
 await assert.rejects(changeMode('bad',{token:'fixture'}),/Use status/);
 await assert.rejects(changeMode('off',{token:''}),/VERCEL_TOKEN/);
 let calls=0;
 await assert.rejects(changeMode('off',{token:'fixture',fetcher:async()=>{calls++;return Response.json({projectId:'different'});}}),/mismatch/);
 assert.equal(calls,1);
 await assert.rejects(changeMode('on',{token:'fixture',fetcher:async()=>new Response('private provider details',{status:403})}),error=>error.message.includes('HTTP 403')&&!error.message.includes('private provider details'));
});

test('public status needs no credentials and rejects non-boolean flags',async()=>{
 assert.deepEqual(await publicStatus(async(url,options)=>{assert.equal(new URL(url).host,'suho-angel.vercel.app');assert.equal(options.headers,undefined);return Response.json({active:false});}),{active:false});
 await assert.rejects(publicStatus(async()=>Response.json({active:'false'})),/Invalid/);
});
