import {createAdapters} from './adapters.mjs';
import {createSquareHandler} from './square-webhook.mjs';
import {deliverEmailJobs} from './email-worker.mjs';
import {timingSafeEqual} from 'node:crypto';
export function createApi(env,request=fetch){
 const adapters=createAdapters(env,request);
 const square=createSquareHandler({...adapters,notificationUrl:env.SQUARE_WEBHOOK_URL,secret:env.SQUARE_WEBHOOK_SIGNATURE_KEY,merchantId:env.SQUARE_MERCHANT_ID});
 function authorized(value){const a=Buffer.from(value||''),b=Buffer.from('Bearer '+(env.CRON_SECRET||''));return Boolean(env.CRON_SECRET)&&a.length===b.length&&timingSafeEqual(a,b);}
 return async function handle(req){
  const path=new URL(req.url).pathname;
  try{
   if(path==='/api/square-webhook'&&req.method==='POST'){
    const rawBody=await req.text();if(Buffer.byteLength(rawBody)>1048576)return new Response(null,{status:413});
    const result=await square({rawBody,signature:req.headers.get('x-square-hmacsha256-signature')});
    return new Response(null,{status:result.status});
   }
   if(path==='/api/email-jobs'&&req.method==='POST'){
    if(!authorized(req.headers.get('authorization')))return new Response(null,{status:401});
    const count=await deliverEmailJobs({...adapters,appUrl:env.COLLECTIVE_APP_URL,from:env.COLLECTIVE_EMAIL_FROM});
    return Response.json({count});
   }
   return new Response(null,{status:404});
  }catch{return new Response(null,{status:503});}
 };
}
