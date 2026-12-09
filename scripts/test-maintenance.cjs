const {chromium}=require('playwright');
const http=require('node:http');
const fs=require('node:fs');
const assert=require('node:assert/strict');
const handler=require('../api/maintenance.js');
(async()=>{
 const prior=process.env.SITE_MAINTENANCE;
 try {
  for(const [value,expected] of [['true',true],['false',false],['TRUE',false],['',false]]){
   process.env.SITE_MAINTENANCE=value;
   let result,headers={};
   handler({method:'GET'},{setHeader:(k,v)=>headers[k]=v,status(code){assert.equal(code,200);return this;},json(data){result=data;}});
   assert.deepEqual(result,{active:expected});assert.equal(headers['Cache-Control'],'private, no-store');
  }
  let code;
  handler({method:'POST'},{setHeader(){},status(c){code=c;return this;},end(){}});assert.equal(code,405);
 }finally{if(prior===undefined)delete process.env.SITE_MAINTENANCE;else process.env.SITE_MAINTENANCE=prior;}
 let mode='active';let writes=0;
 const server=http.createServer((req,res)=>{
  if(req.method!=='GET')writes++;
  if(req.url.startsWith('/api/maintenance')){res.setHeader('Cache-Control','no-store');if(mode==='error'){res.writeHead(503);res.end();}else{res.setHeader('Content-Type','application/json');res.end(JSON.stringify({active:mode==='active'}));}return;}
  const name=req.url.split('?')[0].slice(1);
  if(name==='flutter_bootstrap.js'){res.setHeader('Content-Type','text/javascript');res.end('window.appStarted=true;');return;}
  if(!['','site-entry.js','maintenance.html','maintenance.js'].includes(name)){res.writeHead(404);res.end();return;}
  res.setHeader('Content-Type',name.endsWith('.js')?'text/javascript':'text/html; charset=utf-8');
  res.end(name?fs.readFileSync('web/'+name):'<html><head><base href="/"></head><body><script src="site-entry.js" defer></script></body></html>');
 });
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 const base='http://127.0.0.1:'+server.address().port;
 let browser;
 try{
  browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH||'C:/Program Files/Google/Chrome/Application/chrome.exe',headless:true});
  const page=await browser.newPage({viewport:{width:390,height:844}});const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await page.goto(base);await page.waitForURL('**/maintenance.html');
  assert.equal(await page.evaluate(()=>window.appStarted),undefined);
  await page.evaluate(()=>localStorage.setItem('fixture-draft','preserved'));
  await page.getByRole('button',{name:'다시 확인하기'}).click();await page.getByRole('status').filter({hasText:'아직 점검 중'}).waitFor();
  mode='error';await page.getByRole('button',{name:'다시 확인하기'}).click();await page.getByRole('status').filter({hasText:'연결 상태'}).waitFor();
  assert.ok(page.url().endsWith('/maintenance.html'));
  await fs.promises.mkdir('build/maintenance-screens',{recursive:true});
  await page.screenshot({path:'build/maintenance-screens/portrait.png'});
  mode='off';await page.getByRole('button',{name:'다시 확인하기'}).click();await page.waitForFunction(()=>window.appStarted===true);
  assert.equal(await page.evaluate(()=>localStorage.getItem('fixture-draft')),'preserved');
  mode='active';await page.waitForTimeout(500);assert.equal(await page.evaluate(()=>window.appStarted),true); // already-open app is not interrupted
  mode='error';await page.reload();await page.waitForFunction(()=>window.appStarted===true);
  assert.equal(writes,0);assert.deepEqual(errors,[]);
  console.log('PASS maintenance flag, entry redirect, retry/recovery, availability failure, draft preservation and no active-session interruption');
 }finally{if(browser)await browser.close();await new Promise(resolve=>server.close(resolve));}
})().catch(e=>{console.error(e);process.exitCode=1;});
