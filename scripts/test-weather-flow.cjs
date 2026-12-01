// Uses mocked weather/work APIs; never logs into or writes to production.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const fs=require('node:fs');
(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH,headless:true,args:['--no-sandbox']});
 let debugPage;
 try {
 const context=await browser.newContext({viewport:{width:390,height:844},timezoneId:'Asia/Seoul',geolocation:{latitude:37.298,longitude:127.637},permissions:['geolocation']});
 await require('./access-fixture.cjs')(context);
 let weatherCalls=0,code=61,day=1,fail=false,personalKey=false;
 await context.route(/\/api\/weather(?:\?|$)/,async route=>{
   weatherCalls++;const req=route.request(),u=new URL(req.url());
   assert.equal(req.headers().authorization,undefined);assert.equal(u.searchParams.has('user_id'),false);
   assert.equal(req.headers()['x-weather-key'],personalKey?'mock-weather-key-1234567890':undefined);
   if(fail)return route.fulfill({status:503,headers:{'access-control-allow-origin':'*'},body:'{}'});
   await route.fulfill({status:200,headers:{'access-control-allow-origin':'*','content-type':'application/json'},body:JSON.stringify({source:'kma',current:{time:Math.floor(Date.now()/1000),temperature_2m:6.2,apparent_temperature:null,precipitation:code===61?1.5:0,wind_speed_10m:3.3,weather_code:code,is_day:day}})});
 });
 await context.route('https://api-suho1004.innaim.com/**',async route=>{
   const p=new URL(route.request().url()).pathname;let data;
   if(route.request().method()==='OPTIONS')return route.fulfill({status:204,headers:{'access-control-allow-origin':'*','access-control-allow-methods':'PUT','access-control-allow-headers':'authorization,content-type'}});
   if(p.endsWith('/login'))data={ret:1,user_id:42,name:'날씨 검증',access_token:'mock-weather-only'};
   else if(p.endsWith('/validate_token'))data={ret:1};
   else if(p.endsWith('/work_info'))data={ret:1,work:{work_id:8,work_name:'검증 업무',auto_start_time:'23:59:00',end_time:'23:59:59'},process:{current_version_id:1},steps:[{step_id:1,step_name:'확인',start_ment:'확인',work_seconds:60,display_order:1}]};
   else throw Error('Unexpected work API '+p);
   await route.fulfill({status:200,headers:{'access-control-allow-origin':'*','content-type':'application/json'},body:JSON.stringify(data)});
 });
 const page=await context.newPage();debugPage=page;const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.clock.setFixedTime(new Date('2026-11-29T00:00:00Z'));
 async function ready(){await page.locator('flutter-view').waitFor({timeout:60000});await page.evaluate(()=>document.querySelector('flt-semantics-placeholder')?.click());}
 await page.goto(process.env.PWA_TEST_URL||'http://127.0.0.1:19769/');await ready();
 for(const [i,value] of ['demo','mock-only'].entries()){await page.locator('input').nth(i).click();await page.keyboard.type(value,{delay:40});await page.keyboard.press('Tab');await page.waitForTimeout(150);}
 await page.getByRole('button',{name:'로그인',exact:true}).click();
 await page.getByText('오늘',{exact:true}).waitFor();
 await page.mouse.move(180,500);await page.mouse.wheel(0,500);await page.waitForTimeout(400);
 const location=page.getByRole('button',{name:'현재 위치 날씨',exact:true});await location.waitFor().catch(async e=>{await page.screenshot({path:'build/weather-failure.png'});console.log((await page.locator('body').innerText()).slice(0,3000));throw e});assert.equal(weatherCalls,0);
 await location.click();await page.locator('[aria-label*="비, 섭씨 6도"]').first().waitFor();assert.equal(weatherCalls,1);
 await page.locator('[aria-label*="현재 위치 주변"]').first().waitFor();
 const dir=process.env.PWA_SCREENSHOT_DIR||'build/weather-screenshots';fs.mkdirSync(dir,{recursive:true});
 await page.screenshot({path:dir+'/weather-rain.png'});
 await page.getByRole('button',{name:'날씨 설정',exact:true}).click();await page.screenshot({path:dir+'/ios-weather-options.png'});await page.getByRole('button',{name:'날씨 API 키 설정',exact:true}).click();
 const keyInput=page.locator('input').last();await keyInput.click();await page.waitForTimeout(250);await page.keyboard.press('ControlOrMeta+A');await page.keyboard.type('mock-weather-key-1234567890',{delay:40});await page.keyboard.press('Tab');await page.waitForTimeout(150);assert.equal(await keyInput.inputValue(),'mock-weather-key-1234567890');assert.equal(await keyInput.getAttribute('type'),'password');
 personalKey=true;await page.getByRole('button',{name:'적용',exact:true}).click();await page.locator('[aria-label*="비, 섭씨 6도"]').first().waitFor();
 code=71;await page.getByRole('button',{name:'새로고침',exact:true}).click();await page.locator('[aria-label*="눈, 섭씨 6도"]').first().waitFor();
 await page.getByRole('button',{name:'효과 켜짐',exact:true}).click();await page.getByRole('button',{name:'효과 꺼짐',exact:true}).waitFor();
 fail=true;await page.getByRole('button',{name:'새로고침',exact:true}).click();await page.locator('[aria-label*="날씨를 갱신하지 못했어요. 연결을 확인해 주세요."]').first().waitFor();await page.locator('[aria-label*="눈, 섭씨 6도"]').first().waitFor();fail=false;
 await page.getByRole('button',{name:'날씨 설정',exact:true}).click();await page.getByRole('button',{name:'여주',exact:true}).click();await page.locator('[aria-label*="여주"]').first().waitFor();
 personalKey=false;await page.reload();await ready();await page.getByText('오늘',{exact:true}).waitFor();await page.mouse.move(180,500);await page.mouse.wheel(0,500);await page.waitForTimeout(400);await page.locator('[aria-label*="여주"]').first().waitFor();await page.getByRole('button',{name:'효과 꺼짐',exact:true}).waitFor();
 code=0;day=0;await page.getByRole('button',{name:'새로고침',exact:true}).click();await page.locator('[aria-label*="맑은 밤, 섭씨 6도"]').first().waitFor();
 await page.emulateMedia({reducedMotion:'reduce',colorScheme:'dark'});await page.waitForTimeout(500);await page.screenshot({path:dir+'/weather-night-dark.png'});
 await page.setViewportSize({width:844,height:390});await page.screenshot({path:dir+'/weather-landscape.png'});
 await page.getByRole('button',{name:'날씨 설정',exact:true}).click();await page.getByRole('button',{name:'날씨 끄기',exact:true}).click();await page.getByRole('button',{name:'현재 위치 날씨',exact:true}).waitFor();
 assert.deepEqual(errors,[]);console.log(JSON.stringify({passed:true,weatherCalls,scenarios:['opt-in','geolocation','rain-snow-night','refresh-failure-preserves','region-reload','effects-persist','dark-reduced-motion','landscape','off','masked-key-setting','key-removed-on-reload'],productionWrites:0}));
 }catch(e){if(debugPage){await debugPage.screenshot({path:'build/weather-failure.png'});console.log(await debugPage.locator('[aria-label]').evaluateAll(es=>es.map(e=>e.getAttribute('aria-label'))));}throw e;}finally{await browser.close();}
})().catch(e=>{console.error(e);process.exit(1)});
