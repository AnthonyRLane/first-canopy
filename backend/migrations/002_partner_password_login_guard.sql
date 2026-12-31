begin;
create schema if not exists private;
create table private.partner_login_attempts (
 bucket text primary key,
 window_started timestamptz not null default now(),
 attempts integer not null default 1
);
alter table private.partner_login_attempts enable row level security;
revoke all on private.partner_login_attempts from public,anon,authenticated;
create function public.partner_take_login_attempt(p_client text) returns boolean
language plpgsql security definer set search_path='' as $$
declare bucket_key text; used integer; allowed boolean=true;
begin
 if p_client is null or p_client !~ '^[a-f0-9]{64}$' then return false; end if;
 -- Update the global bucket before the client bucket to keep lock order consistent.
 foreach bucket_key in array array['global',p_client] loop
  insert into private.partner_login_attempts as a(bucket) values(bucket_key)
  on conflict(bucket) do update set
   attempts=case when a.window_started<now()-interval '10 minutes' then 1 else a.attempts+1 end,
   window_started=case when a.window_started<now()-interval '10 minutes' then now() else a.window_started end
  returning attempts into used;
  if used>(case when bucket_key='global' then 120 else 20 end) then allowed=false; end if;
 end loop;
 delete from private.partner_login_attempts where window_started<now()-interval '1 day';
 return allowed;
end $$;
revoke all on function public.partner_take_login_attempt(text) from public,anon,authenticated;
grant execute on function public.partner_take_login_attempt(text) to service_role;
commit;
