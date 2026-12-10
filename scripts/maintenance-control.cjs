const PROJECT='prj_ktZmDdjPDkJuCzt2NC1LHBB10ubX';
const TEAM='team_Relow1gPP5LWr7E0T1xJtHgr';
const SITE='https://suho-angel.vercel.app';

async function changeMode(mode,{token=process.env.VERCEL_TOKEN,fetcher=fetch}={}){
 if(!['on','off','auto'].includes(mode))throw Error('Use status, on, off or auto.');
 if(!token)throw Error('VERCEL_TOKEN is required for changes. Configure it in your local environment; do not pass it as an argument.');
 async function api(path,body){
  const url=new URL(path,'https://api.vercel.com');url.searchParams.set('teamId',TEAM);
  const response=await fetcher(url.href,{method:body?'POST':'GET',headers:{Authorization:'Bearer '+token,...(body?{'Content-Type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{}),signal:AbortSignal.timeout(30000)});
  if(!response.ok)throw Error('Vercel API HTTP '+response.status+'; no credentials or provider response printed.');
  return response.json();
 }
 const live=await api('/v13/deployments/suho-angel.vercel.app');
 if(live.projectId!==PROJECT&&live.project?.id!==PROJECT)throw Error('Production project mismatch; no settings changed.');
 if((live.readyState??live.state)!=='READY')throw Error('Current production deployment is not READY.');
 await api('/v10/projects/'+PROJECT+'/env?upsert=true',{key:'SITE_MAINTENANCE_MODE',value:mode,type:'plain',target:['production']});
 let deployment;
 try{deployment=await api('/v13/deployments',{name:'suho-angel',project:PROJECT,target:'production',deploymentId:live.id});}
 catch(error){throw Error('Mode saved but redeployment failed. Existing deployment is unchanged; redeploy production to apply. '+error.message);}
 if(!deployment.id)throw Error('Mode saved but deployment ID missing; inspect Vercel deployment status.');
 return {deploymentId:deployment.id,mode};
}

async function publicStatus(fetcher=fetch){
 const response=await fetcher(SITE+'/api/maintenance?check='+Date.now(),{cache:'no-store',signal:AbortSignal.timeout(15000)});
 if(!response.ok)throw Error('Status HTTP '+response.status);
 const data=await response.json();if(typeof data.active!=='boolean')throw Error('Invalid maintenance status');
 return {active:data.active};
}

async function main(){
 const args=process.argv.slice(2),command=args[0]??'status';
 if(args.length>1||!['status','on','off','auto'].includes(command))throw Error('Usage: node scripts/maintenance-control.cjs [status|on|off|auto]');
 if(command==='status'){console.log(JSON.stringify(await publicStatus()));return;}
 const result=await changeMode(command);console.log(JSON.stringify({...result,state:'deployment_requested'}));
 // Poll only the exact deployment we created. Do not print API responses or tokens.
 const until=Date.now()+10*60*1000;
 while(Date.now()<until){
  const url='https://api.vercel.com/v13/deployments/'+encodeURIComponent(result.deploymentId)+'?teamId='+TEAM;
  const response=await fetch(url,{headers:{Authorization:'Bearer '+process.env.VERCEL_TOKEN},signal:AbortSignal.timeout(30000)});
  if(!response.ok)throw Error('Deployment status HTTP '+response.status+'; inspect Vercel.');
  const data=await response.json(),state=data.readyState??data.state;
  if(['ERROR','CANCELED','BLOCKED'].includes(state))throw Error('Deployment '+state+'; mode remains configured for future deployments.');
  if(state==='READY'){
   if(!Array.isArray(data.alias)||!data.alias.includes('suho-angel.vercel.app'))throw Error('READY but production alias not assigned; inspect Vercel before claiming applied.');
   const status=await publicStatus();
   if(command!=='auto'&&status.active!==(command==='on'))throw Error('Production flag does not match requested mode.');
   console.log(JSON.stringify({...result,state:'READY',...status}));return;
  }
  await new Promise(resolve=>setTimeout(resolve,5000));
 }
 throw Error('Deployment wait timed out; inspect '+result.deploymentId+'. Configured mode may apply when the deployment completes.');
}
if(require.main===module)main().catch(error=>{console.error(error.message);process.exitCode=1;});
module.exports={changeMode,publicStatus};
