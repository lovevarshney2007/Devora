create table public.study_teams (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.social_profiles(user_id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 80),
  join_code uuid not null unique default gen_random_uuid(),
  weekly_target_minutes integer not null check (weekly_target_minutes between 1 and 10080)
);

create table public.study_team_members (
  team_id uuid not null references public.study_teams(id) on delete cascade,
  user_id uuid not null references public.social_profiles(user_id) on delete cascade,
  primary key (team_id, user_id)
);
create index study_team_members_user on public.study_team_members (user_id);

create table public.study_team_sheets (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.study_teams(id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  items text[] not null check (
    cardinality(items) between 1 and 100 and
    array_position(items, null) is null and
    octet_length(items::text) <= 30000
  ),
  unique (id, team_id)
);
create index study_team_sheets_team on public.study_team_sheets (team_id);

create table public.study_team_checks (
  sheet_id uuid not null,
  team_id uuid not null,
  user_id uuid not null,
  item_index integer not null,
  primary key (sheet_id, user_id, item_index),
  foreign key (sheet_id, team_id) references public.study_team_sheets(id, team_id) on delete cascade,
  foreign key (team_id, user_id) references public.study_team_members(team_id, user_id) on delete cascade
);

alter table public.study_teams enable row level security;
alter table public.study_team_members enable row level security;
alter table public.study_team_sheets enable row level security;
alter table public.study_team_checks enable row level security;
revoke all on public.study_teams, public.study_team_members,
  public.study_team_sheets, public.study_team_checks from public, anon, authenticated;

create function public.create_study_team(p_name text, p_target integer)
returns uuid language sql security definer set search_path = ''
as $$
  with created as (
    insert into public.study_teams (owner_id, name, weekly_target_minutes)
    values ((select auth.uid()), btrim(p_name), p_target)
    returning id, owner_id
  ), joined as (
    insert into public.study_team_members (team_id, user_id)
    select id, owner_id from created
    returning team_id
  )
  select team_id from joined;
$$;

create function public.join_study_team(p_code uuid)
returns boolean language sql security definer set search_path = ''
as $$
  with joined as (
    insert into public.study_team_members (team_id, user_id)
    select t.id, (select auth.uid())
    from public.study_teams t where t.join_code = p_code
    on conflict do nothing
    returning 1
  )
  select exists (select 1 from joined);
$$;

create function public.leave_study_team(p_team uuid)
returns boolean language sql security definer set search_path = ''
as $$
  with left_team as (
    delete from public.study_team_members m using public.study_teams t
    where t.id = p_team and m.team_id = t.id and m.user_id = (select auth.uid())
      and t.owner_id <> m.user_id
    returning 1
  )
  select exists (select 1 from left_team);
$$;

create function public.share_study_sheet(p_team uuid, p_title text, p_items text[])
returns boolean language sql security definer set search_path = ''
as $$
  with shared as (
    insert into public.study_team_sheets (team_id, title, items)
    select m.team_id, btrim(p_title), p_items from public.study_team_members m
    where m.team_id = p_team and m.user_id = (select auth.uid())
    returning 1
  )
  select exists (select 1 from shared);
$$;

create function public.check_study_team_item(p_sheet uuid, p_index integer, p_done boolean)
returns void language sql security definer set search_path = ''
as $$
  with permitted as (
    select s.id, s.team_id, m.user_id
    from public.study_team_sheets s
    join public.study_team_members m on m.team_id = s.team_id
    where s.id = p_sheet and m.user_id = (select auth.uid())
      and p_index between 0 and cardinality(s.items) - 1
    for key share of m
  ), marked as (
    insert into public.study_team_checks (sheet_id, team_id, user_id, item_index)
    select id, team_id, user_id, p_index from permitted where p_done
    on conflict do nothing
  )
  delete from public.study_team_checks c using permitted p
  where not p_done and c.sheet_id = p.id and c.user_id = p.user_id and c.item_index = p_index;
$$;

create function public.study_teams_overview()
returns table(id uuid, name text, join_code uuid, is_owner boolean, weekly_target_minutes integer,
  leaderboard jsonb, sheets jsonb)
language sql stable security definer set search_path = ''
as $$
  select t.id, t.name,
    case when t.owner_id = viewer.user_id then t.join_code end,
    t.owner_id = viewer.user_id, t.weekly_target_minutes,
    coalesce((
      select jsonb_agg(to_jsonb(r) order by r.minutes desc, r.username)
      from (
        select p.username, coalesce(sum(f.seconds), 0) / 60 as minutes
        from public.study_team_members m
        join public.social_profiles p on p.user_id = m.user_id
        left join public.focus_sessions f on f.user_id = m.user_id and not f.deleted
          and f.ended_at >= date_trunc('week', now(), 'UTC') and f.ended_at <= now()
        where m.team_id = t.id
        group by p.username
      ) r
    ), '[]'::jsonb),
    coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id,
        'title', s.title,
        'items', s.items,
        'checks', coalesce((
          select jsonb_agg(jsonb_build_object(
            'index', c.item_index, 'username', p.username, 'mine', c.user_id = viewer.user_id
          ))
          from public.study_team_checks c
          join public.study_team_members m on m.team_id = t.id and m.user_id = c.user_id
          join public.social_profiles p on p.user_id = c.user_id
          where c.sheet_id = s.id
        ), '[]'::jsonb)
      ) order by s.title, s.id)
      from public.study_team_sheets s where s.team_id = t.id
    ), '[]'::jsonb)
  from public.study_team_members viewer
  join public.study_teams t on t.id = viewer.team_id
  where viewer.user_id = (select auth.uid())
  order by t.name, t.id;
$$;

revoke all on function public.create_study_team(text, integer), public.join_study_team(uuid),
  public.leave_study_team(uuid), public.share_study_sheet(uuid, text, text[]),
  public.check_study_team_item(uuid, integer, boolean), public.study_teams_overview()
  from public, anon, authenticated;
grant execute on function public.create_study_team(text, integer), public.join_study_team(uuid),
  public.leave_study_team(uuid), public.share_study_sheet(uuid, text, text[]),
  public.check_study_team_item(uuid, integer, boolean), public.study_teams_overview()
  to authenticated;
