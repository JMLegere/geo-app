# PRD: Friends System (Mailbox, Friendship Steps, Exchange)

## 1. Document control

| Field | Value |
|---|---|
| Status | **Approved** (PRD) — Jeremy approved via Plannotator review 2026-12-21; ADR 0015 accepted. Outcome Contract #617 approved 2026-12-21. **Implementation Blocked** at stop condition R-3: Item authority is still the server item tables, so the Outbox-in-checkpoint design cannot hold Items yet |
| Owner / authority | Jeremy (product owner). Authority chain per `AGENTS.md:12` and `docs/INDEX.md:11-25`: explicit human instruction + approved GitHub Issue Outcome Contract → `CONTEXT.md` → accepted `docs/adr/` → `.agents/constraints.md` |
| Implementation authorization | **None.** ADR 0003 requires a human-approved Outcome Contract issue before any non-trivial work. Registered `CURRENT-SCOPED` in `docs/INDEX.md` |
| Created | 2026-12-21T18:51-04:00 |
| Updated | 2026-12-21T19:04-04:00 |
| Topic | Sky-inspired, privacy-first, asynchronous friends system for EarthNova |
| Repository revision inspected | `b24096bf` (`main`) plus uncommitted round-2 edits to `CONTEXT.md` (sha256 `e73356b2b1333365…`), ADR 0013 (`5a752f6ec0451c57…`), ADR 0014 (`44405a9b2e3d9939…`) |
| History limitations | Full conversation for this session available. No saved Design Brief exists (`docs/design/` has no friends brief). Earlier social intent exists only as unreviewed historical diagrams (`docs/diagrams/problem/e-share-world.mmd`, status "NEEDS HUMAN REVIEW") |

## 2. Executive framing

**Problem.** EarthNova has no player-to-player relationship. Players explore, collect Items, and own a Home alone. The product heuristic (`CONTEXT.md:9`) asks for warmth and meaningful attachment backed by deep, inspectable systems; a social layer is the missing attachment loop.

**Audience.** EarthNova Players, assumed to include minors (minimum age 13, ADR 0014).

**Current behavior (Current).**
- No friend, mail, or social code or tables exist. `profiles.display_name` exists from `supabase/migrations/001_initial_schema.sql:8` and must never be shown to other Players (ADR 0013).
- Shared Interaction infrastructure exists but is unused: `v3_shared_interactions`, `v3_shared_interaction_participants` (bound to accepted save revisions), `v3_shared_interaction_deliveries` (per-Player sequence) in `supabase/migrations/106_whole_save_checkpoints_and_shared_interactions.sql:30-65`; `claim_next_shared_interaction` / `complete_shared_interaction` (`:249-295`) are service-role only with no caller.
- Client fetches deliveries and stores effects as receipts but no feature reducer consumes them: `CheckpointSyncCoordinator.reconcile` in `lib/app/save/application/checkpoint_sync_coordinator.dart:111-136`.
- Checkpoint progression forbids any owned Item leaving the save (`owned_item_removed`, migration 106 `:109-114`) and requires receipts for new Items (`new_item_without_receipt`, `:133-145`).
- Home is identity only (`lib/features/home/domain/entities/home.dart:1-17`); Home Modules are unresolved in `CONTEXT.md`.

**Desired outcome.** Two Players who know each other can connect by Mailbox Address and grow a Friendship step by step: daily Kindred Orb gifts fund consented Friendship Steps that unlock emoji letters, Item gifts, Exchanges, Home Visits, and (at public release) free-text letters — all asynchronous, offline-capable, duplication-proof, and never revealing location or a public identity.

**Scope (first release).** Mailbox Address, Friend Request, Friendship, Nickname, Mailbox, Mail, Outbox, Kindred Orb, Friendship Steps 1–4, Exchange Holding, Exchange Proposal, Home Visit, Unfriend, Block, Mailbox badge.

**Non-goals.** Traces (stranger meeting) — deferred; free-text letters (Step 5) — locked until a filter ships at public release; push notifications; live/real-time trade or chat; public usernames, search, leaderboards, public markets; any location sharing.

**Dependencies.** Local-save checkpoint model (ADR 0012); versioned content binding (ADR 0006) for the Kindred Orb Base Item; Home Module domain (only Mailbox and Exchange Holding are resolved here); `pg_cron` (enabled in `supabase/migrations/021_enrichment_observability.sql:4`).

**Success criteria (Proposed, need approval).**
- S1: Zero Item duplication or loss across send/accept/decline/expire/bounce, proven by scenario tests and a production invariant query (Item count conserved per Mail).
- S2: A Player can send Mail offline; it posts on the first accepted save upload after reconnecting.
- S3: No API response to a Friend contains location, Cell, District, `display_name`, or another Player's raw Pack outside Exchange Holding.
- S4: Mailbox interactions meet the existing ≤100 ms p95 Interaction Response target (`CONTEXT.md:38`) because they act on local state.

## 3. Requirements and coverage

Status: **C** = confirmed by Jeremy in grilling; **P** = proposed default by agent, not explicitly confirmed; **U** = unknown.

### Functional

