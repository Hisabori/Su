const {test}=require('node:test');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {createStorage,createSupabaseBlob,StorageError}=require('../server/storage.cjs');
const {createCommunity}=require('../server/community.cjs');

function mockPostgrest(){
 const table=new Map();
 const fetcher=async(rawUrl,options={})=>{
  const u=new URL(rawUrl);
  assert.equal(u.pathname,'/rest/v1/suho_kv');
  assert.equal(options.headers.apikey,'secret-service-role');
  assert.equal(options.headers.Authorization,'Bearer secret-service-role');
  const method=options.method||'GET';
  if(method==='POST'){
   const row=JSON.parse(options.body);
   const merge=(options.headers.Prefer||'').includes('resolution=merge-duplicates')&&u.searchParams.get('on_conflict')==='pathname';
   if(table.has(row.pathname)&&!merge)return new Response('',{status:409});
   table.set(row.pathname,row);
   return new Response('',{status:201});
  }
  if(method==='DELETE'){
   const eq=u.searchParams.get('pathname')||'';
   assert.ok(eq.startsWith('eq.'));
   table.delete(eq.slice(3));
   return new Response(null,{status:204});
  }
  const filters=u.searchParams.getAll('pathname');
  let keys=[...table.keys()].sort();
  for(const f of filters){
   if(f.startsWith('eq.'))keys=keys.filter(k=>k===f.slice(3));
   else if(f.startsWith('gte.'))keys=keys.filter(k=>k>=f.slice(4));
   else if(f.startsWith('gt.'))keys=keys.filter(k=>k>f.slice(3));
   else if(f.startsWith('lt.'))keys=keys.filter(k=>k<f.slice(3));
  }
  const limit=Number(u.searchParams.get('limit')||1000);
  const selected=keys.slice(0,limit);
  const select=u.searchParams.get('select');
  const payload=selected.map(k=>select==='pathname'?{pathname:k}:{content:table.get(k).content});
  return Response.json(payload);
 };
 return {table,fetcher,adapter:createSupabaseBlob({url:'https://example.supabase.co',serviceKey:'secret-service-role',fetcher})};
}

test('supabase storage adapter supports get, atomic no-overwrite, upsert, prefix pagination and delete',async()=>{
 const {adapter}=mockPostgrest();
 assert.equal(await adapter.get('community/posts/missing.json'),null);
 await adapter.put('community/posts/001.json','{"ok":1}',{allowOverwrite:false});
 await assert.rejects(adapter.put('community/posts/001.json','{"ok":2}',{allowOverwrite:false}),e=>e instanceof StorageError&&e.status===409);
 const first=await adapter.get('community/posts/001.json');
 assert.equal(await new Response(first.stream).text(),'{"ok":1}');
 await adapter.put('pwa/settings/maintenance.json','{"active":true}',{allowOverwrite:true});
 await adapter.put('pwa/settings/maintenance.json','{"active":false}',{allowOverwrite:true});
 const maint=await adapter.get('pwa/settings/maintenance.json');
 assert.equal(await new Response(maint.stream).text(),'{"active":false}');
 // Neighbouring prefix ('community/posts0/...') must never leak into 'community/posts/'.
 await adapter.put('community/posts/002.json','{"ok":2}',{allowOverwrite:false});
 await adapter.put('community/posts/003.json','{"ok":3}',{allowOverwrite:false});
 await adapter.put('community/posts0/leak.json','{"leak":true}',{allowOverwrite:false});
 const page1=await adapter.list({prefix:'community/posts/',limit:2});
 assert.deepEqual(page1.blobs.map(b=>b.pathname),['community/posts/001.json','community/posts/002.json']);
 assert.equal(page1.hasMore,true);
 const page2=await adapter.list({prefix:'community/posts/',limit:2,cursor:page1.cursor});
 assert.deepEqual(page2.blobs.map(b=>b.pathname),['community/posts/003.json']);
 assert.equal(page2.hasMore,false);
 await adapter.del('community/posts/002.json');
 const afterDel=await adapter.list({prefix:'community/posts/',limit:10});
 assert.deepEqual(afterDel.blobs.map(b=>b.pathname),['community/posts/001.json','community/posts/003.json']);
});

test('createStorage auto-selects Supabase when configured, honors explicit mode, and protects secrets',async()=>{
 const {fetcher}=mockPostgrest();
 const fallbackBlob={backend:'mock-blob',get:async()=>null,put:async()=>({}),list:async()=>({blobs:[],hasMore:false}),del:async()=>{}};
 assert.equal(createStorage({blob:fallbackBlob,env:{}}).backend,'mock-blob');
 const autoSupa=createStorage({blob:fallbackBlob,env:{SUPABASE_URL:'https://example.supabase.co',SUPABASE_SERVICE_ROLE_KEY:'secret-service-role'},fetcher});
 assert.equal(autoSupa.backend,'supabase');
 const forcedBlob=createStorage({blob:fallbackBlob,env:{STORAGE_BACKEND:'blob',SUPABASE_URL:'https://example.supabase.co',SUPABASE_SERVICE_ROLE_KEY:'secret-service-role'},fetcher});
 assert.equal(forcedBlob.backend,'mock-blob');
 const invalid=createStorage({blob:fallbackBlob,env:{STORAGE_BACKEND:'supabase',SUPABASE_URL:'http://insecure.example.com',SUPABASE_SERVICE_ROLE_KEY:'secret-key'}});
 await assert.rejects(invalid.get('pwa/settings/maintenance.json'),e=>e.code==='STORAGE_INSECURE_URL'&&!e.message.includes('secret-key'));
 await assert.rejects(autoSupa.get('../sessions/escape.json'),e=>e.code==='STORAGE_INVALID_PATH');
});

test('community, access and collector work end-to-end on Supabase KV adapter',async()=>{
 const {adapter}=mockPostgrest();
 const fixed=1792367038734;
 const handle=createCommunity({
  blob:adapter,
  adminIds:[31],
  now:()=>fixed,
  fetcher:async(url)=>{
   if(url.endsWith('/login'))return Response.json({ret:1,user_id:31,name:'정훈',access_token:'t-31',company_device_name:'partner',kiosk_id:7});
   if(url.endsWith('/validate_token'))return Response.json({ret:1,user_id:31,name:'정훈'});
   return Response.json({kiosks:[{kioskId:7,name:'수거기 7',currentCapacity:120,maxCapacity:1000,isAvailable:true}]});
  },
 });
 const login=await handle({action:'login',username:'cesco31',password:'a'.repeat(64),client:'web'});
 assert.equal(login.data.pwa_admin,true);
 assert.equal(login.data.access_recorded,true);
 const headers={authorization:'Bearer t-31','x-community-session':login.data.community_session};
 const postId=`${fixed}-${randomUUID()}`;
 await handle({action:'create',id:postId,title:'Supabase 전환',body:'정상 동작 확인'},headers);
 await handle({action:'pin',id:postId,enabled:true},headers);
 const list=(await handle({action:'list'},headers)).data;
 assert.equal(list.posts.length,1);
 assert.equal(list.posts[0].pinned,true);
 const sample=(await handle({action:'device_sample'},headers)).data;
 assert.equal(sample.reading.current,120);
 const accessList=(await handle({action:'pwa_admin_access'},headers)).data;
 assert.equal(accessList.records.length,1);
});
