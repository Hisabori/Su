// Starts and owns its local server; all business API calls in these tests are mocked.
const {spawn}=require('node:child_process');
const path=require('node:path');
const fs=require('node:fs');
const root=path.resolve(__dirname,'..'),port=19775;
const env={...process.env,PWA_TEST_URL:`http://localhost:${port}/`};
if(env.PWA_SCREENSHOT_DIR)fs.mkdirSync(env.PWA_SCREENSHOT_DIR,{recursive:true});
const server=spawn(process.execPath,['scripts/serve-weather-local.cjs',String(port)],{cwd:root,env,stdio:'inherit',windowsHide:true});
async function main(){
 try{
  let ready=false;
  for(let attempt=0;attempt<40;attempt++){
   try{if((await fetch(env.PWA_TEST_URL,{signal:AbortSignal.timeout(1000)})).ok){ready=true;break;}}catch{}
   await new Promise(resolve=>setTimeout(resolve,250));
  }
  if(!ready)throw Error('Local browser test server unavailable');
  const allowed=new Set(['test-pwa.cjs','test-passkey-vault.cjs','test-passkey-flow.cjs','test-auto-login-flow.cjs','test-work-status-flow.cjs']);
  for(const name of (process.env.PWA_SUITE ? process.env.PWA_SUITE.split(',') : ['test-pwa.cjs','test-passkey-vault.cjs','test-passkey-flow.cjs','test-auto-login-flow.cjs','test-work-status-flow.cjs'])){
   if(!allowed.has(name))throw Error('Unknown browser test suite');
   const code=await new Promise((resolve,reject)=>{
    const child=spawn(process.execPath,[`scripts/${name}`],{cwd:root,env,stdio:'inherit',windowsHide:true});
    child.once('error',reject);child.once('exit',resolve);
   });
   if(code!==0)throw Error(`${name} failed (${code})`);
   console.log(`PASS suite: ${name}`);
  }
 }finally{server.kill();}
}
main().catch(error=>{console.error(error.message);process.exitCode=1;});
