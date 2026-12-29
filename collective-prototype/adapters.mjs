// Server-only sandbox adapters. Requires Node 18+.
export function createAdapters(env, request=fetch) {
 const required=['SUPABASE_URL','SUPABASE_SERVICE_ROLE_KEY','SQUARE_ACCESS_TOKEN','RESEND_API_KEY'];
 for(const k of required) if(!env[k]) throw new Error('Missing '+k);
 const db=new URL(env.SUPABASE_URL);
 if(db.protocol!=='https:') throw new Error('HTTPS required');
 const headers={apikey:env.SUPABASE_SERVICE_ROLE_KEY,Authorization:'Bearer '+env.SUPABASE_SERVICE_ROLE_KEY,'Content-Type':'application/json'};
 async function json(url,options){const r=await request(url,options);if(!r.ok)throw new Error('Provider request failed: '+r.status);return r.json();}
 const rpc=(name,args)=>json(new URL('/rest/v1/rpc/'+name,db),{method:'POST',headers,body:JSON.stringify(args)});
 async function lookup(table,filters,select){const u=new URL('/rest/v1/'+table,db);u.searchParams.set('select',select);for(const [k,v] of Object.entries(filters))u.searchParams.set(k,'eq.'+v);u.searchParams.set('limit','2');const rows=await json(u,{headers});if(rows.length>1)throw new Error('Ambiguous record');return rows[0]??null;}
 return {
  fetchPayment:async id=>(await json('https://connect.squareupsandbox.com/v2/payments/'+encodeURIComponent(id),{headers:{Authorization:'Bearer '+env.SQUARE_ACCESS_TOKEN}})).payment,
  findInvoiceMapping:async order=>{if(!order)return null;const r=await lookup('collective_invoice_orders',{square_order_id:order},'engagement_id,square_location_id');return r?{engagementId:r.engagement_id,locationId:r.square_location_id}:null;},
  recordVerifiedPayment:async r=>rpc('collective_record_payment',{event_id:r.eventId,order_id:r.orderId,location_id:r.locationId,payment_id:r.paymentId,net_cents:r.netCents}),
  claimJobs:batch_size=>rpc('collective_claim_email_jobs',{batch_size}),
  loadEngagement:id=>lookup('collective_engagements',{id},'client_email'),
  sendEmail:({idempotencyKey,...body})=>json('https://api.resend.com/emails',{method:'POST',headers:{Authorization:'Bearer '+env.RESEND_API_KEY,'Content-Type':'application/json','Idempotency-Key':idempotencyKey},body:JSON.stringify(body)}),
  finishJob:(job_id,token)=>rpc('collective_finish_email_job',{job_id,token,success:true}),
  failJob:(job_id,token)=>rpc('collective_finish_email_job',{job_id,token,success:false})
 };
}
