const {createWeather,WeatherError}=require('../server/weather.cjs');
const weather=createWeather();
module.exports=async(req,res)=>{
 res.setHeader('Cache-Control','private, no-store');
 res.setHeader('X-Content-Type-Options','nosniff');
 if(req.method!=='GET')return res.status(405).end();
 const {lat,lon}=req.query||{};
 if(typeof lat!=='string'||typeof lon!=='string'||!lat.trim()||!lon.trim())return res.status(400).json({error_code:'WX-COORDINATES'});
 try{return res.status(200).json(await weather.get(Number(lat),Number(lon),req.headers['x-weather-key']));}
 catch(e){return res.status(e instanceof WeatherError?e.status:503).json({error_code:e instanceof WeatherError?e.code:'WX-UPSTREAM'});}
};
