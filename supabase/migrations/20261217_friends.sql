create table public.social_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique check (username ~ '^[a-z0-9_]{3,24}$')
);

create table public.friend_requests (
  requester uuid not null references public.social_profiles(user_id) on delete cascade,
  recipient uuid not null references public.social_profiles(user_id) on delete cascade,
  accepted boolean not null default false,
  check (requester <> recipient),
  primary key (requester, recipient)
);
create unique index friend_requests_pair
  on public.friend_requests (least(requester, recipient), greatest(requester, recipient));
create index friend_requests_recipient on public.friend_requests (recipient);

alter table public.social_profiles enable row level security;
alter table public.friend_requests enable row level security;
revoke all on public.social_profiles, public.friend_requests from public, anon, authenticated;

create function public.set_social_username(p_username text)
returns void language sql security definer set search_path = ''
as $$
  insert into public.social_profiles (user_id, username)
  values ((select auth.uid()), lower(btrim(p_username)))
  on conflict (user_id) do update set username = excluded.username;
$$;

create function public.send_friend_request(p_username text)
returns boolean language sql security definer set search_path = ''
as $$
  with sent as (
    insert into public.friend_requests (requester, recipient)
    select sender.user_id, target.user_id
    from public.social_profiles sender
    cross join public.social_profiles target
    where sender.user_id = (select auth.uid())
      and target.username = lower(btrim(p_username))
      and sender.user_id <> target.user_id
    on conflict do nothing
    returning 1
  )
  select exists (select 1 from sent);
$$;

create function public.respond_to_friend_request(p_username text, p_accept boolean)
returns boolean language sql security definer set search_path = ''
as $$
  with updated as (
    update public.friend_requests r set accepted = true
    from public.social_profiles sender
    where p_accept and not r.accepted and r.requester = sender.user_id
      and sender.username = p_username and r.recipient = (select auth.uid())
    returning 1
  ), removed as (
    delete from public.friend_requests r
    using public.social_profiles other
    where not p_accept and other.username = p_username and (
      (r.requester = other.user_id and r.recipient = (select auth.uid()))
      or (r.recipient = other.user_id and r.requester = (select auth.uid()))
    )
    returning 1
  )
  select exists (select 1 from updated) or exists (select 1 from removed);
$$;

create function public.social_overview()
returns table(username text, relationship text, focus_minutes bigint)
language sql stable security definer set search_path = ''
as $$
  with viewer as (select auth.uid() as id), visible as (
    select p.user_id, p.username, 'you'::text as relationship
    from public.social_profiles p, viewer v where p.user_id = v.id
    union all
    select p.user_id, p.username,
      case when r.accepted then 'friend'
        when r.recipient = v.id then 'incoming' else 'outgoing' end
    from public.friend_requests r
    cross join viewer v
    join public.social_profiles p on p.user_id =
      case when r.requester = v.id then r.recipient else r.requester end
    where v.id in (r.requester, r.recipient)
  )
  select v.username, v.relationship,
    case when v.relationship in ('you', 'friend') then (
      select coalesce(sum(s.seconds), 0) / 60
      from public.focus_sessions s
      where s.user_id = v.user_id and not s.deleted
        and s.ended_at >= now() - interval '7 days' and s.ended_at <= now()
    ) end
  from visible v
  order by v.relationship, v.username;
$$;

revoke all on function public.set_social_username(text),
  public.send_friend_request(text), public.respond_to_friend_request(text, boolean),
  public.social_overview() from public, anon, authenticated;
grant execute on function public.set_social_username(text),
  public.send_friend_request(text), public.respond_to_friend_request(text, boolean),
  public.social_overview() to authenticated;