| ID | Requirement | Status |
|---|---|---|
| FR-1 | Each Player has one short-code Mailbox Address (unambiguous characters), regenerable at any time; the old address stops working | C (short code only) / P (length, alphabet) |
| FR-2 | A non-Friend can send only a Friend Request (no letter, no Items) to a Mailbox Address; accepting forms a Friendship | C |
| FR-3 | Friends are shown only by a private Nickname set by the viewer; no public username exists | C |
| FR-4 | All Friend deliveries arrive in the Mailbox Home Module; every Home has one Mailbox | C |
| FR-5 | Mail carries an optional letter and optional attached Items; letters use a curated EarthNova emoji set until Step 5 | C |
| FR-6 | Mail takes effect only when the receiver accepts; Mail declined, not accepted within 7 days, or undeliverable returns to the sender with its Items | C |
| FR-7 | Undeliverable returns never reveal whether the receiver unfriended or blocked the sender | P |
| FR-8 | Each Friend may send one Kindred Orb per Friend per UTC day; Kindred Orbs come only from Friends and are ordinary Pack Items spendable on any Friendship | C |
| FR-9 | Friendship Steps form one fixed ladder: (1) emoji letters 2 Orbs, (2) attached Items 3, (3) Exchange Proposals 5, (4) Home Visits 8, (5) free-text letters 13 | C |
| FR-10 | One Friend proposes the next Step by spending its Orb cost; the other accepts; the Step unlocks for both. Decline or 7-day expiry refunds Orbs in full | C |
| FR-11 | Exchange Holding is a Home Module; Items placed there leave Pack until withdrawn or exchanged | C |
| FR-12 | Friends at Step 3+ browse a Friend's Exchange Holding as of that Friend's last accepted save | C |
| FR-13 | Exchange Proposal offers attached Items and requests specific Items from the receiver's Exchange Holding; immutable once sent; receiver sees exact final swap and may only accept or decline; fails if any requested Item has left the Holding | C |
| FR-14 | Home Visit (Step 4+) shows a read-only view of the Friend's Home from their last accepted save, never its map position, Cell, or District | C |
| FR-15 | Unfriend ends the Friendship silently and forfeits all Steps | C |
| FR-16 | Block unfriends and prevents all future Mail (including Friend Requests) from that Player regardless of Mailbox Address | C |
| FR-17 | Friend cap of about 100 per Player, enforced when a Friendship would form | C (~100) / P (exact 100, enforcement point) |
| FR-18 | Mailbox shows an in-app badge for unaccepted Mail, refreshed at readiness and sync | C |
| FR-19 | Step 5 remains locked in product until filter, report, and Block ship (ADR 0014) | C |

### Non-functional and invariants

| ID | Requirement | Status |
|---|---|---|
| NFR-1 | **Item Location:** every Item is in exactly one place — Pack, Outbox, Exchange Holding, or a Mail in transit | C |
| NFR-2 | All Mailbox actions (send, accept, decline) go into the save's Outbox and take effect only when the save carrying them is accepted (Outbox rides checkpoint upload) | C |
| NFR-3 | An invalid Outbox action never rejects the save; the action bounces and Items return via delivery | C |
| NFR-4 | Friendship, Mailbox Address, Mail, and Block state are server-owned shared-world state, never Player Save content (ADR 0012) | C |
| NFR-5 | ~~Pack changes reach a save only through Shared Interaction deliveries~~ Superseded 2026-12-21 by ADR 0015 amendment: Items are server-authoritative via Custody; clients refetch Pack | Superseded |
| NFR-6 | Processing runs in Postgres (transactional RPCs + `pg_cron` expiry); no new runtime | C |
| NFR-7 | No live or real-world location and no public identity reach another Player (ADR 0013) | C |
| NFR-8 | Nickname and Exchange Holding contents are Player-owned and live in the Player Save | P |
| NFR-9 | Social tables have RLS enabled and no direct `anon`/`authenticated` grants; access only via `security definer` RPCs deriving actor from `auth.uid()`, matching migration 106 `:67-73,164` | P |
| NFR-10 | Gameplay-significant mutations keep an audit trail (`.agents/constraints.md:34`) — Mail status transitions retained, not overwritten | P |
| NFR-11 | Kindred Orb Items bind an exact published Base Item Version at creation (ADR 0006, `.agents/constraints.md:21`) | C (binding rule) |

### Mail state machine (Proposed)

`queued (in sender Outbox)` → on sender save accepted: `posted` | `bounced` → receiver Outbox reply on receiver save accepted: `accepted` | `declined` → or `pg_cron` after 7 days: `expired`. Terminal: `accepted`, `declined`, `expired`, `bounced`. `declined`/`expired`/`bounced` emit a return delivery to sender with all held Items/Orbs.

### Acceptance scenarios (all must have automated tests)

