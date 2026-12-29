begin;
-- Founder roles are assigned only by trusted administrators, never by signup metadata.
create table public.collective_admins(user_id uuid primary key references auth.users(id));
alter table public.collective_admins enable row level security;
revoke all on public.collective_admins from anon,authenticated;
create function public.collective_is_admin() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.collective_admins where user_id=auth.uid()) $$;
revoke all on function public.collective_is_admin() from public,anon;
grant execute on function public.collective_is_admin() to authenticated;
create policy founder_engagement_read on public.collective_engagements for select to authenticated using(public.collective_is_admin());
create policy founder_workspace_read on public.collective_workspaces for select to authenticated using(public.collective_is_admin());
create policy founder_message_read on public.collective_workspace_messages for select to authenticated using(public.collective_is_admin());
create policy founder_message_write on public.collective_workspace_messages for insert to authenticated with check(public.collective_is_admin() and author_id=auth.uid());
create policy founder_agreement_read on public.collective_agreements for select to authenticated using(public.collective_is_admin());
create table public.collective_audit(id uuid primary key default gen_random_uuid(), actor_id uuid references auth.users(id), engagement_id uuid references public.collective_engagements(id), action text not null, created_at timestamptz not null default now());
alter table public.collective_audit enable row level security;
revoke all on public.collective_audit from anon,authenticated;
grant select on public.collective_audit to authenticated;
create policy founder_audit_read on public.collective_audit for select to authenticated using(public.collective_is_admin());
create function public.collective_create_engagement(email text, engagement_kind text, required_amount integer, agreement_text text default null) returns uuid language plpgsql security definer set search_path='' as $$
declare eid uuid; uid uuid;
begin
 if not public.collective_is_admin() then raise exception 'Forbidden'; end if;
 if email is null or length(trim(email))>254 or position('@' in email)<2 or required_amount is null or required_amount<0 then raise exception 'Invalid engagement'; end if;
 if engagement_kind='implementation' and (agreement_text is null or length(trim(agreement_text))=0) then raise exception 'Agreement required'; end if;
 select id into uid from auth.users where lower(trim(auth.users.email))=lower(trim(collective_create_engagement.email)) and email_confirmed_at is not null;
 insert into public.collective_engagements(user_id,client_email,kind,required_cents) values(uid,lower(trim(email)),engagement_kind,required_amount) returning id into eid;
 if agreement_text is not null then insert into public.collective_agreements(engagement_id,version,document_text) values(eid,1,agreement_text); end if;
 insert into public.collective_outbox(engagement_id,event_type) values(eid,'invitation');
 insert into public.collective_audit(actor_id,engagement_id,action) values(auth.uid(),eid,'created');
 return eid;
end $$;
revoke all on function public.collective_create_engagement(text,text,integer,text) from public,anon;
grant execute on function public.collective_create_engagement(text,text,integer,text) to authenticated;
alter table public.collective_outbox add column attempts integer not null default 0, add column lease_until timestamptz, add column lease_token uuid, add column last_error text;
create function public.collective_claim_email_jobs(batch_size integer default 10) returns setof public.collective_outbox language sql security definer set search_path='' as $$
 update public.collective_outbox set lease_until=now()+interval '5 minutes',lease_token=gen_random_uuid(),attempts=attempts+1 where id in (select id from public.collective_outbox where sent_at is null and attempts<8 and (lease_until is null or lease_until<now()) order by created_at limit greatest(0,least(batch_size,50)) for update skip locked) returning *;
$$;
revoke all on function public.collective_claim_email_jobs(integer) from public,anon,authenticated;
grant execute on function public.collective_claim_email_jobs(integer) to service_role;
commit;