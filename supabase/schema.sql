-- IPL Fantasy League — Supabase foundation
-- Run this entire file once in Supabase SQL Editor.
-- Safe to rerun: tables/functions are idempotent and policies/triggers are recreated.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  created_at timestamptz not null default now()
);

create table if not exists public.tournaments (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 48),
  invite_code text not null unique,
  entry_fee_inr integer not null check (entry_fee_inr > 0),
  team_purse_cr numeric(10,2) not null check (team_purse_cr >= 10 and team_purse_cr <= 500),
  roster_min integer not null default 18 check (roster_min between 1 and 25),
  roster_max integer not null default 25 check (roster_max between 18 and 25),
  overseas_max integer not null default 8 check (overseas_max between 0 and 25),
  timer_seconds integer not null default 45 check (timer_seconds between 10 and 300),
  status text not null default 'registration'
    check (status in ('registration','locked','auction','completed')),
  organizer_id uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.tournament_members (
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'participant' check (role in ('organizer','participant')),
  group_name text,
  joined_at timestamptz not null default now(),
  primary key (tournament_id, user_id)
);

create table if not exists public.fantasy_teams (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  manager_user_id uuid not null references public.profiles(id),
  group_name text not null,
  name text not null,
  initial_purse_cr numeric(10,2) not null,
  spent_cr numeric(10,2) not null default 0 check (spent_cr >= 0),
  paid boolean not null default false,
  captain_player_id text,
  vice_captain_player_id text,
  created_at timestamptz not null default now(),
  unique (tournament_id, manager_user_id),
  unique (tournament_id, name),
  check (captain_player_id is null or vice_captain_player_id is null or captain_player_id <> vice_captain_player_id)
);

create table if not exists public.players (
  id text primary key,
  name text not null,
  ipl_franchise text,
  country text,
  is_overseas boolean not null default false,
  tier text not null default 'capped' check (tier in ('capped','uncapped','unclassified')),
  role text not null default 'batter' check (role in ('batter','wicketkeeper','bowler','allrounder','unclassified')),
  bowling_type text,
  classification_verified boolean not null default false,
  base_price_lakh numeric(10,2) not null default 30,
  base_price_source text not null default 'default',
  photo_url text,
  career_stats jsonb not null default '{}'::jsonb,
  stats_status text not null default 'pending_import',
  updated_at timestamptz not null default now()
);

create table if not exists public.auction_lots (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  player_id text not null references public.players(id),
  lot_number integer not null,
  base_price_cr numeric(10,2) not null,
  current_bid_cr numeric(10,2) not null,
  has_bid boolean not null default false,
  leading_team_id uuid references public.fantasy_teams(id),
  status text not null default 'live' check (status in ('live','sold','unsold')),
  started_at timestamptz not null default now(),
  expires_at timestamptz not null,
  closed_at timestamptz,
  unique (tournament_id, lot_number)
);

create table if not exists public.tournament_auction_states (
  tournament_id uuid primary key references public.tournaments(id) on delete cascade,
  active_lot_id uuid references public.auction_lots(id) on delete set null,
  last_lot_number integer not null default 0,
  updated_at timestamptz not null default now()
);

create table if not exists public.auction_bids (
  id bigint generated always as identity primary key,
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  lot_id uuid not null references public.auction_lots(id) on delete cascade,
  player_id text not null references public.players(id),
  team_id uuid not null references public.fantasy_teams(id),
  bidder_user_id uuid not null references public.profiles(id),
  amount_cr numeric(10,2) not null check (amount_cr > 0),
  created_at timestamptz not null default now()
);

create table if not exists public.squad_players (
  id bigint generated always as identity primary key,
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  team_id uuid not null references public.fantasy_teams(id),
  player_id text not null references public.players(id),
  purchase_price_cr numeric(10,2) not null,
  purchased_at timestamptz not null default now(),
  unique (tournament_id, player_id)
);

create table if not exists public.match_performances (
  id bigint generated always as identity primary key,
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  match_ref text not null,
  player_id text not null references public.players(id),
  runs integer not null default 0,
  balls integer not null default 0,
  fours integer not null default 0,
  sixes integer not null default 0,
  wickets integer not null default 0,
  maidens integer not null default 0,
  runs_conceded integer not null default 0,
  catches integer not null default 0,
  stumpings integer not null default 0,
  run_outs integer not null default 0,
  fantasy_points numeric(10,2) not null default 0,
  imported_at timestamptz not null default now(),
  unique (tournament_id, match_ref, player_id)
);

