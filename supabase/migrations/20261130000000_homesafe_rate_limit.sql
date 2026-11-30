-- Rate-limit counters for the HomeSafe browser-version assistant proxy.
-- Keys: 'v:<salted ip hash>' (per visitor per day) and 'all:<yyyy-mm-dd>'
-- (whole site per day). No IPs, messages or answers are stored.
create table if not exists public.homesafe_usage (
  key text primary key,
  count integer not null default 0,
  updated_at timestamptz not null default now()
);

-- Only the service role (the edge function) may touch it.
alter table public.homesafe_usage enable row level security;
revoke all on public.homesafe_usage from anon, authenticated;

create or replace function public.homesafe_bump(p_key text)
returns integer
language sql
security definer
set search_path = public
as $$
  insert into public.homesafe_usage (key, count, updated_at)
  values (p_key, 1, now())
  on conflict (key) do update set count = homesafe_usage.count + 1, updated_at = now()
  returning count;
$$;

revoke execute on function public.homesafe_bump(text) from public, anon, authenticated;
grant execute on function public.homesafe_bump(text) to service_role;

-- Old counters are useless after a day; keep the table small.
create or replace function public.homesafe_cleanup()
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.homesafe_usage where updated_at < now() - interval '2 days';
$$;
revoke execute on function public.homesafe_cleanup() from public, anon, authenticated;
grant execute on function public.homesafe_cleanup() to service_role;
