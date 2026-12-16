create table public.study_materials (
  id uuid primary key default gen_random_uuid(),
  submitted_by uuid default auth.uid() references auth.users(id) on delete set null,
  branch text not null check (char_length(btrim(branch)) between 1 and 80),
  semester smallint not null check (semester between 1 and 8),
  subject text not null check (char_length(btrim(subject)) between 1 and 100),
  title text not null check (char_length(btrim(title)) between 1 and 160),
  url text not null check (char_length(url) <= 2048 and url ~ '^https://[^[:space:]]+$'),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now()
);

alter table public.study_materials enable row level security;

create policy "materials: read approved" on public.study_materials
  for select to anon, authenticated using (status = 'approved');
create policy "materials: read submissions" on public.study_materials
  for select to authenticated
  using (submitted_by = (select auth.uid()) or (select public.is_admin()));
create policy "materials: submit own pending" on public.study_materials
  for insert to authenticated
  with check (submitted_by = (select auth.uid()) and status = 'pending');
create policy "materials: moderate" on public.study_materials
  for update to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

revoke all on public.study_materials from public, anon, authenticated;
grant select (id, branch, semester, subject, title, url, status, created_at)
  on public.study_materials to anon, authenticated;
grant insert (branch, semester, subject, title, url) on public.study_materials
  to authenticated;
grant update (status) on public.study_materials to authenticated;
