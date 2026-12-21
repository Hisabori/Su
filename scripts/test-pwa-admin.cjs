const {chromium}=require('playwright'),http=require('node:http'),fs=require('node:fs'),assert=require('node:assert/strict');
(async()=>{
 let active=true,loginMode='storage';const actions=[];
 const server=http.createServer(async(req,res)=>{
  if(req.url==='/api/community'){
   let raw='';for await(const chunk of req)raw+=chunk;const b=JSON.parse(raw);actions.push(b.action);res.setHeader('Content-Type','application/json');
   if(b.action==='login'){assert.equal(b.username,'cesco31');assert.match(b.password,/^[a-f0-9]{64}$/);res.end(JSON.stringify(loginMode==='storage'?{ret:1,access_token:'fixture-token',community_session_error_code:'SESSION_STORAGE_UNAVAILABLE'}:loginMode==='denied'?{ret:0}:{ret:1,pwa_admin:true,access_token:'fixture-token',community_session:'f'.repeat(64)}));return;}
   assert.equal(req.headers.authorization,'Bearer fixture-token');assert.equal(req.headers['x-community-session'],'f'.repeat(64));
   if(b.action==='pwa_admin_maintenance')active=b.active;
   const reply=b.action==='pwa_admin_access'?{records:[{name:'검증 사용자',at:'2026-12-09',kind:'session_open',platform:'web'}]}:b.action==='pwa_admin_posts'?{posts:[{id:'fixture-post',title:'<img src=x onerror=alert(1)>',body:'검증 내용',author:'작성자'}]}:b.action==='pwa_admin_reports'?{reports:[{postId:'fixture-post',reason:'검증 신고',reporter:'신고자',key:'fixture-key'}]}:b.action==='pwa_admin_requests'?{records:[{at:'2026-12-21T00:00:00.000Z',method:'POST',route:'/api/community',action:'list',status:200,duration_ms:14,level:'info'}],summary:{total:5,buffered:1,errors:0,warnings:0,avg_duration_ms:14}}:{active};res.end(JSON.stringify(reply));return;
  }
  const name=req.url.slice(1);if(!['pwa-admin.html','pwa-admin.js'].includes(name)){res.writeHead(404);res.end();return;}
  res.setHeader('Content-Type',name.endsWith('.js')?'text/javascript':'text/html; charset=utf-8');res.end(fs.readFileSync('web/'+name));
 });await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const browser=await chromium.launch({executablePath:'C:/Program Files/Google/Chrome/Application/chrome.exe',headless:true});
 try{
  const page=await browser.newPage({viewport:{width:390,height:844}});const errors=[];page.on('pageerror',e=>errors.push(e.message));page.on('dialog',d=>d.accept());
  await page.goto('http://127.0.0.1:'+server.address().port+'/pwa-admin.html');await page.getByLabel('비밀번호').fill('fixture-password');await page.getByRole('button',{name:'로그인',exact:true}).click();
  await page.getByText('계정 인증은 완료됐지만 서버 저장소 오류로 관리 세션을 만들지 못했습니다. 저장소 상태 복구 후 다시 로그인해 주세요.',{exact:true}).waitFor();
  assert.equal(await page.locator('#dashboard').isVisible(),false);assert.equal(await page.getByLabel('비밀번호').inputValue(),'');assert.deepEqual(actions,['login']);
  loginMode='denied';await page.getByLabel('비밀번호').fill('fixture-password');await page.getByRole('button',{name:'로그인',exact:true}).click();await page.getByText('관리자 로그인에 실패했습니다. 계정 상태와 비밀번호를 확인해 주세요.',{exact:true}).waitFor();assert.equal(await page.locator('#dashboard').isVisible(),false);
  loginMode='ok';await page.getByLabel('비밀번호').fill('fixture-password');await page.getByRole('button',{name:'로그인',exact:true}).click();await page.getByText('현재 점검 모드입니다.').waitFor();
  await page.getByRole('button',{name:'점검 모드 끄기'}).click();await page.getByText('현재 정상 운영 중입니다.').waitFor();
  await page.getByRole('button',{name:'접속기록',exact:true}).click();await page.getByText('검증 사용자',{exact:true}).waitFor();
  await page.getByRole('button',{name:'커뮤니티 게시글'}).click();await page.getByText('<img src=x onerror=alert(1)>',{exact:true}).waitFor();assert.equal(await page.locator('#items img').count(),0);
  await page.getByRole('button',{name:'숨기기',exact:true}).click();await page.getByText('숨기기 완료').waitFor();
  await page.getByRole('button',{name:'신고 관리',exact:true}).click();await page.getByText('검증 신고',{exact:true}).waitFor();
  await page.getByRole('button',{name:'서버 요청 로그',exact:true}).click();await page.getByText('/api/community · list',{exact:true}).waitFor();await page.getByText(/평균 14ms/).waitFor();
  await fs.promises.mkdir('build/pwa-admin-screens',{recursive:true});await page.screenshot({path:'build/pwa-admin-screens/portrait.png',fullPage:true});
  assert.deepEqual(await page.evaluate(()=>Object.keys(localStorage)),[]);await page.getByRole('button',{name:'관리페이지 나가기'}).click();await page.getByRole('button',{name:'로그인',exact:true}).waitFor();assert.equal(await page.getByLabel('비밀번호').inputValue(),'');assert.deepEqual(errors,[]);console.log('PASS admin login, maintenance toggle, access, moderation, server request logs, safe text rendering and memory-only credentials');
 }finally{await browser.close();await new Promise(r=>server.close(r));}
})().catch(e=>{console.error(e);process.exitCode=1;});
