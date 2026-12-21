const {createWeather,WeatherError}=require('../server/weather.cjs');
const {defaultRequestLog}=require('../server/request_log.cjs');
const weather=createWeather();
module.exports=async(req,res)=>{
 const started=Date.now();
 res.setHeader('Cache-Control','private, no-store');
 res.setHeader('X-Content-Type-Options','nosniff');
 if(req.method!=='GET'){
  defaultRequestLog.record({method:req.method,route:'/api/weather',status:405,durationMs:Date.now()-started,errorCode:'METHOD_NOT_ALLOWED'});
  return res.status(405).end();
 }
 const {lat,lon}=req.query||{};
 if(typeof lat!=='string'||typeof lon!=='string'||!lat.trim()||!lon.trim()){
  defaultRequestLog.record({method:'GET',route:'/api/weather',status:400,durationMs:Date.now()-started,errorCode:'WX-COORDINATES'});
  return res.status(400).json({error_code:'WX-COORDINATES'});
 }
 try{
  const result=await weather.get(Number(lat),Number(lon),req.headers['x-weather-key']);
  defaultRequestLog.record({method:'GET',route:'/api/weather',status:200,durationMs:Date.now()-started});
  return res.status(200).json(result);
 }
 catch(e){
  const status=e instanceof WeatherError?e.status:503;
  const code=e instanceof WeatherError?e.code:'WX-UPSTREAM';
  defaultRequestLog.record({method:'GET',route:'/api/weather',status,durationMs:Date.now()-started,errorCode:code});
  return res.status(status).json({error_code:code});
 }
};
