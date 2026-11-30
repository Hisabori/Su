const {chromium}=require('playwright');
const assert=require('node:assert/strict');
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH,headless:true,args:['--no-sandbox']});
 try {
 const context=await browser.newContext({viewport:{width:390,height:844},timezoneId:'Asia/Seoul'});
 await require('./access-fixture.cjs')(context);
 await context.addInitScript(()=>{window.SpeechSynthesisUtterance=class{constructor(text){this.text=text;}};Object.defineProperty(window,'speechSynthesis',{value:{getVoices:()=>[],addEventListener:()=>{},cancel:()=>{},speak:u=>setTimeout(()=>{u.onstart?.();u.onend?.();},10)}});});
 let saved,reads=0,writes=0;const errors=[];
 await context.route('https://suho-angel.vercel.app/api/community',r=>r.fulfill({status:503,body:'fixture'}));
 await context.route('https://api-suho1004.innaim.com/**',async route=>{
  const req=route.request(),path=new URL(req.url()).pathname;
  const headers={'access-control-allow-origin':'*','access-control-allow-methods':'PUT','access-control-allow-headers':'content-type,authorization','content-type':'application/json'};
  if(req.method()==='OPTIONS')return route.fulfill({status:204,headers});
  const body=req.postDataJSON();let reply;
  if(path.endsWith('/login'))reply={ret:1,user_id:42,name:'시간 검증',access_token:'fixture-only'};
  else if(path.endsWith('/validate_token'))reply={ret:1};
  else if(path.endsWith('/work_info'))reply={ret:saved?7:1,work:{work_id:2,work_name:'검증',auto_start_time:'',std_work_minutes:40,std_rest_minutes:20},process:{current_version_id:27},steps:[{step_id:1,step_name:'확인',start_ment:'확인',work_seconds:0,display_order:1}]};
  else if(path.endsWith('/work_result')){writes++;saved=body;reply={ret:1,result_id:99};}
  else if(path.endsWith('/list_work_result')){
   reads++;assert.equal(body.user_id,42);assert.equal(body.start_date,saved.work_date);assert.equal(body.end_date,saved.work_date);
   // Kiosk synchronization may replace the original ID: both times must match.
   reply={ret:1,results:[{...saved,result_id:100,actual_start_time:saved.start_time,actual_end_time:saved.end_time}]};
  }else throw Error('Unexpected API '+path);
  return route.fulfill({status:200,headers,body:JSON.stringify(reply)});
 });
 const page=await context.newPage();page.on('pageerror',e=>errors.push(e.message));
 await page.clock.setFixedTime(new Date('2026-11-30T00:30:00Z'));
 async function ready(){await page.locator('flutter-view').waitFor({timeout:60000});await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());}
 await page.goto(process.env.PWA_TEST_URL);await ready();
 for(const [i,value] of ['demo','fixture'].entries()){await page.locator('input').nth(i).click();await page.waitForTimeout(200);await page.keyboard.type(value,{delay:40});await page.keyboard.press('Tab');await page.waitForTimeout(150);}
 await page.getByRole('button',{name:'로그인',exact:true}).click();
 await page.getByRole('button',{name:'작업 시작',exact:true}).click();
 await page.getByRole('button',{name:'예',exact:true}).click();
 await page.getByText('서버 저장 근무시간',{exact:true}).waitFor({timeout:30000});
 assert.equal(writes,1);assert.equal(reads,1);
 assert.equal(await page.getByText('근무시간 확인이 필요해요',{exact:true}).count(),0);
 await page.reload();await ready();
 await page.getByText('서버 저장 근무시간',{exact:true}).waitFor({timeout:30000});
 assert.equal(writes,1);assert.equal(reads,1);
 await page.getByRole('button',{name:'근무기록 자세히 보기',exact:true}).click();
 await page.getByRole('group',{name:/서버 저장 근무시간[\s\S]*근무 시작[\s\S]*오전 9:30/}).waitFor();
 assert.deepEqual(errors,[]);
 console.log('PASS missing schedule recovers matching stored hours; replacement ID; reload and history; single submission and read-only recovery');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exit(1);});

