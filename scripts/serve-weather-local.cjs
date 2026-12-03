// Node 22+: node --env-file=build/weather.env scripts/serve-weather-local.cjs 8080
// build/weather.env contains KMA_SERVICE_KEY only; build/ is ignored by Git.
const http=require('node:http'),fs=require('node:fs'),path=require('node:path');
const {createWeather,WeatherError}=require('../server/weather.cjs');
const {createBus,BusError}=require('../server/bus.cjs');
const bus=createBus();
const weather=createWeather(),root=fs.realpathSync(path.resolve(__dirname,'../build/web'));
const port=Number(process.argv[2]||8080);
if(!Number.isInteger(port)||port<1||port>65535)throw Error('Invalid port');
const types={'.html':'text/html; charset=utf-8','.js':'text/javascript; charset=utf-8','.json':'application/json','.wasm':'application/wasm','.css':'text/css','.svg':'image/svg+xml','.png':'image/png','.jpg':'image/jpeg','.ttf':'font/ttf','.otf':'font/otf'};
http.createServer(async(req,res)=>{
 res.setHeader('Cache-Control','no-store');res.setHeader('X-Content-Type-Options','nosniff');
 let u;try{u=new URL(req.url,'http://localhost');}catch{res.writeHead(400);return res.end();}
 if(u.pathname==='/api/bus'){
  res.setHeader('Content-Type','application/json');
  if(req.method!=='GET'){res.writeHead(405);return res.end();}
  try{const data=await bus.get(Object.fromEntries(u.searchParams));res.writeHead(200);return res.end(JSON.stringify(data));}
  catch(e){res.writeHead(e instanceof BusError?e.status:503);return res.end(JSON.stringify({error_code:e instanceof BusError?e.code:'BUS-UPSTREAM'}));}
 }
 if(u.pathname==='/api/weather'){
  res.setHeader('Content-Type','application/json');
  if(req.method!=='GET'){res.writeHead(405);return res.end();}
  const lat=u.searchParams.get('lat'),lon=u.searchParams.get('lon');
  if(!lat?.trim()||!lon?.trim()){res.writeHead(400);return res.end(JSON.stringify({error_code:'WX-COORDINATES'}));}
  try{const data=await weather.get(Number(lat),Number(lon),req.headers['x-weather-key']);res.writeHead(200);return res.end(JSON.stringify(data));}
  catch(e){res.writeHead(e instanceof WeatherError?e.status:503);return res.end(JSON.stringify({error_code:e instanceof WeatherError?e.code:'WX-UPSTREAM'}));}
 }
 if(!['GET','HEAD'].includes(req.method)){res.writeHead(405);return res.end();}
 let file;
 try{
  const name=decodeURIComponent(u.pathname),candidate=path.resolve(root,'.'+(name==='/'?'/index.html':name));
  if(!candidate.startsWith(root+path.sep))throw Error();
  file=fs.realpathSync(candidate);
  if(!file.startsWith(root+path.sep)||!fs.statSync(file).isFile())throw Error();
 }catch{res.writeHead(404);return res.end();}
 res.writeHead(200,{'Content-Type':types[path.extname(file)]||'application/octet-stream','Content-Length':fs.statSync(file).size});
 if(req.method==='HEAD')return res.end();
 fs.createReadStream(file).on('error',()=>res.destroy()).pipe(res);
}).listen(port,'127.0.0.1',()=>console.log(`PWA + KMA weather: http://localhost:${port} (Ctrl+C to stop)`));
