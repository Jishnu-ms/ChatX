-- Dedicated Free project only. No public or signed object links.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('chatx','chatx',false,4194304,array['image/jpeg','audio/mp4','application/pdf','video/mp4']);
create policy chatx_no_direct_access on storage.objects as restrictive for all
to anon, authenticated using (bucket_id <> 'chatx') with check (bucket_id <> 'chatx');

create table public.chatx_devices (
 token text primary key, uid text not null, updated timestamptz default now() not null
);
create index on public.chatx_devices(uid);
create table public.chatx_events (id text primary key, created timestamptz default now());
create table public.chatx_usage (id text primary key, amount bigint not null, updated timestamptz default now());
alter table public.chatx_devices enable row level security;
alter table public.chatx_events enable row level security;
alter table public.chatx_usage enable row level security;
create policy chatx_server_devices on public.chatx_devices for all to service_role using (true) with check (true);
create policy chatx_server_events on public.chatx_events for all to service_role using (true) with check (true);
create policy chatx_server_usage on public.chatx_usage for all to service_role using (true) with check (true);
revoke all on public.chatx_devices,public.chatx_events,public.chatx_usage from public,anon,authenticated;
grant all on public.chatx_devices,public.chatx_events,public.chatx_usage to service_role;
create function public.chatx_reserve(k text, n bigint, cap bigint) returns boolean language plpgsql
set search_path='' as $$
declare total bigint;
begin
 if n<1 or n>cap then return false; end if;
 insert into public.chatx_usage as u(id,amount) values (k,n)
 on conflict(id) do update set amount=u.amount+n,updated=now() where u.amount+n<=cap
 returning amount into total;
 return total is not null;
end $$;
revoke all on function public.chatx_reserve(text,bigint,bigint) from public,anon,authenticated;
grant execute on function public.chatx_reserve(text,bigint,bigint) to service_role;
-- These rows contain only metering, deduplication and inactive device data.
-- Schedule the statements with pg_cron on a dedicated project if enabled.
create function public.chatx_housekeeping() returns void language sql set search_path='' as $$
 delete from public.chatx_events where created<now()-interval '2 days';
 delete from public.chatx_usage where updated<now()-interval '35 days' and id not like 'stored:%';
 delete from public.chatx_devices where updated<now()-interval '60 days';
$$;
revoke all on function public.chatx_housekeeping() from public,anon,authenticated;
