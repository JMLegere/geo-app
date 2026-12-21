-- Friends Outbox submission, Item Custody, Mail lifecycle and Kindred Orb
-- (docs/prd-friends-system.md Phases 1.1-1.2, 3, 4.1, 4.3; ADR 0015 amended).
-- v3_items rows stay immutable and keep their Finder. Custody records the
-- current Keeper and Item Location of any Item that has moved; an Item with
-- no Custody row is in its Finder's Pack.

-- ---------------------------------------------------------------------------
-- Kindred Orb content
-- ---------------------------------------------------------------------------
insert into public.v3_base_items (id, category) values ('orb:kindred_orb', 'orb')
on conflict (id) do nothing;

insert into public.v3_base_item_versions (id, base_item_id, revision, publication_status, display_name)
values (md5('earthnova:base-item-version:orb:kindred_orb:1')::uuid, 'orb:kindred_orb', 1, 'draft', 'Kindred Orb')
on conflict (base_item_id, revision) do nothing;

do $publish_kindred_orb$
begin
  if exists (select 1 from public.v3_base_item_versions
             where id = md5('earthnova:base-item-version:orb:kindred_orb:1')::uuid
               and publication_status = 'draft') then
    perform public.publish_v3_base_item_version(
      'orb:kindred_orb', md5('earthnova:base-item-version:orb:kindred_orb:1')::uuid);
  end if;
end;
$publish_kindred_orb$;

-- ---------------------------------------------------------------------------
-- Custody and Outbox receipts
-- ---------------------------------------------------------------------------
create table if not exists public.v3_item_custody (
  item_id uuid primary key references public.v3_items(id) on delete restrict,
  keeper_id uuid not null references auth.users(id) on delete cascade,
  -- 'spent' is terminal: a Kindred Orb consumed by an accepted Friendship Step.
  location text not null check (location in ('pack', 'exchange_holding', 'mail', 'spent')),
  mail_id uuid references public.v3_mail(id),
  updated_at timestamptz not null default now(),
  check ((location = 'mail') = (mail_id is not null))
);
create index if not exists v3_item_custody_keeper_location
  on public.v3_item_custody(keeper_id, location);

create table if not exists public.v3_outbox_receipts (
  action_id uuid primary key,
  player_id uuid not null references auth.users(id) on delete cascade,
  result jsonb not null,
  processed_at timestamptz not null default now()
);

alter table public.v3_item_custody enable row level security;
alter table public.v3_outbox_receipts enable row level security;
revoke all on table public.v3_item_custody, public.v3_outbox_receipts from anon, authenticated;

-- Mail may hold the specific Kindred Orb Items paying for a Step proposal.
alter table public.v3_mail add column if not exists orb_items jsonb not null default '[]'::jsonb
  check (jsonb_typeof(orb_items) = 'array');

-- ---------------------------------------------------------------------------
-- Helpers (internal; no client grants)
-- ---------------------------------------------------------------------------
create or replace function public.v3_curated_emoji()
returns text[] language sql immutable set search_path = '' as $$
  select array[
    '🌿','🌸','🌻','🍄','🌲','🍁','🌊','⛰️','🌙','☀️','⭐','🌈',
    '🦊','🦉','🐢','🦋','🐝','🐟','🐦','🦌','🐾','💚','🎁','👋'
  ]::text[];
$$;

-- Moving Items between Players stays off until Keeper-aware examination and
-- Identification ship (docs/prd-friends-system.md Phase 1.3, R-8). Flip by
-- replacing this function in that migration.
create or replace function public.v3_friends_item_mail_enabled()
returns boolean language sql immutable set search_path = '' as $$ select false $$;

create or replace function public.v3_item_keeper(p_item uuid)
returns table (keeper_id uuid, location text) language sql stable set search_path = '' as $$
  select coalesce(c.keeper_id, i.user_id), coalesce(c.location, 'pack')
  from public.v3_items i
  left join public.v3_item_custody c on c.item_id = i.id
  where i.id = p_item and i.status = 'active';
$$;

create or replace function public.v3_set_custody(
  p_item uuid, p_keeper uuid, p_location text, p_mail uuid default null
) returns void language sql volatile set search_path = '' as $$
  insert into public.v3_item_custody(item_id, keeper_id, location, mail_id, updated_at)
  values (p_item, p_keeper, p_location, p_mail, now())
  on conflict (item_id) do update
    set keeper_id = excluded.keeper_id, location = excluded.location,
        mail_id = excluded.mail_id, updated_at = now();
