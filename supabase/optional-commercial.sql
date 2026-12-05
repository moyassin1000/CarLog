-- Run only on a dedicated CarLog project, after setup.sql. No production deployment performed.
create table if not exists public.carlog_ad_settings(
 id integer primary key check(id=1), enabled boolean not null default true,
 native boolean not null default true, fullscreen boolean not null default true,
 app_open boolean not null default false, reward boolean not null default true
);
insert into public.carlog_ad_settings(id) values(1) on conflict do nothing;
alter table public.carlog_ad_settings enable row level security;
grant select on public.carlog_ad_settings to anon, authenticated;
grant update on public.carlog_ad_settings to authenticated;
create policy "read public ad flags" on public.carlog_ad_settings for select to anon,authenticated using (true);
create policy "only trusted app admins can change flags" on public.carlog_ad_settings for update to authenticated
using ((select auth.jwt()->'app_metadata'->>'carlog_admin')='true')
with check ((select auth.jwt()->'app_metadata'->>'carlog_admin')='true');