-- Keep the profile row in sync with Supabase Auth.
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'display_name', split_part(coalesce(new.email, 'Player'), '@', 1))
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
after insert on auth.users
for each row execute procedure public.handle_new_auth_user();

-- Backfill profiles if an Auth user existed before this schema was installed.
insert into public.profiles (id, display_name)
select
  u.id,
  coalesce(u.raw_user_meta_data ->> 'display_name', split_part(coalesce(u.email, 'Player'), '@', 1))
from auth.users u
on conflict (id) do nothing;

create or replace function public.is_tournament_member(p_tournament_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.tournament_members tm
    where tm.tournament_id = p_tournament_id and tm.user_id = auth.uid()
  );
$$;

create or replace function public.is_tournament_organizer(p_tournament_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.tournament_members tm
    where tm.tournament_id = p_tournament_id
      and tm.user_id = auth.uid()
      and tm.role = 'organizer'
  );
$$;

-- Create a tournament and make the signed-in user its organiser.
create or replace function public.create_tournament(
  p_name text,
  p_entry_fee_inr integer,
  p_team_purse_cr numeric
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_tournament_id uuid;
  v_invite_code text;
begin
  if v_user_id is null then raise exception 'Sign in before creating a tournament'; end if;
  if length(trim(coalesce(p_name, ''))) = 0 then raise exception 'Tournament name is required'; end if;
  if p_entry_fee_inr is null or p_entry_fee_inr < 1 then raise exception 'Entry fee must be positive'; end if;
  if p_team_purse_cr is null or p_team_purse_cr < 10 or p_team_purse_cr > 500 then raise exception 'Team purse must be between ₹10 Cr and ₹500 Cr'; end if;

  loop
    v_invite_code := upper(substr(encode(gen_random_bytes(6), 'hex'), 1, 6));
    exit when not exists (select 1 from public.tournaments where invite_code = v_invite_code);
  end loop;

  insert into public.tournaments (name, invite_code, entry_fee_inr, team_purse_cr, organizer_id)
  values (trim(p_name), v_invite_code, p_entry_fee_inr, p_team_purse_cr, v_user_id)
  returning id into v_tournament_id;

  insert into public.tournament_members (tournament_id, user_id, role)
  values (v_tournament_id, v_user_id, 'organizer');

  insert into public.tournament_auction_states (tournament_id)
  values (v_tournament_id);

  return v_tournament_id;
end;
$$;

-- Join an open tournament by invite code and create one fantasy team for this user.
create or replace function public.join_tournament(
  p_invite_code text,
  p_group_name text,
  p_team_name text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_tournament public.tournaments%rowtype;
  v_team_id uuid;
begin
  if v_user_id is null then raise exception 'Sign in before joining a tournament'; end if;
  if length(trim(coalesce(p_group_name, ''))) = 0 or length(trim(coalesce(p_team_name, ''))) = 0 then
    raise exception 'Group name and fantasy team name are required';
  end if;

  select * into v_tournament
  from public.tournaments
  where invite_code = upper(trim(coalesce(p_invite_code, '')))
  for update;

  if not found then raise exception 'Invite code not found'; end if;
  if v_tournament.status <> 'registration' then raise exception 'Registration is closed'; end if;

  if exists (
    select 1 from public.tournament_members
    where tournament_id = v_tournament.id and user_id = v_user_id
  ) then
    raise exception 'You have already joined this tournament';
  end if;

  insert into public.tournament_members (tournament_id, user_id, role, group_name)
  values (v_tournament.id, v_user_id, 'participant', trim(p_group_name));

  insert into public.fantasy_teams (
    tournament_id, manager_user_id, group_name, name, initial_purse_cr
  )
  values (
    v_tournament.id, v_user_id, trim(p_group_name), trim(p_team_name), v_tournament.team_purse_cr
  )
  returning id into v_team_id;

  return v_team_id;
end;
$$;

create or replace function public.start_tournament_auction(p_tournament_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status text;
  v_team_count integer;
begin
  if auth.uid() is null or not public.is_tournament_organizer(p_tournament_id) then
    raise exception 'Only the tournament organiser can start the auction';
  end if;

  select status into v_status from public.tournaments where id = p_tournament_id for update;
  if not found then raise exception 'Tournament not found'; end if;
  if v_status not in ('registration','locked') then raise exception 'Tournament cannot be started from its current status'; end if;

  select count(*) into v_team_count from public.fantasy_teams where tournament_id = p_tournament_id;
  if v_team_count = 0 then raise exception 'Add at least one fantasy team before starting'; end if;

  update public.tournaments set status = 'auction' where id = p_tournament_id;
end;
$$;

create or replace function public.nominate_player(
  p_tournament_id uuid,
  p_player_id text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tournament public.tournaments%rowtype;
  v_state public.tournament_auction_states%rowtype;
  v_player public.players%rowtype;
  v_lot_id uuid;
  v_lot_number integer;
  v_base_price_cr numeric(10,2);
begin
  if auth.uid() is null or not public.is_tournament_organizer(p_tournament_id) then
    raise exception 'Only the tournament organiser can nominate players';
  end if;

  select * into v_tournament from public.tournaments where id = p_tournament_id for update;
  if not found or v_tournament.status <> 'auction' then raise exception 'Auction is not active'; end if;

  select * into v_state from public.tournament_auction_states where tournament_id = p_tournament_id for update;
  if v_state.active_lot_id is not null then
    if exists (select 1 from public.auction_lots where id = v_state.active_lot_id and status = 'live') then
      raise exception 'Close the current lot before nominating another player';
    end if;
  end if;

  select * into v_player from public.players where id = p_player_id;
  if not found then raise exception 'Player not found in the player pool'; end if;
  if exists (
    select 1 from public.squad_players where tournament_id = p_tournament_id and player_id = p_player_id
  ) then raise exception 'This player has already been sold in this tournament'; end if;

  v_lot_number := v_state.last_lot_number + 1;
  v_base_price_cr := greatest(0.05, round(v_player.base_price_lakh / 100.0, 2));

  insert into public.auction_lots (
    tournament_id, player_id, lot_number, base_price_cr, current_bid_cr, expires_at
  )
  values (
    p_tournament_id, p_player_id, v_lot_number, v_base_price_cr, v_base_price_cr,
    now() + make_interval(secs => v_tournament.timer_seconds)
  )
  returning id into v_lot_id;

  update public.tournament_auction_states
  set active_lot_id = v_lot_id, last_lot_number = v_lot_number, updated_at = now()
  where tournament_id = p_tournament_id;

  return v_lot_id;
end;
$$;

-- Bids are processed in one database transaction so simultaneous clicks cannot overspend or win twice.
create or replace function public.place_bid(
  p_tournament_id uuid,
  p_team_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_state public.tournament_auction_states%rowtype;
  v_lot public.auction_lots%rowtype;
  v_team public.fantasy_teams%rowtype;
  v_player public.players%rowtype;
  v_tournament public.tournaments%rowtype;
  v_bid_amount numeric(10,2);
  v_remaining_purse numeric(10,2);
  v_squad_count integer;
  v_overseas_count integer;
  v_wk_count integer;
  v_bowl_count integer;
  v_after_count integer;
  v_need_wk integer;
  v_need_bowl integer;
  v_reserve numeric(10,2);
  v_increment numeric(10,2);
begin
  if v_user_id is null then raise exception 'Sign in before bidding'; end if;
  if not public.is_tournament_member(p_tournament_id) then raise exception 'You are not a member of this tournament'; end if;

  select * into v_state from public.tournament_auction_states
  where tournament_id = p_tournament_id for update;
  if not found or v_state.active_lot_id is null then raise exception 'There is no active player lot'; end if;

  select * into v_lot from public.auction_lots where id = v_state.active_lot_id for update;
  if not found or v_lot.status <> 'live' then raise exception 'This player lot is no longer live'; end if;
  if now() >= v_lot.expires_at then raise exception 'The bidding timer has expired'; end if;

  select * into v_tournament from public.tournaments where id = p_tournament_id;
  select * into v_team from public.fantasy_teams
  where id = p_team_id and tournament_id = p_tournament_id for update;

  if not found then raise exception 'Fantasy team not found'; end if;
  if v_team.manager_user_id <> v_user_id then raise exception 'You can only bid for your own fantasy team'; end if;
  if v_lot.leading_team_id = p_team_id then raise exception 'Another team must outbid you first'; end if;

  select * into v_player from public.players where id = v_lot.player_id;
  if exists (select 1 from public.squad_players where tournament_id = p_tournament_id and player_id = v_player.id) then
    raise exception 'This player has already been purchased';
  end if;

  if not v_lot.has_bid then
    v_bid_amount := v_lot.base_price_cr;
  else
    v_increment := case
      when v_lot.current_bid_cr < 1 then 0.05
      when v_lot.current_bid_cr < 2 then 0.10
      when v_lot.current_bid_cr < 5 then 0.20
      else 0.25
    end;
    v_bid_amount := round((v_lot.current_bid_cr + v_increment) * 100) / 100;
  end if;

  select count(*) into v_squad_count
  from public.squad_players where tournament_id = p_tournament_id and team_id = p_team_id;

  select
    count(*) filter (where p.is_overseas),
    count(*) filter (where p.role = 'wicketkeeper'),
    count(*) filter (where p.role in ('bowler','allrounder'))
  into v_overseas_count, v_wk_count, v_bowl_count
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  where sp.tournament_id = p_tournament_id and sp.team_id = p_team_id;

  if v_squad_count >= v_tournament.roster_max then raise exception 'Squad limit is % players', v_tournament.roster_max; end if;
  if v_player.is_overseas and v_overseas_count >= v_tournament.overseas_max then raise exception 'Overseas limit is % players', v_tournament.overseas_max; end if;

  v_after_count := v_squad_count + 1;
  v_need_wk := greatest(0, 1 - (v_wk_count + case when v_player.role = 'wicketkeeper' then 1 else 0 end));
  v_need_bowl := greatest(0, 5 - (v_bowl_count + case when v_player.role in ('bowler','allrounder') then 1 else 0 end));
  if v_need_wk + v_need_bowl > v_tournament.roster_max - v_after_count then
    raise exception 'This bid would leave too few squad slots to meet the wicketkeeper and bowling requirements';
  end if;

  v_reserve := greatest(
    greatest(0, v_tournament.roster_min - v_after_count),
    v_need_wk + v_need_bowl
  ) * 0.30;

  v_remaining_purse := v_team.initial_purse_cr - v_team.spent_cr;
  if v_remaining_purse - v_bid_amount < v_reserve - 0.0001 then
    raise exception 'Insufficient purse after reserving funds to complete the squad';
  end if;

  insert into public.auction_bids (
    tournament_id, lot_id, player_id, team_id, bidder_user_id, amount_cr
  )
  values (
    p_tournament_id, v_lot.id, v_player.id, p_team_id, v_user_id, v_bid_amount
  );

  update public.auction_lots
  set current_bid_cr = v_bid_amount, has_bid = true, leading_team_id = p_team_id
  where id = v_lot.id;

  return jsonb_build_object(
    'lot_id', v_lot.id,
    'player_id', v_player.id,
    'team_id', p_team_id,
    'amount_cr', v_bid_amount,
    'expires_at', v_lot.expires_at
  );
end;
$$;

-- Any tournament member can close a lot after its server-side deadline.
-- Only the organiser can force-close a lot before that deadline.
create or replace function public.close_auction_lot(
  p_tournament_id uuid,
  p_force_close boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_state public.tournament_auction_states%rowtype;
  v_lot public.auction_lots%rowtype;
  v_team public.fantasy_teams%rowtype;
  v_player public.players%rowtype;
  v_result jsonb;
begin
  if v_user_id is null or not public.is_tournament_member(p_tournament_id) then
    raise exception 'You are not a member of this tournament';
  end if;
  if p_force_close and not public.is_tournament_organizer(p_tournament_id) then
    raise exception 'Only the organiser can force-close a lot';
  end if;

  select * into v_state from public.tournament_auction_states
  where tournament_id = p_tournament_id for update;
  if not found or v_state.active_lot_id is null then raise exception 'There is no active lot'; end if;

  select * into v_lot from public.auction_lots where id = v_state.active_lot_id for update;
  if not found or v_lot.status <> 'live' then raise exception 'This lot is already closed'; end if;
  if now() < v_lot.expires_at and not p_force_close then raise exception 'The auction timer has not expired'; end if;

  select * into v_player from public.players where id = v_lot.player_id;

  if v_lot.has_bid and v_lot.leading_team_id is not null then
    select * into v_team from public.fantasy_teams where id = v_lot.leading_team_id for update;
    insert into public.squad_players (tournament_id, team_id, player_id, purchase_price_cr)
    values (p_tournament_id, v_team.id, v_player.id, v_lot.current_bid_cr);

    update public.fantasy_teams
    set spent_cr = spent_cr + v_lot.current_bid_cr
    where id = v_team.id;

    update public.auction_lots set status = 'sold', closed_at = now() where id = v_lot.id;
    v_result := jsonb_build_object(
      'status', 'sold', 'player_id', v_player.id, 'player_name', v_player.name,
      'team_id', v_team.id, 'team_name', v_team.name, 'price_cr', v_lot.current_bid_cr
    );
  else
    update public.auction_lots set status = 'unsold', closed_at = now() where id = v_lot.id;
    v_result := jsonb_build_object('status', 'unsold', 'player_id', v_player.id, 'player_name', v_player.name);
  end if;

  update public.tournament_auction_states
  set active_lot_id = null, updated_at = now()
  where tournament_id = p_tournament_id;

  return v_result;
end;
$$;

-- Row Level Security: users can read only tournaments they belong to.
alter table public.profiles enable row level security;
alter table public.tournaments enable row level security;
alter table public.tournament_members enable row level security;
alter table public.fantasy_teams enable row level security;
alter table public.players enable row level security;
alter table public.auction_lots enable row level security;
alter table public.tournament_auction_states enable row level security;
alter table public.auction_bids enable row level security;
alter table public.squad_players enable row level security;
alter table public.match_performances enable row level security;

drop policy if exists "profiles_read_own" on public.profiles;
create policy "profiles_read_own" on public.profiles
for select to authenticated using (id = auth.uid());

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "tournaments_read_members" on public.tournaments;
create policy "tournaments_read_members" on public.tournaments
for select to authenticated using (public.is_tournament_member(id));

drop policy if exists "tournaments_update_organizer" on public.tournaments;
create policy "tournaments_update_organizer" on public.tournaments
for update to authenticated using (public.is_tournament_organizer(id))
with check (public.is_tournament_organizer(id));

drop policy if exists "members_read_members" on public.tournament_members;
create policy "members_read_members" on public.tournament_members
for select to authenticated using (public.is_tournament_member(tournament_id));

drop policy if exists "teams_read_members" on public.fantasy_teams;
create policy "teams_read_members" on public.fantasy_teams
for select to authenticated using (public.is_tournament_member(tournament_id));

drop policy if exists "players_read_public" on public.players;
create policy "players_read_public" on public.players
for select to anon, authenticated using (true);

drop policy if exists "lots_read_members" on public.auction_lots;
create policy "lots_read_members" on public.auction_lots
for select to authenticated using (public.is_tournament_member(tournament_id));

drop policy if exists "auction_state_read_members" on public.tournament_auction_states;
create policy "auction_state_read_members" on public.tournament_auction_states
for select to authenticated using (public.is_tournament_member(tournament_id));

drop policy if exists "bids_read_members" on public.auction_bids;
create policy "bids_read_members" on public.auction_bids
for select to authenticated using (public.is_tournament_member(tournament_id));

drop policy if exists "squad_players_read_members" on public.squad_players;
create policy "squad_players_read_members" on public.squad_players
for select to authenticated using (public.is_tournament_member(tournament_id));

drop policy if exists "performances_read_members" on public.match_performances;
create policy "performances_read_members" on public.match_performances
for select to authenticated using (public.is_tournament_member(tournament_id));

grant select, update on public.profiles to authenticated;
grant select on public.tournaments, public.tournament_members, public.fantasy_teams,
  public.auction_lots, public.tournament_auction_states, public.auction_bids,
  public.squad_players, public.match_performances to authenticated;
grant select on public.players to anon, authenticated;

revoke all on function public.is_tournament_member(uuid) from public;
revoke all on function public.is_tournament_organizer(uuid) from public;
revoke all on function public.create_tournament(text, integer, numeric) from public;
revoke all on function public.join_tournament(text, text, text) from public;
revoke all on function public.start_tournament_auction(uuid) from public;
revoke all on function public.nominate_player(uuid, text) from public;
revoke all on function public.place_bid(uuid, uuid) from public;
revoke all on function public.close_auction_lot(uuid, boolean) from public;

grant execute on function public.is_tournament_member(uuid) to authenticated;
grant execute on function public.is_tournament_organizer(uuid) to authenticated;
grant execute on function public.create_tournament(text, integer, numeric) to authenticated;
grant execute on function public.join_tournament(text, text, text) to authenticated;
grant execute on function public.start_tournament_auction(uuid) to authenticated;
grant execute on function public.nominate_player(uuid, text) to authenticated;
grant execute on function public.place_bid(uuid, uuid) to authenticated;
grant execute on function public.close_auction_lot(uuid, boolean) to authenticated;

-- Enable Realtime for the tables needed by live tournament screens.
do $$
declare
  v_table text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach v_table in array array[
      'tournaments','tournament_members','fantasy_teams',
      'auction_lots','tournament_auction_states','auction_bids','squad_players'
    ] loop
      if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = v_table
      ) then
        execute format('alter publication supabase_realtime add table public.%I', v_table);
      end if;
    end loop;
  end if;
end;
$$;
