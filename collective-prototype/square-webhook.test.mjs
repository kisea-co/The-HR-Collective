import test from 'node:test';
import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {verifySquareSignature,createSquareHandler} from './square-webhook.mjs';
const url='https://example.invalid/webhook',secret='sandbox-test-only';
const rawBody=JSON.stringify({merchant_id:'m',event_id:'e',type:'payment.updated',data:{object:{payment:{id:'p'}}}});
const signature=createHmac('sha256',secret).update(url+rawBody).digest('base64');
test('signature binds exact body and URL',()=>{assert.equal(verifySquareSignature(rawBody,signature,url,secret),true);assert.equal(verifySquareSignature(rawBody+' ',signature,url,secret),false);assert.equal(verifySquareSignature(rawBody,signature,url+'/other',secret),false);});
test('verified mapped payment records net amount',async()=>{let record;const h=createSquareHandler({notificationUrl:url,secret,merchantId:'m',fetchPayment:async()=>({id:'p',status:'COMPLETED',order_id:'o',location_id:'l',amount_money:{amount:1000,currency:'USD'},refunded_money:{amount:200,currency:'USD'}}),findInvoiceMapping:async()=>({engagementId:'g',locationId:'l'}),recordVerifiedPayment:async r=>{record=r;}});assert.equal((await h({rawBody,signature})).status,200);assert.equal(record.netCents,800);assert.equal((await h({rawBody,signature:'bad'})).status,401);});
