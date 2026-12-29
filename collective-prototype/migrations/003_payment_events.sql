begin;
create table public.collective_invoice_orders(
 square_order_id text primary key,
 engagement_id uuid not null references public.collective_engagements(id),
 square_location_id text not null
);
alter table public.collective_invoice_orders enable row level security;
revoke all on public.collective_invoice_orders from anon,authenticated;
create function public.collective_record_payment(event_id text, order_id text, location_id text, payment_id text, net_cents integer) returns boolean
language plpgsql security definer set search_path='' as $$
declare eid uuid; existing_eid uuid;
begin
 if net_cents is null or net_cents<0 then raise exception 'Invalid amount'; end if;
 select engagement_id into eid from public.collective_invoice_orders where square_order_id=order_id and square_location_id=location_id;
 if eid is null then raise exception 'Unmapped order'; end if;
 perform 1 from public.collective_engagements where id=eid for update;
 insert into public.collective_events(provider,external_id,event_type) values('square',event_id,'payment_verified') on conflict(provider,external_id) do nothing;
 if not found then return false; end if;
 select engagement_id into existing_eid from public.collective_payments where provider_payment_id=payment_id;
 if existing_eid is not null and existing_eid<>eid then raise exception 'Payment mapping conflict'; end if;
 insert into public.collective_payments(engagement_id,provider_payment_id,amount_cents,currency,status) values(eid,payment_id,net_cents,'USD','verified')
 on conflict(provider_payment_id) do update set amount_cents=excluded.amount_cents,status='verified' where public.collective_payments.engagement_id=excluded.engagement_id;
 if not found then raise exception 'Payment mapping conflict'; end if;
 perform public.collective_reconcile(eid);
 update public.collective_events set processed_at=now() where provider='square' and external_id=event_id;
 return true;
end $$;
revoke all on function public.collective_record_payment(text,text,text,text,integer) from public,anon,authenticated;
grant execute on function public.collective_record_payment(text,text,text,text,integer) to service_role;
commit;