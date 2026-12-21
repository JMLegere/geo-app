-- Friends Outbox, Custody and Mail lifecycle scenarios
-- (docs/prd-friends-system.md AS-1..AS-10). Run: supabase test db
begin;
select plan(35);

-- Players A, B, C (C collects 100 Friends for the cap scenario), D.
insert into auth.users (id, aud, role, email) values
  ('00000000-0000-4000-8000-0000000000a1', 'authenticated', 'authenticated', 'a@example.test'),
  ('00000000-0000-4000-8000-0000000000b1', 'authenticated', 'authenticated', 'b@example.test'),
  ('00000000-0000-4000-8000-0000000000c1', 'authenticated', 'authenticated', 'c@example.test'),
  ('00000000-0000-4000-8000-0000000000d1', 'authenticated', 'authenticated', 'd@example.test');

create function pg_temp.as_player(p_player uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_player, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;

create function pg_temp.submit(p_player uuid, p_action jsonb) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.as_player(p_player);
  r := public.submit_outbox_actions(jsonb_build_array(p_action)) -> 0;
  perform set_config('role', 'postgres', true);
  return r;
end $$;

create function pg_temp.address(p_player uuid) returns text language plpgsql as $$
declare r text;
begin
  perform pg_temp.as_player(p_player);
  r := public.get_my_mailbox_address();
  perform set_config('role', 'postgres', true);
  return r;
end $$;

create function pg_temp.pack(p_player uuid) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.as_player(p_player);
  r := coalesce((select jsonb_agg(i->>'id') from jsonb_array_elements(public.fetch_v3_pack_items()->'items') i), '[]');
  perform set_config('role', 'postgres', true);
  return r;
end $$;

create function pg_temp.friendship(p_a uuid, p_b uuid) returns uuid language sql as $$
  select id from public.v3_friendships
  where player_low = least(p_a, p_b) and player_high = greatest(p_a, p_b) and ended_at is null
$$;

create function pg_temp.mint(p_player uuid, p_count int) returns jsonb language sql as $$
  select jsonb_agg(public.v3_mint_kindred_orb(p_player)) from generate_series(1, p_count)
$$;

create temporary table ids (name text primary key, value text) on commit drop;
grant all on ids to authenticated;

-- AS-1: Friend Request by Mailbox Address, then acceptance forms a Friendship.
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', '10000000-0000-4000-8000-000000000001', 'type', 'send', 'kind', 'friend_request',
    'to', lower(pg_temp.address('00000000-0000-4000-8000-0000000000a1'))))->>'status',
  'posted', 'Friend Request posts to an active Mailbox Address (case-insensitive)');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', '10000000-0000-4000-8000-000000000001', 'type', 'send', 'kind', 'friend_request',
    'to', pg_temp.address('00000000-0000-4000-8000-0000000000a1')))->>'status',
  'posted', 'replaying the same Outbox action returns the stored result');
select is((select count(*)::int from public.v3_mail where kind = 'friend_request'), 1,
  'replay creates no duplicate Mail');
insert into ids select 'request', id::text from public.v3_mail where kind = 'friend_request';
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000a1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'reply', 'mailId', (select value from ids where name = 'request'), 'accept', true))->>'status',
  'accepted', 'receiver accepts the Friend Request');
select is((select step from public.v3_friendships where id = pg_temp.friendship(
  '00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000b1'))::int, 0,
  'new Friendship starts at Step 0');
insert into ids values ('ab', pg_temp.friendship('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000b1')::text);

-- AS-2: one Kindred Orb per Friend per UTC day.
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'kindred_orb', 'friendshipId', (select value from ids where name = 'ab')))->>'status',
  'posted', 'first daily Kindred Orb posts');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'kindred_orb', 'friendshipId', (select value from ids where name = 'ab')))->>'reason',
  'daily_limit', 'second Kindred Orb the same UTC day bounces');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000a1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'reply', 'accept', true,
    'mailId', (select id from public.v3_mail where kind = 'kindred_orb' and status = 'posted')))->>'status',
  'accepted', 'receiver accepts the Kindred Orb');
