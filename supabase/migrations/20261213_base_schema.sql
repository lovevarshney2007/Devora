create function public.is_admin()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((select auth.jwt()) -> 'app_metadata' ->> 'role' = 'admin', false);
$$;

create table public.tasks (
  user_id uuid not null references auth.users(id) on delete cascade,
  id text not null,
  title text not null,
  due date,
  start_at timestamptz,
  duration_minutes integer,
  remind_at timestamptz,
  done boolean not null default false,
  created_at timestamptz not null,
  completed_at timestamptz,
  updated_at timestamptz not null,
  deleted boolean not null default false,
  primary key (user_id, id)
);

create table public.focus_sessions (
  user_id uuid not null references auth.users(id) on delete cascade,
  id text not null,
  ended_at timestamptz not null,
  seconds integer not null,
  deleted boolean not null default false,
  primary key (user_id, id)
);

alter table public.tasks enable row level security;
alter table public.focus_sessions enable row level security;

create policy "tasks: owner all" on public.tasks for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "focus sessions: owner all" on public.focus_sessions for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

revoke all on public.tasks, public.focus_sessions from anon;
grant select, insert, update on public.tasks, public.focus_sessions to authenticated;

create table public.quiz_usage (
  user_id uuid not null references auth.users(id) on delete cascade,
  usage_date date not null,
  request_count integer not null,
  primary key (user_id, usage_date)
);

alter table public.quiz_usage enable row level security;
revoke all on public.quiz_usage from anon, authenticated;
grant select, insert, update on public.quiz_usage to service_role;

create function public.bump_quiz_usage(p_user uuid, p_limit integer)
returns boolean
language sql
set search_path = ''
as $$
  with increment as (
    insert into public.quiz_usage (user_id, usage_date, request_count)
    select p_user, (now() at time zone 'UTC')::date, 1
    where p_limit > 0
    on conflict (user_id, usage_date) do update
      set request_count = quiz_usage.request_count + 1
      where quiz_usage.request_count < p_limit
    returning 1
  )
  select exists (select 1 from increment);
$$;

revoke all on function public.bump_quiz_usage(uuid, integer) from public, anon, authenticated;
grant execute on function public.bump_quiz_usage(uuid, integer) to service_role;
