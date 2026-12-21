-- Friends system social schema (docs/prd-friends-system.md Phase 2, issue #617).
-- Friendship, Mailbox Address, Mail and Block are server-owned shared-world
-- state (ADR 0012, ADR 0013). Tables are reachable only through security
-- definer RPCs that derive the actor from auth.uid().

create table if not exists public.v3_mailbox_addresses (
  code text primary key
    check (code ~ '^[0-9A-HJKMNP-TV-Z]{8}$'),
  player_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  retired_at timestamptz
);
-- One active Mailbox Address per Player; retired codes stay reserved forever.
create unique index if not exists v3_mailbox_addresses_one_active
  on public.v3_mailbox_addresses(player_id) where retired_at is null;

create table if not exists public.v3_friendships (
  id uuid primary key default gen_random_uuid(),
  player_low uuid not null references auth.users(id) on delete cascade,
  player_high uuid not null references auth.users(id) on delete cascade,
  step smallint not null default 0 check (step between 0 and 5),
  formed_at timestamptz not null default now(),
  ended_at timestamptz,
  check (player_low < player_high)
);
-- Ended Friendships are retained as history; at most one active per pair.
create unique index if not exists v3_friendships_one_active_pair
  on public.v3_friendships(player_low, player_high) where ended_at is null;
create index if not exists v3_friendships_active_high
  on public.v3_friendships(player_high) where ended_at is null;

create table if not exists public.v3_blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

create table if not exists public.v3_mail (
  id uuid primary key default gen_random_uuid(),
  -- The sender's Outbox action identity; reposting the same action is a no-op.
  outbox_action_id uuid not null unique,
  sender_id uuid not null references auth.users(id) on delete cascade,
  receiver_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in (
    'friend_request', 'letter', 'kindred_orb', 'step_proposal', 'exchange_proposal'
  )),
  letter jsonb not null default '[]'::jsonb check (jsonb_typeof(letter) = 'array'),
  offered_items jsonb not null default '[]'::jsonb check (jsonb_typeof(offered_items) = 'array'),
  requested_items jsonb not null default '[]'::jsonb check (jsonb_typeof(requested_items) = 'array'),
  proposed_step smallint check (proposed_step between 1 and 5),
  orb_cost smallint not null default 0 check (orb_cost >= 0),
  -- UTC day bucket for the one-Kindred-Orb-per-Friend-per-day rule.
  orb_day date,
  status text not null default 'posted'
    check (status in ('posted', 'accepted', 'declined', 'expired', 'bounced')),
  return_reason text check (return_reason in ('declined', 'expired', 'undeliverable', 'invalid')),
  posted_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  resolved_at timestamptz,
  check (sender_id <> receiver_id),
  check ((kind = 'kindred_orb') = (orb_day is not null)),
  check ((kind = 'step_proposal') = (proposed_step is not null)),
  check ((status = 'posted') = (resolved_at is null))
);
create unique index if not exists v3_mail_one_orb_per_day
  on public.v3_mail(sender_id, receiver_id, orb_day)
  where kind = 'kindred_orb' and status <> 'bounced';
create index if not exists v3_mail_receiver_posted
  on public.v3_mail(receiver_id, posted_at) where status = 'posted';
create index if not exists v3_mail_expiry
  on public.v3_mail(expires_at) where status = 'posted';

alter table public.v3_mailbox_addresses enable row level security;
alter table public.v3_friendships enable row level security;
alter table public.v3_blocks enable row level security;
alter table public.v3_mail enable row level security;
revoke all on table
  public.v3_mailbox_addresses, public.v3_friendships, public.v3_blocks, public.v3_mail
  from anon, authenticated;

-- 8-character Crockford base32 (no I, L, O, U).
create or replace function public.generate_mailbox_address_code()
returns text language sql volatile set search_path = '' as $$
  select string_agg(
    substr('0123456789ABCDEFGHJKMNPQRSTVWXYZ', (get_byte(b, i) % 32) + 1, 1), ''
  )
  from (select extensions.gen_random_bytes(8) as b) r, generate_series(0, 7) i;
$$;
revoke all on function public.generate_mailbox_address_code() from public, anon, authenticated;

create or replace function public.issue_mailbox_address(p_player uuid)
returns text language plpgsql volatile set search_path = '' as $$
declare candidate text;
begin
  loop
    candidate := public.generate_mailbox_address_code();
    begin
      insert into public.v3_mailbox_addresses(code, player_id) values (candidate, p_player);
      return candidate;
    exception when unique_violation then
      -- Code collision retries; an active-address race returns the winner.
      select code into candidate from public.v3_mailbox_addresses
        where player_id = p_player and retired_at is null;
      if found then return candidate; end if;
    end;
  end loop;
end;
$$;
revoke all on function public.issue_mailbox_address(uuid) from public, anon, authenticated;

create or replace function public.get_my_mailbox_address()
returns text language plpgsql volatile security definer set search_path = '' as $$
declare actor uuid := auth.uid(); existing text;
begin
  if actor is null then raise exception 'authentication required' using errcode = '42501'; end if;
  select code into existing from public.v3_mailbox_addresses
    where player_id = actor and retired_at is null;
  if found then return existing; end if;
  return public.issue_mailbox_address(actor);
end;
$$;

create or replace function public.regenerate_mailbox_address()
returns text language plpgsql volatile security definer set search_path = '' as $$
declare actor uuid := auth.uid();
begin
  if actor is null then raise exception 'authentication required' using errcode = '42501'; end if;
  update public.v3_mailbox_addresses set retired_at = now()
    where player_id = actor and retired_at is null;
  return public.issue_mailbox_address(actor);
end;
$$;

revoke all on function public.get_my_mailbox_address() from public, anon;
revoke all on function public.regenerate_mailbox_address() from public, anon;
grant execute on function public.get_my_mailbox_address() to authenticated;
grant execute on function public.regenerate_mailbox_address() to authenticated;
