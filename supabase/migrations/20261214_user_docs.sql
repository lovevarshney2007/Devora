-- Study hub sync: one row per sheet / subject / playlist, last write wins.
create table public.user_docs (
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('sheet','subject','playlist')),
  id text not null check (char_length(id) <= 64),
  data jsonb not null,
  updated_at timestamptz not null,
  deleted boolean not null default false,
  primary key (user_id, kind, id)
);
alter table public.user_docs enable row level security;
create policy "docs: owner all" on public.user_docs for all
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
create policy "docs: admin read" on public.user_docs for select
  using ((select public.is_admin()));
revoke all on public.user_docs from anon;

grant select, insert, update on public.user_docs to authenticated;