| ID | Scenario | Reqs |
|---|---|---|
| AS-1 | A gives B their Mailbox Address; B sends Friend Request offline; B reconnects; save accepted; A sees badge; A accepts; both see Friendship at Step 0 with Nicknames unset | FR-1,2,3,18, NFR-2 |
| AS-2 | B sends A one Kindred Orb twice on the same UTC day; second bounces with generic reason; save accepted | FR-8, NFR-3 |
| AS-3 | A proposes Step 1 spending 2 Orbs; B declines; A's 2 Orbs return; Step stays 0 | FR-9,10 |
| AS-4 | At Step 2, A mails B 3 Items; B never accepts; after 7 days Items return to A exactly once | FR-6, NFR-1 |
| AS-5 | At Step 3, A requests Item X from B's Exchange Holding; B withdraws X before accepting; acceptance fails and A's offered Items return | FR-13, NFR-1 |
| AS-6 | B blocks A while A's Mail is in transit; Mail returns to A with a reason indistinguishable from expiry; A's later Friend Request to B's new Mailbox Address bounces | FR-7,16 |
| AS-7 | A restores an older local branch after Mail was accepted; validation rejects erasing receipts; no Item duplicated | NFR-1,5, ADR 0012 |
| AS-8 | Home Visit and Exchange Holding projections contain no location, Cell, District, or `display_name` | FR-14, NFR-7 |
| AS-9 | Friendship at 100 Friends: accepting a new Friend Request bounces with a cap reason to the accepting Player and a generic return to the requester | FR-17 |
| AS-10 | Step 5 cannot be proposed in first release | FR-19 |

## 4. Architecture and solution shape

### L1 Context (Current + Proposed)
Players (two devices, often offline) ↔ EarthNova client ↔ Supabase (Postgres RPCs, `pg_cron`). No new external systems. Push providers and moderation APIs are **N/A** (deferred).

### L2 Container
- **Current:** Flutter client with Sembast local save (ADR 0012); Supabase Postgres with checkpoint RPCs and Shared Interaction tables; Edge Functions unrelated to friends (`supabase/functions/`); Railway serves the web client.
- **Proposed:** no new container. New Postgres tables/RPCs and one `pg_cron` job; new client vertical slice.

### L3 Component (Proposed)
- **Server — Social schema:** `mailbox_addresses`, `friendships` (ordered pair, current Step, status), `mail` (sender, receiver, kind, letter, offered/requested Item snapshots, Orb cost, status history, `expires_at`), `blocks`. RLS on, no grants.
- **Server — Outbox processor:** called inside `accept_player_checkpoint` after validation, in the same transaction; validates each new Outbox action against server state; posts Mail or bounces; writes Shared Interactions and deliveries.
- **Server — Reply processor:** same path, for receiver accept/decline actions: forms Friendships, advances Steps, mints Kindred Orbs, transfers Items, emits returns.
- **Server — Expiry job:** `pg_cron` function returning expired Mail.
- **Server — Friend projections:** RPCs returning a Friend list, Exchange Holding, and Home Visit projections from the Friend's latest accepted revision, gated by Friendship Step, stripped of location and identity.
- **Client — `lib/features/friends/`** (ADR 0005 slice): domain (Friendship, Mail, Outbox actions, Step ladder), application (Outbox commands writing to local save; delivery reducers), data (Supabase projection gateway), presentation (Mailbox, Friend list, Nickname edit, Exchange Holding, Home Visit, Mailbox badge).
- **Client — save core:** schema bump adding Outbox and Exchange Holding sections; generic delivery-reducer dispatch from `reconcile`.