select is(jsonb_array_length(pg_temp.pack('00000000-0000-4000-8000-0000000000a1')), 1,
  'accepting mints one Kindred Orb into the receiver Pack');

-- Step gates.
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000a1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'letter', 'letter', '["🦊"]',
    'friendshipId', (select value from ids where name = 'ab')))->>'reason',
  'invalid', 'emoji letters need Step 1');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000a1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'letter', 'letter', '["hello"]',
    'friendshipId', (select value from ids where name = 'ab')))->>'reason',
  'invalid', 'letters accept only curated emoji');

-- AS-3: Step proposal spends Kindred Orbs; decline refunds them.
insert into ids values ('orbs2', (select jsonb_build_array(pg_temp.pack('00000000-0000-4000-8000-0000000000a1')->>0) || pg_temp.mint('00000000-0000-4000-8000-0000000000a1', 1))::text);
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000a1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'step_proposal',
    'friendshipId', (select value from ids where name = 'ab'), 'orbItems', (select value::jsonb from ids where name = 'orbs2')))->>'status',
  'posted', 'Step 1 proposal with 2 Kindred Orbs posts');
select is(jsonb_array_length(pg_temp.pack('00000000-0000-4000-8000-0000000000a1')), 0,
  'proposed Orbs leave the proposer Pack');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'reply', 'accept', false,
    'mailId', (select id from public.v3_mail where kind = 'step_proposal' and status = 'posted')))->>'status',
  'declined', 'Friend declines the Step');
select is(jsonb_array_length(pg_temp.pack('00000000-0000-4000-8000-0000000000a1')), 2,
  'declined Step refunds the Orbs');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000a1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'step_proposal',
    'friendshipId', (select value from ids where name = 'ab'), 'orbItems', (select value::jsonb from ids where name = 'orbs2')))->>'status',
  'posted', 'proposal can be repeated');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'reply', 'accept', true,
    'mailId', (select id from public.v3_mail where kind = 'step_proposal' and status = 'posted')))->>'status',
  'accepted', 'Friend accepts the Step');
select ok(
  (select step = 1 from public.v3_friendships where id = (select value::uuid from ids where name = 'ab'))
  and jsonb_array_length(pg_temp.pack('00000000-0000-4000-8000-0000000000a1')) = 0,
  'accepted Step unlocks Step 1 and consumes the Orbs');

-- Item Mail stays off until Phase 1.3 ships.
insert into ids values ('gate', pg_temp.mint('00000000-0000-4000-8000-0000000000b1', 1)->>0);
update public.v3_friendships set step = 3 where id = (select value::uuid from ids where name = 'ab');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'letter', 'friendshipId', (select value from ids where name = 'ab'),
    'offeredItems', jsonb_build_array((select value from ids where name = 'gate'))))->>'reason',
  'not_yet_available', 'Item Mail bounces while Keeper Identification is unreleased');
-- The remaining scenarios exercise Item Mail as it will behave once enabled.
create or replace function public.v3_friends_item_mail_enabled()
returns boolean language sql immutable set search_path = '' as $$ select true $$;

-- AS-5: Exchange fails when the requested Item left Exchange Holding.
update public.v3_friendships set step = 3 where id = (select value::uuid from ids where name = 'ab');
insert into ids values ('x', pg_temp.mint('00000000-0000-4000-8000-0000000000a1', 1)->>0),
                       ('y', pg_temp.mint('00000000-0000-4000-8000-0000000000b1', 1)->>0);
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000a1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'holding_place', 'items', jsonb_build_array((select value from ids where name = 'x'))))->>'status',
  'applied', 'Item placed in Exchange Holding');
select ok(not (pg_temp.pack('00000000-0000-4000-8000-0000000000a1') ? (select value from ids where name = 'x')),
  'Exchange Holding Items are not in Pack (Item Location)');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'exchange_proposal', 'friendshipId', (select value from ids where name = 'ab'),
    'offeredItems', jsonb_build_array((select value from ids where name = 'y')),
    'requestedItems', jsonb_build_array((select value from ids where name = 'x'))))->>'status',
  'posted', 'Exchange Proposal posts');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000a1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'holding_withdraw', 'items', jsonb_build_array((select value from ids where name = 'x'))))->>'status',
  'applied', 'Item withdrawn from Exchange Holding');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000a1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'reply', 'accept', true,
    'mailId', (select id from public.v3_mail where kind = 'exchange_proposal' and status = 'posted')))->>'reason',
  'exchange_items_gone', 'acceptance fails when the requested Item is gone');