$$;

-- True when every Item in p_items is distinct, held by p_keeper at p_location,
-- and (when p_base is given) generated from that Base Item.
create or replace function public.v3_items_held(
  p_items jsonb, p_keeper uuid, p_location text, p_base text default null
) returns boolean language sql stable set search_path = '' as $$
  select jsonb_array_length(p_items) = (select count(distinct value) from jsonb_array_elements_text(p_items))
     and not exists (
       select 1 from jsonb_array_elements_text(p_items) as e(item_id)
       left join public.v3_items i on i.id = e.item_id::uuid and i.status = 'active'
       left join public.v3_item_custody c on c.item_id = i.id
       where i.id is null
          or coalesce(c.keeper_id, i.user_id) <> p_keeper
          or coalesce(c.location, 'pack') <> p_location
          or (p_base is not null and i.base_item_id is distinct from p_base)
     );
$$;

create or replace function public.v3_move_items(
  p_items jsonb, p_keeper uuid, p_location text, p_mail uuid default null
) returns void language sql volatile set search_path = '' as $$
  select public.v3_set_custody(value::uuid, p_keeper, p_location, p_mail)
  from jsonb_array_elements_text(p_items);
$$;

create or replace function public.v3_active_friendship(p_a uuid, p_b uuid)
returns public.v3_friendships language sql stable set search_path = '' as $$
  select * from public.v3_friendships
  where player_low = least(p_a, p_b) and player_high = greatest(p_a, p_b) and ended_at is null;
$$;

create or replace function public.v3_friend_count(p_player uuid)
returns integer language sql stable set search_path = '' as $$
  select count(*)::integer from public.v3_friendships
  where (player_low = p_player or player_high = p_player) and ended_at is null;
$$;

-- Ends a posted Mail and returns everything it holds to the sender's Pack.
create or replace function public.v3_return_mail(p_mail uuid, p_status text, p_reason text)
returns void language plpgsql volatile set search_path = '' as $$
declare m public.v3_mail%rowtype;
begin
  update public.v3_mail set status = p_status, return_reason = p_reason, resolved_at = now()
    where id = p_mail and status = 'posted' returning * into m;
  if not found then return; end if;
  perform public.v3_move_items(m.offered_items, m.sender_id, 'pack');
  perform public.v3_move_items(m.orb_items, m.sender_id, 'pack');
end;
$$;

-- Returns every posted Mail between two Players (used by Unfriend and Block).
create or replace function public.v3_return_mail_between(p_a uuid, p_b uuid)
returns void language sql volatile set search_path = '' as $$
  select public.v3_return_mail(id, 'bounced', 'undeliverable') from public.v3_mail
  where status = 'posted'
    and ((sender_id = p_a and receiver_id = p_b) or (sender_id = p_b and receiver_id = p_a));
$$;

create or replace function public.v3_mint_kindred_orb(p_player uuid)
returns uuid language plpgsql volatile set search_path = '' as $$
declare version public.v3_base_item_versions%rowtype; new_id uuid;
begin
  select v.* into version from public.v3_base_items b
    join public.v3_base_item_versions v on v.id = b.current_published_version_id
    where b.id = 'orb:kindred_orb';
  insert into public.v3_items (
    user_id, definition_id, display_name, category, status,
    identification_state, base_item_id, base_item_version_id
  ) values (
    p_player, 'orb:kindred_orb', version.display_name, 'orb', 'active',
    'unidentified', version.base_item_id, version.id
  ) returning id into new_id;
  return new_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Action processors
