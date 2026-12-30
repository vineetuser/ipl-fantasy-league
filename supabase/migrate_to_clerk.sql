-- IPL Fantasy League: migrate existing Supabase Auth schema to support Clerk IDs.
-- This is additive: existing Supabase Auth UUID columns and records are retained.
-- Run AFTER activating Clerk's native Supabase integration and adding the Clerk
-- domain under Supabase Authentication -> Sign In / Providers -> Third-party Auth.

begin;

-- Clerk identifiers are strings (for example, user_abc123), not UUIDs.
alter table public.tournaments
  alter column organizer_id drop not null;
alter table public.tournaments
  add column if not exists organizer_clerk_id text;

alter table public.fantasy_teams
  alter column manager_user_id drop not null;
alter table public.fantasy_teams
  add column if not exists manager_clerk_id text;
create unique index if not exists fantasy_teams_tournament_manager_clerk_uidx
  on public.fantasy_teams (tournament_id, manager_clerk_id)
  where manager_clerk_id is not null;

-- Separate text-keyed membership table avoids coercing Clerk IDs into UUID columns.
create table if not exists public.clerk_tournament_members (
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  user_id text not null,
  role text not null default 'participant' check (role in ('organizer','participant')),
  group_name text,
  joined_at timestamptz not null default now(),
  primary key (tournament_id, user_id)
);
create index if not exists clerk_tournament_members_user_idx
  on public.clerk_tournament_members (user_id);

-- Bid history keeps the legacy Supabase Auth user reference nullable and adds
-- the Clerk ID column for Clerk-authenticated bidders.
alter table public.auction_bids
  alter column bidder_user_id drop not null;
alter table public.auction_bids
  add column if not exists bidder_clerk_id text;

