const test=require('node:test'),assert=require('node:assert/strict');
const {createCommunity}=require('../server/community.cjs');
const {createMaintenance}=require('../server/maintenance.cjs');
function setup(){
 const objects=new Map();let valid=true;
 const blob={get:async p=>objects.has(p)?{statusCode:200,stream:new Response(objects.get(p)).body}:null,put:async(p,data)=>{objects.set(p,data);return{pathname:p};},list:async({prefix})=>({blobs:[...objects.keys()].filter(p=>p.startsWith(prefix)).map(pathname=>({pathname})),hasMore:false}),del:async p=>objects.delete(p)};
 const handle=createCommunity({blob,fetcher:async(url,options)=>{
  const body=JSON.parse(options.body);
  if(url.endsWith('/login'))return Response.json({ret:1,user_id:body.username==='cesco31'?69:31,name:'검증 사용자',access_token:'fixture-token'});
  return Response.json({ret:valid?1:0,user_id:69});
 }});
 async function login(username){const r=await handle({action:'login',username,password:'a'.repeat(64)});return {data:r.data,headers:{authorization:'Bearer fixture-token','x-community-session':r.data.community_session}};}
 return {handle,login,objects,blob,expire:()=>valid=false};
}
test('session storage failure preserves work login and reports unavailable admin session',async()=>{
 const s=setup();s.blob.put=async()=>{throw Error('provider-private-detail');};
 const r=await s.login('cesco31');
 assert.equal(r.data.ret,1);assert.equal(r.data.access_token,'fixture-token');
 assert.equal(r.data.community_session_error_code,'SESSION_STORAGE_UNAVAILABLE');
 assert.equal(r.data.community_session,undefined);assert.equal(r.data.pwa_admin,undefined);
 assert.equal(JSON.stringify(r.data).includes('provider-private-detail'),false);
 await assert.rejects(s.handle({action:'pwa_admin_status'},r.headers),e=>e.status===401);
});

test('server verified cesco31 account alone gains PWA admin, never numeric suffix or submitted identity',async()=>{
 const s=setup(),admin=await s.login('cesco31'),other=await s.login('other31');
 assert.equal(admin.data.user_id,69);assert.equal(admin.data.pwa_admin,true);assert.equal(other.data.pwa_admin,false);
 for(const action of ['pwa_admin_status','pwa_admin_maintenance','pwa_admin_access','pwa_admin_posts','pwa_admin_reports','pwa_admin_requests']){
  await assert.rejects(s.handle({action,active:false,pwaAdmin:true,user_id:69},other.headers),e=>e.status===403);
  await assert.rejects(s.handle({action},{}),e=>e.status===401);
 }
 await s.handle({action:'pwa_admin_maintenance',active:false},admin.headers);
 const state=await s.handle({action:'pwa_admin_status'},admin.headers);assert.equal(state.data.active,false);assert.equal(state.data.storageBackend,'blob');
 assert.equal(JSON.parse(s.objects.get('pwa/settings/maintenance.json')).changedBy,69);
 await assert.rejects(s.handle({action:'pwa_admin_maintenance',active:'false'},admin.headers),e=>e.status===400);
 s.expire();await assert.rejects(s.handle({action:'pwa_admin_status'},admin.headers),e=>e.status===401);
});
test('admin override persists and public status contains no actor or token; storage errors are not false success',async()=>{
 const s=setup(),m=createMaintenance({blob:s.blob,enabled:()=>true,now:()=>123});
 assert.equal((await m.get()).active,true);
 await m.set(false,69);assert.deepEqual(await m.get(),{active:false,source:'admin',updatedAt:123});
 const broken=createMaintenance({blob:{get:async()=>{throw Error('offline');},put:async()=>{throw Error('offline');}}});
 await assert.rejects(broken.get());await assert.rejects(broken.set(true,69));
});
test('admin access and moderation are authenticated and do not mutate original work records',async()=>{
 const s=setup(),admin=await s.login('cesco31');
 const r=await s.handle({action:'pwa_admin_access'},admin.headers);assert.ok(Array.isArray(r.data.records));
 assert.deepEqual((await s.handle({action:'pwa_admin_posts'},admin.headers)).data.posts,[]);
 assert.deepEqual((await s.handle({action:'pwa_admin_reports'},admin.headers)).data.reports,[]);
 const id=Date.now()+'-'+require('node:crypto').randomUUID();
 await s.handle({action:'create',id,title:'검증 글',body:'검증 본문'},admin.headers);
 await s.handle({action:'edit',id,mutationId:Date.now()+'-'+require('node:crypto').randomUUID(),title:'수정된 검증 글',body:'수정 본문'},admin.headers);
 await s.handle({action:'pwa_admin_hide',id,enabled:true},admin.headers);
 await s.handle({action:'pwa_admin_pin',id,enabled:true},admin.headers);
 const decoratedPosts=(await s.handle({action:'pwa_admin_posts'},admin.headers)).data.posts;
 assert.equal(decoratedPosts.length,1);
 assert.equal(decoratedPosts[0].title,'수정된 검증 글');
 assert.equal(decoratedPosts[0].pinned,true);
 assert.equal(decoratedPosts[0].hidden,true);
 await s.handle({action:'pwa_admin_hide',id,enabled:false},admin.headers);
 await s.handle({action:'pwa_admin_pin',id,enabled:false},admin.headers);
 const reportKey='a'.repeat(64)+'-31.json';
 s.objects.set('community/reports/'+reportKey,JSON.stringify({postId:id,reason:'검증 신고'}));
 assert.equal((await s.handle({action:'pwa_admin_reports'},admin.headers)).data.reports.length,1);
 await s.handle({action:'pwa_admin_resolve',key:reportKey},admin.headers);
 assert.equal((await s.handle({action:'pwa_admin_reports'},admin.headers)).data.reports.length,0);
 const reqLogs=(await s.handle({action:'pwa_admin_requests'},admin.headers)).data;
 assert.ok(Array.isArray(reqLogs.records)&&reqLogs.records.length>=4);
 assert.ok(reqLogs.records.some(x=>x.route==='upstream/login'&&x.status===200));
 assert.ok(reqLogs.records.some(x=>x.route==='/api/community'&&x.action==='create'&&x.status===201));
 assert.equal(reqLogs.records.some(x=>x.action==='pwa_admin_requests'&&x.status===200),false);
 const reqLogsAgain=(await s.handle({action:'pwa_admin_requests'},admin.headers)).data;
 assert.equal(reqLogsAgain.summary.total,reqLogs.summary.total);
 assert.equal(JSON.stringify(reqLogs).includes('fixture-token'),false);
 assert.equal(JSON.stringify(reqLogs).includes('a'.repeat(64)),false);
 assert.ok([...s.objects.keys()].every(p=>!p.includes('work_result')));
});

test('unavailable storage is bounded instead of hanging the app entry check',async()=>{
 const m=createMaintenance({blob:{get:()=>new Promise(()=>{})}});
 await assert.rejects(m.get(),/timeout/);
});
