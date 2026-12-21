const {createBus,BusError}=require('../server/bus.cjs');
const {defaultRequestLog}=require('../server/request_log.cjs');
const bus=createBus();
module.exports=async(req,res)=>{
 const started=Date.now();
 res.setHeader('Cache-Control','private, no-store');
 res.setHeader('X-Content-Type-Options','nosniff');
 if(req.method!=='GET'){
  res.setHeader('Allow','GET');
  defaultRequestLog.record({method:req.method,route:'/api/bus',status:405,durationMs:Date.now()-started,errorCode:'METHOD_NOT_ALLOWED'});
  return res.status(405).end();
 }
 const mode=req.query?.mode==='stops'?'stops':req.query?.mode==='arrivals'?'arrivals':null;
 try{
  const result=await bus.get(req.query||{});
  defaultRequestLog.record({method:'GET',route:'/api/bus',action:mode,status:200,durationMs:Date.now()-started});
  return res.status(200).json(result);
 }
 catch(e){
  const status=e instanceof BusError?e.status:503;
  const code=e instanceof BusError?e.code:'BUS-UPSTREAM';
  defaultRequestLog.record({method:'GET',route:'/api/bus',action:mode,status,durationMs:Date.now()-started,errorCode:code});
  return res.status(status).json({error_code:code});
 }
};