-- Resolve membership and organizer role from Clerk's "sub" claim.
-- Keep legacy UUID membership readable during migration.
create or replace function public.is_tournament_member(p_tournament_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    exists (
      select 1
      from public.clerk_tournament_members tm
      where tm.tournament_id = p_tournament_id
        and tm.user_id = (select auth.jwt()->>'sub')
    )
    or exists (
      select 1
      from public.tournament_members tm
      where tm.tournament_id = p_tournament_id
        and tm.user_id::text = (select auth.jwt()->>'sub')
    );
$$;

create or replace function public.is_tournament_organizer(p_tournament_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    exists (
      select 1
      from public.clerk_tournament_members tm
      where tm.tournament_id = p_tournament_id
        and tm.user_id = (select auth.jwt()->>'sub')
        and tm.role = 'organizer'
    )
    or exists (
      select 1
      from public.tournament_members tm
      where tm.tournament_id = p_tournament_id
        and tm.user_id::text = (select auth.jwt()->>'sub')
        and tm.role = 'organizer'
    );
$$;

-- Create a tournament under the Clerk user ID from the verified session token.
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
  v_user_id text := auth.jwt()->>'sub';
  v_tournament_id uuid;
  v_invite_code text;
begin
  if v_user_id is null then raise exception 'Sign in before creating a tournament'; end if;
  if length(trim(coalesce(p_name, ''))) = 0 then raise exception 'Tournament name is required'; end if;
  if p_entry_fee_inr is null or p_entry_fee_inr < 1 then raise exception 'Entry fee must be positive'; end if;
  if p_team_purse_cr is null or p_team_purse_cr < 10 or p_team_purse_cr > 500 then
    raise exception 'Team purse must be between ₹10 Cr and ₹500 Cr';
  end if;

  loop
    v_invite_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
    exit when not exists (select 1 from public.tournaments where invite_code = v_invite_code);
  end loop;

  insert into public.tournaments (
    name, invite_code, entry_fee_inr, team_purse_cr, organizer_id, organizer_clerk_id
  )
  values (trim(p_name), v_invite_code, p_entry_fee_inr, p_team_purse_cr, null, v_user_id)
  returning id into v_tournament_id;

  insert into public.clerk_tournament_members (tournament_id, user_id, role)
  values (v_tournament_id, v_user_id, 'organizer');

  insert into public.tournament_auction_states (tournament_id)
  values (v_tournament_id);

  return v_tournament_id;
end;
$$;

-- Join with invite code and create one fantasy team for this Clerk account.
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
  v_user_id text := auth.jwt()->>'sub';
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
    select 1 from public.clerk_tournament_members
    where tournament_id = v_tournament.id and user_id = v_user_id
  ) then
    raise exception 'You have already joined this tournament';
  end if;

  insert into public.clerk_tournament_members (tournament_id, user_id, role, group_name)
  values (v_tournament.id, v_user_id, 'participant', trim(p_group_name));

  insert into public.fantasy_teams (
    tournament_id, manager_user_id, manager_clerk_id, group_name, name, initial_purse_cr
  )
  values (
    v_tournament.id, null, v_user_id, trim(p_group_name), trim(p_team_name), v_tournament.team_purse_cr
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
  if (select auth.jwt()->>'sub') is null
     or not public.is_tournament_organizer(p_tournament_id) then
    raise exception 'Only the tournament organiser can start the auction';
  end if;

  select status into v_status
  from public.tournaments
  where id = p_tournament_id
  for update;

  if not found then raise exception 'Tournament not found'; end if;
  if v_status not in ('registration','locked') then
    raise exception 'Tournament cannot be started from its current status';
  end if;

  select count(*) into v_team_count
  from public.fantasy_teams where tournament_id = p_tournament_id;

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
  if (select auth.jwt()->>'sub') is null
     or not public.is_tournament_organizer(p_tournament_id) then
    raise exception 'Only the tournament organiser can nominate players';
  end if;

  select * into v_tournament
  from public.tournaments
  where id = p_tournament_id
  for update;

  if not found or v_tournament.status <> 'auction' then raise exception 'Auction is not active'; end if;

  select * into v_state
  from public.tournament_auction_states
  where tournament_id = p_tournament_id
  for update;

  if v_state.active_lot_id is not null then
    if exists (
      select 1 from public.auction_lots
      where id = v_state.active_lot_id and status = 'live'
    ) then
      raise exception 'Close the current lot before nominating another player';
    end if;
  end if;

  select * into v_player from public.players where id = p_player_id;
  if not found then raise exception 'Player not found in the player pool'; end if;
  if exists (
    select 1 from public.squad_players
    where tournament_id = p_tournament_id and player_id = p_player_id
  ) then
    raise exception 'This player has already been sold in this tournament';
  end if;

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

-- Atomic bid validation. User IDs come from the signed Clerk JWT, never from client input.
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
  v_user_id text := auth.jwt()->>'sub';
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
  if not public.is_tournament_member(p_tournament_id) then
    raise exception 'You are not a member of this tournament';
  end if;

  select * into v_state
  from public.tournament_auction_states
  where tournament_id = p_tournament_id
  for update;

  if not found or v_state.active_lot_id is null then raise exception 'There is no active player lot'; end if;

  select * into v_lot
  from public.auction_lots
  where id = v_state.active_lot_id
  for update;

  if not found or v_lot.status <> 'live' then raise exception 'This player lot is no longer live'; end if;
  if now() >= v_lot.expires_at then raise exception 'The bidding timer has expired'; end if;

  select * into v_tournament from public.tournaments where id = p_tournament_id;

  select * into v_team
  from public.fantasy_teams
  where id = p_team_id and tournament_id = p_tournament_id
  for update;

  if not found then raise exception 'Fantasy team not found'; end if;
  if coalesce(v_team.manager_clerk_id, v_team.manager_user_id::text) is distinct from v_user_id then
    raise exception 'You can only bid for your own fantasy team';
  end if;
  if v_lot.leading_team_id = p_team_id then raise exception 'Another team must outbid you first'; end if;

  select * into v_player from public.players where id = v_lot.player_id;

  if exists (
    select 1 from public.squad_players
    where tournament_id = p_tournament_id and player_id = v_player.id
  ) then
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
  from public.squad_players
  where tournament_id = p_tournament_id and team_id = p_team_id;

  select
    count(*) filter (where p.is_overseas),
    count(*) filter (where p.role = 'wicketkeeper'),
    count(*) filter (where p.role in ('bowler','allrounder'))
  into v_overseas_count, v_wk_count, v_bowl_count
  from public.squad_players sp
  join public.players p on p.id = sp.player_id
  where sp.tournament_id = p_tournament_id and sp.team_id = p_team_id;

  if v_squad_count >= v_tournament.roster_max then
    raise exception 'Squad limit is % players', v_tournament.roster_max;
  end if;
  if v_player.is_overseas and v_overseas_count >= v_tournament.overseas_max then
    raise exception 'Overseas limit is % players', v_tournament.overseas_max;
  end if;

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
    tournament_id, lot_id, player_id, team_id, bidder_user_id, bidder_clerk_id, amount_cr
  )
  values (
    p_tournament_id, v_lot.id, v_player.id, p_team_id, null, v_user_id, v_bid_amount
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
  v_user_id text := auth.jwt()->>'sub';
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

  select * into v_state
  from public.tournament_auction_states
  where tournament_id = p_tournament_id
  for update;

  if not found or v_state.active_lot_id is null then raise exception 'There is no active lot'; end if;

  select * into v_lot
  from public.auction_lots
  where id = v_state.active_lot_id
  for update;

  if not found or v_lot.status <> 'live' then raise exception 'This lot is already closed'; end if;
  if now() < v_lot.expires_at and not p_force_close then raise exception 'The auction timer has not expired'; end if;

  select * into v_player from public.players where id = v_lot.player_id;

  if v_lot.has_bid and v_lot.leading_team_id is not null then
    select * into v_team
    from public.fantasy_teams
    where id = v_lot.leading_team_id
    for update;

    insert into public.squad_players (tournament_id, team_id, player_id, purchase_price_cr)
    values (p_tournament_id, v_team.id, v_player.id, v_lot.current_bid_cr);

    update public.fantasy_teams
    set spent_cr = spent_cr + v_lot.current_bid_cr
    where id = v_team.id;

    update public.auction_lots
    set status = 'sold', closed_at = now()
    where id = v_lot.id;

    v_result := jsonb_build_object(
      'status', 'sold', 'player_id', v_player.id, 'player_name', v_player.name,
      'team_id', v_team.id, 'team_name', v_team.name, 'price_cr', v_lot.current_bid_cr
    );
  else
    update public.auction_lots
    set status = 'unsold', closed_at = now()
    where id = v_lot.id;

    v_result := jsonb_build_object('status', 'unsold', 'player_id', v_player.id, 'player_name', v_player.name);
  end if;

  update public.tournament_auction_states
  set active_lot_id = null, updated_at = now()
  where tournament_id = p_tournament_id;

  return v_result;
end;
$$;

alter table public.clerk_tournament_members enable row level security;

drop policy if exists clerk_tournament_members_read on public.clerk_tournament_members;
create policy clerk_tournament_members_read
on public.clerk_tournament_members
for select to authenticated
using (public.is_tournament_member(tournament_id));

grant select on public.clerk_tournament_members to authenticated;

-- Realtime membership updates are required by the shared tournament screens.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'clerk_tournament_members'
     ) then
    alter publication supabase_realtime add table public.clerk_tournament_members;
  end if;
end;
$$;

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

commit;
