import { createHash } from 'node:crypto';
// All adapters run on the server. No credentials or agreement text in emails.
export async function deliverEmailJobs({claimJobs,loadEngagement,sendEmail,finishJob,failJob,appUrl,from}) {
 const base=new URL(appUrl);
 if(base.protocol!=='https:') throw new Error('HTTPS required');
 const jobs=await claimJobs(10);
 for(const job of jobs){
  try{
   const e=await loadEngagement(job.engagement_id);
   if(!e) throw new Error('Missing engagement');
   const link=new URL('/?onboarding=1',base).href;
   const templates={
    invitation:['consider this your invitation.','Your Kisea & Co. client account is ready to set up. Sign in or register using this email address.'],
    activated:['vision meets execution.','Your engagement is active. Sign in to access your workspace.'],
    payment_review:['an update on your engagement.','Your payment status needs review. Sign in for details or contact Kisea & Co.']
   };
   const template=templates[job.event_type];
   if(!template) throw new Error('Unknown event');
   await sendEmail({from,to:[e.client_email],subject:template[0],text:template[1]+'\n\n'+link,idempotencyKey:createHash('sha256').update('collective:'+job.id).digest('hex')});
   await finishJob(job.id,job.lease_token);
  }catch(error){await failJob(job.id,job.lease_token,'Email job failed');}
 }
 return jobs.length;
}
