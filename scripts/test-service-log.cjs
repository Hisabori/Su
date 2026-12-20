// Mocked APIs only. Checks the pre-login service log page, offline banner and boot recovery.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH||'/usr/bin/chromium',headless:true,args:['--no-sandbox','--disable-dev-shm-usage']});
 try {
  const context=await browser.newContext({viewport:{width:430,height:932}});
  await require('./access-fixture.cjs')(context);
  const cors={'access-control-allow-origin':'*','access-control-allow-methods':'GET, POST, OPTIONS','access-control-allow-headers':'content-type'};
  await context.route('https://suho-angel.vercel.app/api/community',r=>r.fulfill({status:401,headers:{...cors,'content-type':'application/json'},body:JSON.stringify({message:'auth'})}));
  await context.route('https://suho-angel.vercel.app/api/maintenance',r=>r.fulfill({status:200,headers:{...cors,'content-type':'application/json'},body:'{"active":false}'}));
  await context.route('https://suho-angel.vercel.app/api/weather**',r=>r.fulfill({status:200,headers:{...cors,'content-type':'application/json'},body:'{"source":"kma"}'}));
  const page=await context.newPage(),errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  async function ready(){await page.locator('flutter-view').waitFor({timeout:60000});await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());}
  await page.goto(process.env.PWA_TEST_URL||'http://127.0.0.1:8765/');await ready();
  assert.equal(await page.evaluate(()=>window.__suhoBoot?.status),'ready');
  await page.mouse.move(210,650);await page.mouse.wheel(0,900);await page.waitForTimeout(400);
  await page.getByRole('button',{name:'서비스 로그 · 연결 점검'}).click();
  await page.getByText('구동 및 서비스 상태').waitFor();
  await page.getByText('BOOT-READY').first().waitFor();
  await page.getByRole('button',{name:'지금 서비스 연결 점검'}).click();
  await page.getByText('기기 보안 저장소').waitFor();
  await context.setOffline(true);
  await page.evaluate(()=>window.dispatchEvent(new Event('offline')));
  await page.getByText(/오프라인입니다/).waitFor();
  await context.setOffline(false);
  await page.evaluate(()=>window.dispatchEvent(new Event('online')));
  await page.getByText(/오프라인입니다/).waitFor({state:'detached'});
  assert.deepEqual(errors,[]);
  console.log('PASS boot status, service log page, health check, offline banner show/clear');
 } finally {await browser.close();}
})().catch(e=>{console.error(e);process.exit(1);});