-- ---------------------------------------------------------------------------
create or replace function public.v3_outbox_send(actor uuid, action jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare
  kind text := action->>'kind';
  letter jsonb := coalesce(action->'letter', '[]'::jsonb);
  offered jsonb := coalesce(action->'offeredItems', '[]'::jsonb);
  requested jsonb := coalesce(action->'requestedItems', '[]'::jsonb);
  orbs jsonb := coalesce(action->'orbItems', '[]'::jsonb);
  receiver uuid;
  f public.v3_friendships%rowtype;
  next_step smallint;
  cost smallint := 0;
  mail_id uuid;
  undeliverable constant jsonb := '{"status":"bounced","reason":"undeliverable"}';
begin
  if jsonb_typeof(letter) <> 'array' or jsonb_typeof(offered) <> 'array'
     or jsonb_typeof(requested) <> 'array' or jsonb_typeof(orbs) <> 'array'
     or exists (select 1 from jsonb_array_elements(letter) e
                where jsonb_typeof(e) <> 'string' or not (e #>> '{}') = any (public.v3_curated_emoji())) then
    return '{"status":"bounced","reason":"invalid"}';
  end if;

  if kind = 'friend_request' then
    select player_id into receiver from public.v3_mailbox_addresses
      where code = upper(action->>'to') and retired_at is null;
    if receiver is null or receiver = actor
       or jsonb_array_length(letter) + jsonb_array_length(offered) + jsonb_array_length(orbs) > 0
       or exists (select 1 from public.v3_blocks
                  where (blocker_id = receiver and blocked_id = actor)
                     or (blocker_id = actor and blocked_id = receiver))
       or (public.v3_active_friendship(actor, receiver)).id is not null then
      return undeliverable;
    end if;
  else
    select * into f from public.v3_friendships
      where id = (action->>'friendshipId')::uuid and ended_at is null
        and (player_low = actor or player_high = actor);
    if not found then return undeliverable; end if;
    receiver := case when f.player_low = actor then f.player_high else f.player_low end;

    if jsonb_array_length(letter) > 0 and f.step < 1 then return '{"status":"bounced","reason":"invalid"}'; end if;
    case kind
      when 'letter' then
        if jsonb_array_length(letter) + jsonb_array_length(offered) = 0
           or jsonb_array_length(requested) + jsonb_array_length(orbs) > 0
           or (jsonb_array_length(offered) > 0 and f.step < 2) then
          return '{"status":"bounced","reason":"invalid"}';
        end if;
      when 'kindred_orb' then
        if jsonb_array_length(letter) + jsonb_array_length(offered) + jsonb_array_length(requested) + jsonb_array_length(orbs) > 0 then
          return '{"status":"bounced","reason":"invalid"}';
        end if;
        if exists (select 1 from public.v3_mail
                   where sender_id = actor and receiver_id = receiver and kind = 'kindred_orb'
                     and orb_day = (now() at time zone 'utc')::date and status <> 'bounced') then
          return '{"status":"bounced","reason":"daily_limit"}';
        end if;
      when 'step_proposal' then
        next_step := f.step + 1;
        -- Step 5 (free-text letters) stays locked until public release (ADR 0014).
        cost := case next_step when 1 then 2 when 2 then 3 when 3 then 5 when 4 then 8 else null end;
        if cost is null or jsonb_array_length(orbs) <> cost
           or jsonb_array_length(offered) + jsonb_array_length(requested) > 0
           or not public.v3_items_held(orbs, actor, 'pack', 'orb:kindred_orb')
           or exists (select 1 from public.v3_mail
                      where status = 'posted' and kind = 'step_proposal'
                        and ((sender_id = actor and receiver_id = receiver)
                          or (sender_id = receiver and receiver_id = actor))) then
          return '{"status":"bounced","reason":"invalid"}';
        end if;
      when 'exchange_proposal' then
        if f.step < 3 or jsonb_array_length(requested) = 0 or jsonb_array_length(orbs) > 0
           or not public.v3_items_held(requested, receiver, 'exchange_holding') then
          return '{"status":"bounced","reason":"invalid"}';
        end if;
      else
        return '{"status":"bounced","reason":"invalid"}';
    end case;
  end if;

  if (jsonb_array_length(offered) > 0 or kind = 'exchange_proposal')
     and not public.v3_friends_item_mail_enabled() then
    return '{"status":"bounced","reason":"not_yet_available"}';
  end if;
  if not public.v3_items_held(offered, actor, 'pack') then
    return '{"status":"bounced","reason":"invalid"}';
  end if;

  insert into public.v3_mail (
    outbox_action_id, sender_id, receiver_id, kind, letter, offered_items,
    requested_items, orb_items, proposed_step, orb_cost, orb_day
  ) values (
    (action->>'id')::uuid, actor, receiver, kind, letter, offered, requested, orbs,
    next_step, cost,
    case when kind = 'kindred_orb' then (now() at time zone 'utc')::date end
  ) returning id into mail_id;
  perform public.v3_move_items(offered, actor, 'mail', mail_id);
  perform public.v3_move_items(orbs, actor, 'mail', mail_id);
  return jsonb_build_object('status', 'posted', 'mailId', mail_id);
end;
$$;

create or replace function public.v3_outbox_reply(actor uuid, action jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare
  m public.v3_mail%rowtype;
  f public.v3_friendships%rowtype;
begin
  select * into m from public.v3_mail
    where id = (action->>'mailId')::uuid and receiver_id = actor and status = 'posted'
    for update;
  if not found then return '{"status":"bounced","reason":"invalid"}'; end if;

  if not coalesce((action->>'accept')::boolean, false) then
    perform public.v3_return_mail(m.id, 'declined', 'declined');
    return '{"status":"declined"}';
  end if;

  if m.kind = 'friend_request' then
    if (public.v3_active_friendship(m.sender_id, actor)).id is null then
      if public.v3_friend_count(actor) >= 100 then
        perform public.v3_return_mail(m.id, 'declined', 'undeliverable');
        return '{"status":"bounced","reason":"friend_cap"}';
      end if;
      if public.v3_friend_count(m.sender_id) >= 100 then
        perform public.v3_return_mail(m.id, 'declined', 'undeliverable');
        return '{"status":"bounced","reason":"undeliverable"}';
      end if;
      insert into public.v3_friendships(player_low, player_high)
        values (least(m.sender_id, actor), greatest(m.sender_id, actor));
    end if;
  else
    f := public.v3_active_friendship(m.sender_id, actor);
    if f.id is null then
      perform public.v3_return_mail(m.id, 'bounced', 'undeliverable');
      return '{"status":"bounced","reason":"undeliverable"}';
    end if;
    case m.kind
      when 'kindred_orb' then
        perform public.v3_mint_kindred_orb(actor);
      when 'step_proposal' then
        if f.step + 1 <> m.proposed_step then
          perform public.v3_return_mail(m.id, 'declined', 'invalid');
          return '{"status":"bounced","reason":"invalid"}';
        end if;
        update public.v3_friendships set step = m.proposed_step where id = f.id;
        perform public.v3_move_items(m.orb_items, m.sender_id, 'spent');
      when 'exchange_proposal' then
        if not public.v3_items_held(m.requested_items, actor, 'exchange_holding') then
          perform public.v3_return_mail(m.id, 'declined', 'invalid');
          return '{"status":"bounced","reason":"exchange_items_gone"}';
        end if;
        perform public.v3_move_items(m.requested_items, m.sender_id, 'pack');
      else
        null;
    end case;
  end if;

  perform public.v3_move_items(m.offered_items, actor, 'pack');
  update public.v3_mail set status = 'accepted', resolved_at = now() where id = m.id;
  return '{"status":"accepted"}';
end;
$$;

create or replace function public.v3_outbox_holding(actor uuid, action jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare
  items jsonb := coalesce(action->'items', '[]'::jsonb);
  v_placing boolean := action->>'type' = 'holding_place';
begin
  if jsonb_typeof(items) <> 'array' or jsonb_array_length(items) = 0
     or not public.v3_items_held(items, actor, case when v_placing then 'pack' else 'exchange_holding' end) then
    return '{"status":"bounced","reason":"invalid"}';
  end if;
  perform public.v3_move_items(items, actor, case when v_placing then 'exchange_holding' else 'pack' end);
  return '{"status":"applied"}';
end;
$$;

create or replace function public.v3_outbox_end_friendship(actor uuid, action jsonb)
returns jsonb language plpgsql volatile set search_path = '' as $$
declare
  other uuid;
  f public.v3_friendships%rowtype;
  m public.v3_mail%rowtype;
begin
  if action ? 'friendshipId' then
    select * into f from public.v3_friendships
      where id = (action->>'friendshipId')::uuid and ended_at is null
        and (player_low = actor or player_high = actor);
    if found then other := case when f.player_low = actor then f.player_high else f.player_low end; end if;
  elsif action ? 'mailId' and action->>'type' = 'block' then
    -- Blocking the sender of a Friend Request, who is not yet a Friend.
    select * into m from public.v3_mail where id = (action->>'mailId')::uuid and receiver_id = actor;
    if found then other := m.sender_id; end if;
  end if;
  if other is null then return '{"status":"bounced","reason":"invalid"}'; end if;

  update public.v3_friendships set ended_at = now()
    where player_low = least(actor, other) and player_high = greatest(actor, other) and ended_at is null;
  perform public.v3_return_mail_between(actor, other);
  if action->>'type' = 'block' then
    insert into public.v3_blocks(blocker_id, blocked_id) values (actor, other)
      on conflict do nothing;
  end if;
  return '{"status":"applied"}';
end;
$$;

-- ---------------------------------------------------------------------------
-- Client entry points
-- ---------------------------------------------------------------------------
-- Processes queued Outbox actions in order. Each action is idempotent by its
-- id; an invalid action bounces without affecting the others.
create or replace function public.submit_outbox_actions(p_actions jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  action jsonb;
  v_action_id uuid;
  prior public.v3_outbox_receipts%rowtype;
  outcome jsonb;
  results jsonb := '[]'::jsonb;
begin
  if actor is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if jsonb_typeof(p_actions) <> 'array' or jsonb_array_length(p_actions) > 100 then
    raise exception 'actions must be an array of at most 100' using errcode = '22023';
  end if;

  for action in select value from jsonb_array_elements(p_actions) loop
    begin
      v_action_id := (action->>'id')::uuid;
    exception when others then
      v_action_id := null;
    end;
    if v_action_id is null then
      results := results || jsonb_build_array(jsonb_build_object('status', 'bounced', 'reason', 'invalid'));
      continue;
    end if;

    -- Serialize replays of the same action.
    perform pg_advisory_xact_lock(hashtextextended(v_action_id::text, 0));
    select * into prior from public.v3_outbox_receipts r where r.action_id = v_action_id;
    if found then
      if prior.player_id <> actor then
        outcome := '{"status":"bounced","reason":"invalid"}';
      else
        outcome := prior.result;
      end if;
    else
      begin
        outcome := case action->>'type'
          when 'send' then public.v3_outbox_send(actor, action)
          when 'reply' then public.v3_outbox_reply(actor, action)
          when 'holding_place' then public.v3_outbox_holding(actor, action)
          when 'holding_withdraw' then public.v3_outbox_holding(actor, action)
          when 'unfriend' then public.v3_outbox_end_friendship(actor, action)
          when 'block' then public.v3_outbox_end_friendship(actor, action)
          else '{"status":"bounced","reason":"invalid"}'::jsonb
        end;
      exception when invalid_text_representation or unique_violation or check_violation then
        outcome := '{"status":"bounced","reason":"invalid"}';
      end;
      insert into public.v3_outbox_receipts(action_id, player_id, result)
        values (v_action_id, actor, outcome);
    end if;
    results := results || jsonb_build_array(outcome || jsonb_build_object('id', v_action_id));
  end loop;
  return results;
end;
$$;

create or replace function public.expire_v3_mail()
returns integer language plpgsql volatile set search_path = '' as $$
declare expired integer := 0; m record;
begin
  for m in select id from public.v3_mail where status = 'posted' and expires_at <= now() for update skip locked loop
    perform public.v3_return_mail(m.id, 'expired', 'expired');
    expired := expired + 1;
  end loop;
  return expired;
end;
$$;

-- Pack is every active Item whose current Keeper is the Player and whose
-- Item Location is Pack.
create or replace function public.fetch_v3_pack_items()
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Authentication is required to fetch Pack Items' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'items', coalesce((
      select jsonb_agg(public.v3_safe_item_projection(item) order by item.acquired_at desc, item.id desc)
      from public.v3_items as item
      left join public.v3_item_custody as custody on custody.item_id = item.id
      where item.status = 'active'
        and coalesce(custody.keeper_id, item.user_id) = v_user_id
        and coalesce(custody.location, 'pack') = 'pack'
    ), '[]'::jsonb)
  );
end;
$function$;

do $schedule_mail_expiry$
begin
  perform cron.schedule('expire-v3-mail', '17 * * * *', 'select public.expire_v3_mail()');
end;
$schedule_mail_expiry$;

revoke all on function
  public.v3_curated_emoji(), public.v3_friends_item_mail_enabled(), public.v3_item_keeper(uuid),
  public.v3_set_custody(uuid, uuid, text, uuid), public.v3_items_held(jsonb, uuid, text, text),
  public.v3_move_items(jsonb, uuid, text, uuid), public.v3_active_friendship(uuid, uuid),
  public.v3_friend_count(uuid), public.v3_return_mail(uuid, text, text),
  public.v3_return_mail_between(uuid, uuid), public.v3_mint_kindred_orb(uuid),
  public.v3_outbox_send(uuid, jsonb), public.v3_outbox_reply(uuid, jsonb),
  public.v3_outbox_holding(uuid, jsonb), public.v3_outbox_end_friendship(uuid, jsonb),
  public.expire_v3_mail()
  from public, anon, authenticated;
revoke all on function public.submit_outbox_actions(jsonb) from public, anon;
grant execute on function public.submit_outbox_actions(jsonb) to authenticated;
revoke all on function public.fetch_v3_pack_items() from public, anon;
grant execute on function public.fetch_v3_pack_items() to authenticated;
