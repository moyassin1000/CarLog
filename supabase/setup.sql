-- Apply manually only to a dedicated CarLog Supabase project.
create table if not exists public.carlog_backups (
 user_id uuid primary key references auth.users(id) on delete cascade,
 payload jsonb not null,
 updated_at timestamptz not null default now()
);
alter table public.carlog_backups enable row level security;
revoke all on public.carlog_backups from anon;
grant select, insert, update, delete on public.carlog_backups to authenticated;
create policy "own backups" on public.carlog_backups for all to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);
