import { createHmac, timingSafeEqual } from 'node:crypto';

export function verifySquareSignature(rawBody, signature, notificationUrl, secret) {
  if (!signature || !notificationUrl || !secret || typeof rawBody !== 'string') return false;
  const expected = createHmac('sha256', secret).update(notificationUrl + rawBody).digest();
  const actual = Buffer.from(signature, 'base64');
  return actual.length === expected.length && timingSafeEqual(actual, expected);
}

// Dependencies must be trusted server adapters, never browser-supplied.
export function createSquareHandler({ notificationUrl, secret, merchantId, fetchPayment, findInvoiceMapping, recordVerifiedPayment }) {
  return async ({ rawBody, signature }) => {
    if (!verifySquareSignature(rawBody, signature, notificationUrl, secret)) return { status: 401 };
    let event;
    try { event = JSON.parse(rawBody); } catch { return { status: 400 }; }
    if (event.merchant_id !== merchantId || !event.event_id) return { status: 403 };
    if (!['payment.created','payment.updated'].includes(event.type)) return { status: 200, ignored: true };
    const id = event.data?.object?.payment?.id;
    if (!id) return { status: 400 };
    // Fetch current provider state rather than trusting the event snapshot.
    const p = await fetchPayment(id);
    if (p.id !== id || p.status !== 'COMPLETED') return { status: 200, ignored: true };
    const mapping = await findInvoiceMapping(p.order_id);
    if (!mapping || mapping.locationId !== p.location_id) return { status: 200, ignored: true };
    const gross = p.amount_money?.amount;
    const refunded = p.refunded_money?.amount ?? 0;
    if (p.amount_money?.currency !== 'USD' || (p.refunded_money && p.refunded_money.currency !== 'USD') || !Number.isSafeInteger(gross) || !Number.isSafeInteger(refunded) || refunded < 0 || gross < refunded) return { status: 422 };
    // Adapter must atomically deduplicate event IDs, upsert payment and reconcile.
    await recordVerifiedPayment({ eventId: event.event_id, engagementId: mapping.engagementId, paymentId: id, orderId: p.order_id, locationId: p.location_id, netCents: gross-refunded, currency: 'USD' });
    return { status: 200 };
  };
}