### Key flow (Proposed): send Items to Friend
1. Client moves Items from `payload.pack` to `payload.outbox[action]` locally (atomic save replace).
2. `CheckpointSyncCoordinator.synchronize` uploads save.
3. `accept_player_checkpoint` validates shape/progression — progression now permits Items moving Pack → Outbox/Exchange Holding, and permits Items leaving the save only when a posted or bounced Outbox action accounts for them.
4. Outbox processor posts `mail` row + Shared Interaction (participant = sender's new revision) in the same transaction, or bounces.
5. Receiver's reconcile fetches delivery "Mail posted" → Mailbox badge. Receiver accepts → Outbox reply → receiver save accepted → delivery grants Items to receiver with receipt; sender gets "accepted" delivery.

### Alternatives considered
| Choice | Picked | Rejected and why |
|---|---|---|
| State home | Server tables + deliveries | Pure Shared Interactions (hard to query Friend lists); state in each save (breaks ADR 0012, dual-copy conflicts) |
| Item debit | Outbox rides checkpoint | Separate online send RPC (local save can diverge from accepted revision; not offline) |
| Outbox scope | All Mailbox actions | Items-only (two code paths) |
| Processor | Postgres + `pg_cron` | Edge Function worker using `claim_next_shared_interaction` (more code, no need yet); Railway worker (new deployable) |
| Trade style | Async Exchange Proposal + OSRS-style immutable final-swap confirm | Live trade window (real-time infra, amends ADR 0013 async-first); public market (strangers, violates ADR 0013) |
| Exchange pick | Exchange Holding Home Module, Items leave Pack | Browse whole Pack (privacy); request by kind; listing by reference (violates Item Location) |
| Notification | In-app badge | Push (new infra) |

### Complexity justification
No new dependency, service, or container. New tables are required because Friendship/Mail are shared-world authority that ADR 0012 excludes from saves. Existing Shared Interaction tables and client `reconcile` are reused. `claim_next_shared_interaction`/`complete_shared_interaction` may stay unused if posting/reply processing completes interactions synchronously (Unverified fit; decide in Phase 2).

### L4 Code map
| Path / symbol | Status | Change |
|---|---|---|
| `lib/app/save/domain/player_save.dart` `currentPlayerSaveSchema`, `PlayerSave.validate` required sections (`:5`, `:116-130`) | Current | Schema bump; add `outbox` (and Exchange Holding under `home` or own section) |
| `lib/app/save/application/checkpoint_sync_coordinator.dart` `reconcile` (`:111-136`) | Current | Dispatch delivery effects to feature reducers instead of only appending `sharedInteractionEffects` |
| `lib/app/save/data/supabase_checkpoint_gateway.dart` `submit`, `fetchInteractions` (`:20-76`) | Current | Parse bounce/posted summaries if returned |
| `supabase/migrations/106_...sql` `validate_player_save_shape` (`:75-101`), `validate_player_save_progression` (`:103-150`), `accept_player_checkpoint` (`:152-228`) | Current | Replaced by new migration versions; never edit 106 in place |
| `supabase/migrations/109_friends_social_schema.sql` | Proposed | Tables, RLS, Mailbox Address RPCs |
| `supabase/migrations/110_friends_outbox_processing.sql` | Proposed | Progression/shape v2, Outbox + reply processors, checkpoint integration |
| `supabase/migrations/111_friends_expiry_and_projections.sql` | Proposed | `pg_cron` expiry, projection RPCs, Kindred Orb Base Item content seed |
| `lib/features/friends/**` | Proposed | New slice |
| `lib/features/home/domain/entities/home.dart` | Current | Unchanged identity; Modules composed by friends slice or a Home Module extension (U-3) |
| `test/database/*_migration_test.dart` | Current pattern (static SQL text checks, e.g. `test/database/whole_save_checkpoint_migration_test.dart:8-24`) | Add static checks |
| `test/app/save/checkpoint_sync_coordinator_test.dart` | Current | Extend for reducer dispatch and Outbox |

## 5. Phased execution plan

Every phase requires an approved Outcome Contract issue (ADR 0003). TDD per `.agents/constraints.md:32`; `flutter test` must pass (`:29`). Migrations are additive and new-numbered (never edit applied migrations — `applied-migration-safety` skill applies).

### Phase 0 — Authority and records
| # | Step | Reqs | Verification / exit | Authorization |
|---|---|---|---|---|
| 0.1 | Write ADR 0015 "Mailbox actions ride save uploads through the Outbox and are processed in Postgres" (`docs/adr/0015-mailbox-actions-ride-save-uploads-through-the-outbox.md`) — **done, Accepted** | NFR-2,3,6 | Jeremy approved | Done |
| 0.2 | Commit round-2 `CONTEXT.md`, ADR 0013/0014 edits and this PRD; register PRD in `docs/INDEX.md` | all | PR CI green | Ship approval |
| 0.3 | Create Outcome Contract issue(s) from §3 and §5; snapshot into branch plan | all | Issue has human approval label | Jeremy |
| 0.4 | Resolve U-1…U-6 (§6) | — | Answers recorded in ledger | Jeremy |

### Phase 1 — Custody and Keeper-aware Items (revised 2026-12-21, ADR 0015 amendment)
Supersedes the original "save schema v2" Phase 1: Items are server-authoritative (R-3, R-6).

| # | Step | Reqs | Verification |
|---|---|---|---|
| 1.1 | Migration 110: `v3_item_custody(item_id pk, keeper_id, location in ('pack','exchange_holding','mail','spent'), mail_id)`; no row = Finder's Pack; RLS on, no grants — **done** | NFR-1,4 | `supabase/tests/friends_outbox_test.sql` |
| 1.2 | `fetch_v3_pack_items` v2 Custody-aware — **done** | NFR-1 | Same pgTAP file (Pack assertions) |
| 1.3 | Keeper-aware Identification: Identification and Discovery records name the identifying Keeper; Property Values selected only on the first Identification by any Keeper; a Keeper without Discovery sees the Item unidentified | FR-6, CONTEXT Identification | pgTAP + existing identification tests stay green |
| 1.4 | Client Outbox section in the Player Save (pending actions with ids); Items referenced by pending actions hidden from local Pack projection | NFR-2 | `flutter test` Outbox unit tests |
Exit: existing Pack and Identification behavior unchanged for Items never moved (regression suites green).
### Phase 2 — Social schema and Mailbox Address
| # | Step | Reqs | Verification |
|---|---|---|---|
| 2.0 | Local Supabase scenario harness: pgTAP files in `supabase/tests/` run by `supabase test db` against a database with every migration applied; CI job `Database scenarios` in `.github/workflows/ci.yml` — **done** | all server | `supabase test db` passes locally |
| 2.1 | Migration 109 `supabase/migrations/109_friends_social_schema.sql`: `v3_mailbox_addresses`, `v3_friendships` (canonical pair, step, ended_at history), `v3_blocks`, `v3_mail` (status, posted/resolved timestamps, UTC orb day, idempotent `outbox_action_id`); RLS on; no `anon`/`authenticated` grants — **done** | NFR-4,9,10 | `supabase/tests/friends_social_schema_test.sql` (14 assertions) passes |
| 2.2 | RPCs `get_my_mailbox_address()`, `regenerate_mailbox_address()` (security definer, actor from `auth.uid()`) — **done** | FR-1 | Same pgTAP file: format, idempotent read, regenerate retires old, one active per Player, anon denied |

### Phase 3 — Outbox submission RPC (revised 2026-12-21)
Supersedes processing inside `accept_player_checkpoint` (R-7).

| # | Step | Reqs | Verification |
|---|---|---|---|
| 3.1 | `submit_outbox_actions(p_actions jsonb)` security definer; per action idempotent by `outbox_action_id`; returns per-action result (posted / bounced with generic reason / replied) — **done** | NFR-2,3 | pgTAP: resubmission creates no duplicates |
| 3.2 | Send rules (Friend Request, Step gates, daily Kindred Orb per UTC day, Step proposal Orb cost, Step 5 locked) — **done** | FR-2,5,8,9,10,19 | AS-2, AS-10 |
| 3.3 | Item actions move Custody: send → location Mail; accept → receiver Pack; decline/expire/bounce → sender Pack; Exchange Holding place/withdraw — **done** | FR-6,11,13, NFR-1 | AS-4, AS-5 |
| 3.4 | Replies: accept Friend Request forms Friendship (cap 100, Blocks); accept Step proposal raises Step and consumes Orbs; decline refunds; accept daily Orb mints a Kindred Orb Item for the receiver (receiver is Finder) — **done** | FR-6,10,17 | AS-1, AS-3, AS-9 |
| 3.5 | Undeliverable returns hide unfriend/block — **done** | FR-7,16 | AS-6 |
### Phase 4 — Expiry, projections, content
| # | Step | Reqs | Verification |
|---|---|---|---|
| 4.1 | `expire_v3_mail()` + `cron.schedule('expire-v3-mail', hourly)` in migration 110 — **done** | FR-6,10 | AS-4 in pgTAP |
| 4.2 | Projection RPCs `fetch_friends()`, `fetch_friend_exchange_holding(friend)`, `fetch_friend_home_visit(friend)` reading server Custody and Home state (not saves, which contain map location); Step-gated; allowlisted fields only | FR-12,14, NFR-7 | AS-8: response JSON keys asserted against allowlist |
| 4.3 | Kindred Orb (`orb:kindred_orb`) seeded and published as versioned content in migration 110 — **done** | FR-8, NFR-11 | Minted in pgTAP AS-2 |

### Phase 5 — Client friends slice
| # | Step | Reqs | Verification |
|---|---|---|---|
| 5.1 | `lib/features/friends/domain/entities/friendship.dart`: `FriendshipStep` ladder (2/3/5/8/13, Step 5 unreleased), `Friendship`, `MailKind`, `MailStatus`, `canSendMail`, `friendCap` — **done** (Outbox action type waits on R-3 decision) | FR-2,5,9,17,19 | `test/features/friends/domain/friendship_test.dart` passes |
| 5.2 | Application: Outbox commands (send, accept, decline, place/withdraw Exchange Holding) as atomic local save edits | NFR-1,2 | Unit tests: Item never in two places |
| 5.3 | `reconcile` dispatch: delivery effect `kind` → friends reducer (grant Items with receipt evidence, return Items, Friendship updates) | NFR-5 | `test/app/save/checkpoint_sync_coordinator_test.dart` extension |
| 5.4 | Data: Supabase gateway for projections and Mailbox Address | FR-1,12,14 | Fake-gateway tests |
| 5.5 | Presentation via in-app UI layer (ADR 0012-centralize-visual-code): Mailbox + badge, Friend list + Nickname, Mail compose (curated emoji), Exchange Holding, Exchange confirm screen, Home Visit, Block/Unfriend | FR-3,4,5,11,13,14,15,16,18 | Widgetbook stories + widget tests; `design-source-visual-qa` gate; browser screenshots |
| 5.6 | Wire friends feature into Home/Town navigation | FR-4 | Integration/e2e smoke in local env |

### Phase 6 — Release
| # | Step | Verification | Authorization |
|---|---|---|---|
| 6.1 | Run all AS-1…AS-10 end-to-end locally with two accounts | Recorded QA evidence in `.agents/qa/` | — |
| 6.2 | Merge to `main` (auto-deploys prod, ADR 0011); migrations deploy first | Post-deploy smoke with two test accounts in prod | Explicit Jeremy approval |

Independent ownership: Phase 2–4 (server, migrations) and Phase 5.1–5.2, 5.5 (client domain/UI against a fake gateway) can proceed in parallel once the delivery effect and Outbox action JSON contracts (U-2) are fixed.

## 6. Risks, unknowns, and approvals

| Item | Impact | Evidence / status | Mitigation / next | Owner | Blocks |
|---|---|---|---|---|---|
| R-1 Progression rule change could allow Item deletion | Item loss/dupe | `owned_item_removed` today (migration 106 `:109`) | Item may leave only with a processed Outbox action in same transaction; scenario tests | Impl | Phase 1 |
| R-2 No runtime DB test harness | Unproven SQL behavior | Tests are static text (`test/database/whole_save_checkpoint_migration_test.dart:8`) | Phase 2.0 harness | Impl | Phases 2–4 |
| R-3 Checkpoint gate cutover state | Outbox depends on the save owning Items | **Verified 2026-12-21: not cut over.** Pack is read from the server via `fetch_v3_pack_items` (`lib/main.dart:159-161`, `lib/features/pack/data/repositories/supabase_pack_repository.dart:94`); the local save's `pack` is a projection written from the working set (`lib/app/readiness/client_working_set.dart:79-91`); checkpoints upload (`lib/app/readiness/app_readiness.dart:401`) but do not own Items; `docs/local-save-migration.md:3` says production cutover prepared but not deployed and rollout step 4 (cut direct mutation grants) is pending (`:59`) | Decision needed: complete local-save cutover first, or supersede ADR 0015 with a server-authoritative Item move | Jeremy | **Yes — Phases 1, 3, 5.2** |
| R-4 Save schema bump | Old clients | `currentPlayerSaveSchema = 1` (`player_save.dart:5`) | Server accepts v1 and v2 during rollout | Impl | Phase 1 |
| R-5 Free text deferred | Feature gap | ADR 0014 | Step 5 locked (FR-19) | Jeremy | No |
| R-6 Server Items are immutable rows (resolved: Custody, decision #36) | Item movement impossible without core Item model change | `v3_limit_item_identification_mutation` trigger rejects any `v3_items` update except the Identification projection, so `user_id` and `status` cannot change; Discovery, Identification commits, property values and journal entries reference `(id, user_id, …)` with `ON UPDATE RESTRICT` (live `\d public.v3_items` on local DB) | Decision needed: Item transfer model (custody record, re-issue, or ownership change) | Jeremy | **Yes — all Item movement** |
| R-7 Checkpoint gate rejects Items without receipts | Outbox riding checkpoints would stall | `validate_player_save_progression` rejects new Pack Items lacking receipt evidence (migration 106 `:133-145`) while `ClientWorkingSetStore.save` writes no evidence (`lib/app/readiness/client_working_set.dart:95-110`), so later checkpoints are rejected after any new acquisition (inferred from code; production not queried) | With option A, flush the Outbox through its own idempotent RPC against server-owned Items instead of the checkpoint | Impl | No (resolved by transport) |
| R-8 Item RPCs still check the Finder | Merge blocker: a Finder can still examine or identify an Item they gave away; a Keeper cannot examine or identify a received Item | `examine_v3_item`, `identify_v3_item` (both overloads), `prepare_v3_item_identification` select `item.user_id = v_user_id`; journal entries, Identification commits and property values reference `(id, user_id, …)` of the Finder | Mitigated for merge: `v3_friends_item_mail_enabled()` returns false, so Mail with Items and Exchange Proposals bounce `not_yet_available`; Phase 1.3 implements Keeper-aware examination/Identification and flips the gate | Impl | No (gate); Yes for enabling Item Mail |
| U-1 Final confirmation of round-2 summary and ADR 0015 | Authority | Resolved: "execute next steps" + Plannotator approval | — | Jeremy | No |
| U-2 Outbox action and delivery effect JSON contracts | Parallel work | Not designed | Define in Phase 1 issue | Impl | Phase 3/5 |
| U-3 Home Module composition (where Mailbox/Exchange Holding live in Home domain) | Domain fit | `CONTEXT.md` Home Module kinds unresolved | Grill Home Modules or scope to these two | Jeremy | Phase 5 |
| U-4 Nickname storage (save vs server) | Restore semantics | NFR-8 proposed | Confirm | Jeremy | Phase 5 |
| U-5 Exact friend cap and Mailbox Address length/alphabet | Tuning | ~100; "short code" | Defaults 100 and 8 chars Crockford base32 | Jeremy | No |
| U-6 Success metric thresholds | Measurement | S1–S4 proposed | Approve | Jeremy | No |
| U-7 Does any existing Exchange Holding/Pack UI conflict with Widgetbook constraints | UI | `.agents/constraints.md:42` | Check at Phase 5 | Impl | No |

## 7. Discussion and decision ledger

All entries 2026-12-21 (exact minutes not recorded), source: this Claude Code session, Jeremy via AskUserQuestion unless noted.

| # | Decision / event | Reasoning | Status | Supersedes |
|---|---|---|---|---|
| 1 | Request: "friends system that is deep like Sky" for "ani game" | — | Request | — |
| 2 | Anigame identified as EarthNova (`geo-app`) by agent from Herdr session title and art assets | Evidence match | Confirmed by Jeremy proceeding | — |
| 3 | Core depth pillar: stepwise trust | Sky's depth | C | — |
| 4 | Meeting: Traces + Friend Codes | Stranger magic without live location | C, later revised (#11, #18) | — |
| 5 | Async-first via Shared Interaction | Fits ADR 0012 | C | — |
| 6 | Location: shared places only; live banned; assume minors | Safety | C → ADR 0013 | — |
| 7 | Term Friendship/Friend; Traces carry gesture + optional gift, no free text; progression by spend + accept; anonymous + private Nickname | Sky model, minors safety | C | — |
| 8 | Currency: Jeremy rejected per-Friendship/global options → "new type of orb" | Fits Orb category | C → Kindred Orb | Agent's per-Friendship recommendation |
| 9 | Unlocks: Items trading, Home visits, preset phrases, direct gifts, in-game chat | — | C, later reshaped (#14, #15) | — |
| 10 | Silent unfriend + block | Safety | C | — |
| 11 | **No Traces in MVP** | Scope | C | #4 stranger path for MVP |
| 12 | Orb source: Jeremy asked how Sky candles work; then chose **daily gift only** | Social fuels social | C | Agent's explore+gift recommendation |
| 13 | Chat "same as PoE whisper or OSRS" → filtered free text, report, block; later (#16) async letters | — | C | — |
| 14 | Ladder order reshaped by Jeremy: Home gets a Mailbox; send gifts, trade proposals, letters | Mail metaphor | C → Mailbox, Mail | Separate gift/phrase/whisper unlocks |
| 15 | Mailbox single inbox; one Mail with optional parts; letters emoji then free text; Orbs shared pool | Fewer concepts | C | Preset phrases (#9) replaced by emoji |
| 16 | Ladder: Emoji > Items > Trade > Home > Free text; Home Visit = snapshot; escrow leave-Pack; "mail needs to be accepted, 7 day return to sender" | — | C | Agent's "Items never lost" expiry option |
| 17 | Home snapshot reveals no location; Step refund on decline; filter+report+block, min age 13 | Safety | C → ADR 0014 | — |
| 18 | First summary confirmed; ADRs 0013/0014 written; shipped in PR #615 (`b24096bf`) | — | Done | — |
| 19 | Session 2: **Mailbox Address replaces Friend Code**; first Mail is the Friend Request | Jeremy's mail metaphor | C | Friend Code (#4) |
| 20 | Daily reset: global UTC day; curated emoji; no trade counter | Simplicity, minors safety | C | Agent's sender-local-day recommendation |
| 21 | Architecture: server tables + deliveries; Outbox (Jeremy asked for plain explanation of checkpoint, then confirmed Outbox rides upload); all Mail through Outbox; Postgres-only; in-app badge | Exactly-once, offline | C | — |
| 22 | Free-text filter: "implement later, defer to public release" | Scope | C | Agent's moderation-API recommendation for now |
| 23 | Step costs Fibonacci → 2, 3, 5, 8, 13 | — | C | Agent's 1,2,3,5,8 recommendation |
| 24 | Replies via Outbox; short-code address only | One consistency model | C | QR + link option |
| 25 | Trade pick: Jeremy asked about PoE shop / OSRS pre-GE, then how sync trade works; chose **async + OSRS safeguards** | Privacy, async | C | Live trade window, public market |
| 26 | Stall functionality, renamed: Jeremy rejected "Trade Shelf"/"Curio Cabinet" — trading animals is for conservation | Domain voice | C → **Exchange Holding**, **Exchange Proposal** | Trade, Trade Proposal |
| 27 | "One spot for items at all times" → canonical **Item Location** rule; Exchange Holding Items leave Pack | Integrity | C | Listing-by-reference option |
| 28 | Invalid Outbox action bounces, save accepted; Friend views use last accepted save | Never strand progress | C | Reject-whole-save option |
| 29 | Round-2 summary + ADR 0015 presented; Jeremy invoked `/prd` | — | Superseded by #30 | — |
| 30 | Jeremy: "execute next steps" (write ADR 0015, ship docs, draft Outcome Contract issue); PRD approved in Plannotator review (👍 on Phase 0.1). PRD moved from gitignored `.agents/discovery/` to `docs/prd-friends-system.md` so it can be committed | Authorizes docs and issue draft, not implementation | C | #29 pending state |
| 31 | Jeremy: "approved, execute the prd"; Outcome Contract #617 marked approved with defaults (Nickname in save, cap 100, 8-char Crockford base32 address) | Authorizes implementation within #617 scope | C | — |
| 32 | Pre-implementation R-3 check found Item authority still server-side; stop condition in #617 triggered; implementation paused pending decision | #617 stop condition | **Pending** | — |
| 33 | Jeremy did not yet choose an Item-movement option ("i don't understand the tradeoffs"); approved building decision-independent parts now | Keep progress while decision is explained | C | — |
| 34 | Jeremy chose **A: Outbox, server moves Items** after plain-language tradeoffs (vs finishing local-save cutover first, vs online-only) | Offline-capable, unblocked, fits server Item authority | C | ADR 0015 "rides save upload" transport (amendment pending) |
| 35 | Agent found R-6 (immutable `v3_items`) and R-7 (checkpoint gate rejects receipt-less Items); paused Item movement for a transfer-model decision | #617 stop condition: domain change to core Item model | Resolved by #36–38 | — |
| 36 | Jeremy chose **Custody**: Item keeps identity and Finder; Custody records current Keeper and Item Location | Same animal keeps its story | C | Re-issue, owner rewrite |
| 37 | Jeremy: "species knowledge is owned by the player, not the item"; then chose: a Keeper without Discovery sees the Item unidentified and identifies it for own Discovery and XP; Property Values never re-rolled | Player-owned knowledge | C | — |
| 38 | Never-identified Items can be mailed; first identifying Keeper rolls Property Values | — | C | — |
| 39 | Jeremy asked for simple English in questions ("what is a 'find'?") | Use glossary terms and plain words | C | — |
| 41 | Jeremy: "ship it" for PR #618; agent gated Item Mail off (R-8) so the merge ships no known defect | Safe partial release; no client UI yet | C (ship) / agent safeguard | — |
| 40 | Agent moved Outbox transport from checkpoint upload to `submit_outbox_actions` RPC (R-7) within option A | Checkpoints reject receipt-less Items | Agent decision, recorded in ADR 0015 amendment | ADR 0015 original transport |

## 8. Work log

| Timestamp | Actor | Activity | Result | Evidence | Kind |
|---|---|---|---|---|---|
| 2026-12-21 (undated within day) | Claude + Jeremy | Grilling session 1, glossary terms, ADR 0013/0014 | Shipped | PR #615, commit `b24096bf` | source-observed |
| 2026-12-21 (undated within day) | Claude + Jeremy | Grilling session 2, glossary updates (uncommitted) | Local edits | `git status`: `M CONTEXT.md`, ADR 0013, ADR 0014 | source-observed |
| 2026-12-21T18:51-04:00 | Claude | `/prd` invocation: inspected save core, migration 106, Home slice, tests, authority docs; wrote this PRD | PRD written; no implementation | This file | source-observed |
| 2026-12-21T18:58-04:00 | Claude | Wrote ADR 0015; Jeremy approved PRD in Plannotator (Brave); moved PRD to `docs/` | ADR Accepted, PRD Approved | ADR 0015 file, Plannotator decision `approved` | source-observed |
| 2026-12-21T19:04-04:00 | Claude | Issue #617 approval recorded; PR #616 Test failed on docs authority contract (PRD unregistered in `test/documentation/authority_contract_test.dart`), fixed; R-3 verified not cut over; implementation stopped | Blocked on decision | CI run 50919888626, files cited in R-3 | source-observed |
| 2026-12-21T19:10-04:00 | Claude | Jeremy authorized decision-independent work. Implemented Phase 2.0–2.2 and 5.1 on `feat/friends-system`; `supabase test db` 14/14, friends + save + documentation Flutter tests pass, `flutter analyze` clean, EAC no diagnostics. pgTAP `throws_ok` as `anon` segfaulted local Postgres 17.6; replaced with `has_function_privilege` check | Phase 2 and 5.1 done locally; Item-movement phases still blocked | Branch `feat/friends-system` | source-observed |
| 2026-12-21T19:12-04:00 | Claude | Opened draft PR #618; Jeremy chose option A; inspected `v3_items` and found R-6/R-7 | Item movement paused for transfer-model decision | PR #618, local DB schema | source-observed |
| 2026-12-21T19:22-04:00 | Claude | Implemented migration 110 (Custody, Outbox RPC, Mail lifecycle, Kindred Orb, expiry, Custody-aware Pack); amended ADR 0015; glossary Finder/Keeper and Keeper Identification. `supabase db reset` applies 1–110 cleanly; `supabase test db` 48/48 (AS-1–AS-6, AS-9, AS-10) | Phases 1.1–1.2, 3, 4.1, 4.3 done locally | Branch `feat/friends-system` | source-observed |
| 2026-12-21T19:45-04:00 | Claude | Jeremy: "ship it". Added Item Mail gate (R-8 mitigation), `supabase test db` 49/49; marked PR #618 ready and merged after CI | Shipping server foundation with Item Mail off | PR #618 | source-observed |

## 9. Sources and coverage check

| Source | Purpose | Limitation |
|---|---|---|
| `AGENTS.md:12`, `docs/INDEX.md:11-76` | Authority chain, PRD placement | — |
| `CONTEXT.md` (uncommitted) | Canonical terms | Round-2 terms not yet merged |
| `docs/adr/0003, 0005, 0006, 0011, 0012-*, 0013, 0014` | Constraints | 0015 not written |
| `.agents/constraints.md:21,29,32,34,42` | Engineering rules | Partially read |
| `supabase/migrations/106_whole_save_checkpoints_and_shared_interactions.sql` | Checkpoint + Shared Interaction current state | Production enforcement state Unverified (R-3) |
| `supabase/migrations/001_initial_schema.sql:8`, `021_enrichment_observability.sql:4` | `display_name`, `pg_cron` | — |
| `lib/app/save/**` | Save, sync, reconcile | — |
| `lib/features/home/**` | Home identity | Home Modules unimplemented |
| `test/database/whole_save_checkpoint_migration_test.dart`, `test/app/save/checkpoint_sync_coordinator_test.dart` | Test conventions | Static SQL tests only |
| `docs/diagrams/problem/e-share-world.mmd` | Prior social intent | Historical, unreviewed |

**Coverage gaps.** FR-17 enforcement point and FR-1 code format await U-5; NFR-8 awaits U-4; Home Module composition awaits U-3; S1–S4 thresholds await U-6. Every FR/NFR is otherwise traced to a phase step and an AS or test.

This `/prd` invocation performed no implementation, migration, commit, issue creation, or deployment.
