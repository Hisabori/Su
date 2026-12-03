const {createBus,BusError}=require('../server/bus.cjs');
const bus=createBus();
module.exports=async(req,res)=>{
 res.setHeader('Cache-Control','private, no-store');
 res.setHeader('X-Content-Type-Options','nosniff');
 if(req.method!=='GET'){res.setHeader('Allow','GET');return res.status(405).end();}
 try{return res.status(200).json(await bus.get(req.query||{}));}
 catch(e){return res.status(e instanceof BusError?e.status:503).json({error_code:e instanceof BusError?e.code:'BUS-UPSTREAM'});}
};
