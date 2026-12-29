begin;
create function public.collective_finish_email_job(job_id uuid, token uuid, success boolean) returns boolean language plpgsql security definer set search_path='' as $$
begin
 update public.collective_outbox set sent_at=case when success then now() else null end,lease_until=case when success then null else now()+interval '15 minutes' end,lease_token=null,last_error=case when success then null else 'Delivery failed' end where id=job_id and lease_token=token and sent_at is null;
 return found;
end $$;
revoke all on function public.collective_finish_email_job(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.collective_finish_email_job(uuid,uuid,boolean) to service_role;
commit;