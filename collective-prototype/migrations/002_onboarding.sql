begin;
-- Run after 001. Verified email matching only; no client-supplied identity.
create function public.collective_claim() returns integer language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); mail text; eid uuid; n integer:=0;
begin
 select email into mail from auth.users where id=uid and email_confirmed_at is not null;
 if mail is null then raise exception 'Verified email required'; end if;
 insert into public.collective_profiles(user_id) values(uid) on conflict do nothing;
 for eid in update public.collective_engagements set user_id=uid where user_id is null and lower(trim(client_email))=lower(trim(mail)) and status='pending' returning id loop
 perform public.collective_activate(eid); n:=n+1;
 end loop; return n;
end $$;
revoke all on function public.collective_claim() from public,anon;
grant execute on function public.collective_claim() to authenticated;
alter table public.collective_agreements add column signer_name text, add column consent_version text;
grant select on public.collective_agreements to authenticated;
create policy collective_agreement_read on public.collective_agreements for select to authenticated using(exists(select 1 from public.collective_engagements e where e.id=engagement_id and e.user_id=auth.uid()));
create function public.collective_sign(aid uuid, expected_version integer, typed_name text, consent boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare a public.collective_agreements%rowtype; e public.collective_engagements%rowtype;
begin
 if auth.uid() is null or consent is distinct from true or typed_name is null or length(trim(typed_name)) not between 2 and 200 then raise exception 'Signature and consent required'; end if;
 select * into a from public.collective_agreements where id=aid;
 if not found then raise exception 'Agreement unavailable'; end if;
 select * into e from public.collective_engagements where id=a.engagement_id for update;
 if e.user_id is distinct from auth.uid() or e.status<>'pending' then raise exception 'Agreement unavailable'; end if;
 select * into a from public.collective_agreements where id=aid for update;
 if a.version<>expected_version or a.signed_at is not null or a.version<>(select max(version) from public.collective_agreements where engagement_id=e.id) then raise exception 'Agreement changed or already signed'; end if;
 update public.collective_agreements set signed_by=auth.uid(),signed_at=now(),signer_name=trim(typed_name),consent_version='electronic-signature-v1' where id=aid;
 return public.collective_activate(e.id);
end $$;
revoke all on function public.collective_sign(uuid,integer,text,boolean) from public,anon;
grant execute on function public.collective_sign(uuid,integer,text,boolean) to authenticated;
-- A trusted worker must verify provider payment, invoice mapping and net refund amounts before calling.
create function public.collective_reconcile(eid uuid) returns boolean language plpgsql security definer set search_path='' as $$
declare e public.collective_engagements%rowtype; paid bigint;
begin
 select * into e from public.collective_engagements where id=eid for update;
 if not found then return false; end if;
 select coalesce(sum(amount_cents),0) into paid from public.collective_payments where engagement_id=eid and status='verified';
 if e.status='active' and paid<e.required_cents then
 update public.collective_engagements set status='suspended' where id=eid;
 insert into public.collective_outbox(engagement_id,event_type) values(eid,'payment_review') on conflict do nothing;
 return false;
 end if;
 return public.collective_activate(eid);
end $$;
revoke all on function public.collective_reconcile(uuid) from public,anon,authenticated;
grant execute on function public.collective_reconcile(uuid) to service_role;
commit;