select ok(pg_temp.pack('00000000-0000-4000-8000-0000000000b1') ? (select value from ids where name = 'y'),
  'offered Item returns to the proposer');

-- AS-4: unaccepted Mail returns after 7 days.
insert into ids values ('z', pg_temp.mint('00000000-0000-4000-8000-0000000000b1', 1)->>0);
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'letter', 'friendshipId', (select value from ids where name = 'ab'),
    'offeredItems', jsonb_build_array((select value from ids where name = 'z'))))->>'status',
  'posted', 'Item Mail posts');
update public.v3_mail set expires_at = now() - interval '1 second' where status = 'posted';
select ok(public.expire_v3_mail() = 1 and pg_temp.pack('00000000-0000-4000-8000-0000000000b1') ? (select value from ids where name = 'z'),
  'expired Mail returns its Item to the sender exactly once');

-- AS-6: Block returns in-transit Mail and stops new Friend Requests.
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'letter', 'friendshipId', (select value from ids where name = 'ab'),
    'offeredItems', jsonb_build_array((select value from ids where name = 'z'))))->>'status',
  'posted', 'Item Mail in transit');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000a1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'block', 'friendshipId', (select value from ids where name = 'ab')))->>'status',
  'applied', 'Block applies');
select ok(pg_temp.pack('00000000-0000-4000-8000-0000000000b1') ? (select value from ids where name = 'z'),
  'Block returns the in-transit Item to its sender');
select ok(
  exists (select 1 from public.v3_mail where offered_items ? (select value from ids where name = 'z')
          and status = 'bounced' and return_reason = 'undeliverable'),
  'returned Mail reads as undeliverable, hiding the Block');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'friend_request',
    'to', pg_temp.address('00000000-0000-4000-8000-0000000000a1')))->>'reason',
  'undeliverable', 'blocked Player cannot send a Friend Request');

-- AS-9: Friend cap.
insert into auth.users (id, aud, role, email)
  select ('20000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid, 'authenticated', 'authenticated', 'cap' || n || '@example.test'
  from generate_series(1, 100) n;
insert into public.v3_friendships(player_low, player_high)
  select least(u, '00000000-0000-4000-8000-0000000000c1'::uuid), greatest(u, '00000000-0000-4000-8000-0000000000c1'::uuid)
  from (select ('20000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid u from generate_series(1, 100) n) s;
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000d1', jsonb_build_object(
    'id', '10000000-0000-4000-8000-0000000000d1', 'type', 'send', 'kind', 'friend_request',
    'to', pg_temp.address('00000000-0000-4000-8000-0000000000c1')))->>'status',
  'posted', 'Friend Request to a Player at the cap posts');
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000c1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'reply', 'accept', true,
    'mailId', (select id from public.v3_mail where outbox_action_id = '10000000-0000-4000-8000-0000000000d1')))->>'reason',
  'friend_cap', 'accepting beyond 100 Friends bounces with friend_cap');

-- AS-10: free-text Step 5 cannot be proposed before public release.
insert into public.v3_friendships(player_low, player_high, step)
  values (least('00000000-0000-4000-8000-0000000000b1'::uuid, '00000000-0000-4000-8000-0000000000d1'::uuid),
          greatest('00000000-0000-4000-8000-0000000000b1'::uuid, '00000000-0000-4000-8000-0000000000d1'::uuid), 4);
select is(
  pg_temp.submit('00000000-0000-4000-8000-0000000000b1', jsonb_build_object(
    'id', gen_random_uuid(), 'type', 'send', 'kind', 'step_proposal',
    'friendshipId', pg_temp.friendship('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000d1'),
    'orbItems', pg_temp.mint('00000000-0000-4000-8000-0000000000b1', 13)))->>'reason',
  'invalid', 'Step 5 proposal is rejected');

select * from finish();
rollback;
