-- Friends social schema scenarios (docs/prd-friends-system.md Phase 2).
-- Run locally: supabase start && supabase test db
begin;
select plan(14);

insert into auth.users (id, aud, role, email)
values
  ('00000000-0000-4000-8000-00000000000a', 'authenticated', 'authenticated', 'friend-a@example.test'),
  ('00000000-0000-4000-8000-00000000000b', 'authenticated', 'authenticated', 'friend-b@example.test');

select ok(
  (select bool_and(relrowsecurity) from pg_class
    where oid in ('public.v3_mailbox_addresses'::regclass, 'public.v3_friendships'::regclass,
                  'public.v3_blocks'::regclass, 'public.v3_mail'::regclass)),
  'every social table has RLS enabled'
);

-- Act as Player A.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000000a","role":"authenticated"}', true);

select throws_ok('select count(*) from public.v3_mail', '42501', null, 'authenticated cannot read Mail directly');
select throws_ok('select count(*) from public.v3_friendships', '42501', null, 'authenticated cannot read Friendships directly');
select throws_ok('select count(*) from public.v3_mailbox_addresses', '42501', null, 'authenticated cannot read Mailbox Addresses directly');
select throws_ok('select count(*) from public.v3_blocks', '42501', null, 'authenticated cannot read Blocks directly');

create temporary table first_code on commit drop as select public.get_my_mailbox_address() as code;
grant select on first_code to authenticated;

select matches((select code from first_code), '^[0-9A-HJKMNP-TV-Z]{8}$', 'Mailbox Address is 8-character Crockford base32');
select is(public.get_my_mailbox_address(), (select code from first_code), 'repeated reads return the same active address');

create temporary table second_code on commit drop as select public.regenerate_mailbox_address() as code;
select isnt((select code from second_code), (select code from first_code), 'regeneration issues a new address');
select is(public.get_my_mailbox_address(), (select code from second_code), 'the regenerated address is now active');

reset role;
select is(
  (select count(*)::int from public.v3_mailbox_addresses
    where player_id = '00000000-0000-4000-8000-00000000000a' and retired_at is null),
  1, 'exactly one active address per Player'
);
select ok(
  (select retired_at is not null from public.v3_mailbox_addresses where code = (select code from first_code)),
  'the old address is retired and stays reserved'
);

-- Anonymous callers cannot obtain addresses.
select ok(
  not has_function_privilege('anon', 'public.get_my_mailbox_address()', 'execute')
  and not has_function_privilege('anon', 'public.regenerate_mailbox_address()', 'execute'),
  'anon cannot call Mailbox Address RPCs'
);

-- Structural invariants.
select throws_ok(
  $$insert into public.v3_friendships(player_low, player_high)
    values ('00000000-0000-4000-8000-00000000000b', '00000000-0000-4000-8000-00000000000a')$$,
  '23514', null, 'Friendship pair must be stored in canonical order'
);
select throws_ok(
  $$insert into public.v3_mail(outbox_action_id, sender_id, receiver_id, kind)
    values (gen_random_uuid(), '00000000-0000-4000-8000-00000000000a',
            '00000000-0000-4000-8000-00000000000b', 'kindred_orb')$$,
  '23514', null, 'Kindred Orb Mail requires its UTC day bucket'
);

select * from finish();
rollback;
