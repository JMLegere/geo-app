# ADR 0015: Mailbox actions queue in the Outbox and Postgres moves Items by Custody

- Status: Accepted (amended 2026-12-21)
- Date: 2026-12-21
- Authority: friends-system design grilling, confirmed by Jeremy 2026-12-21; amendment chosen by Jeremy 2026-12-21 (option A, Custody); see `docs/prd-friends-system.md`

Every Mailbox action — sending Mail (including Friend Requests, daily Kindred Orbs, Friendship Step proposals, and Exchange Proposals), accepting or declining received Mail, and placing or withdrawing Items in Exchange Holding — is first recorded in the Outbox section of the Player Save, so it works offline and the Player sees it immediately. When the client is online it submits pending Outbox actions to one idempotent Postgres RPC, keyed by each action's identity. Postgres validates every action against server-owned state and posts it or bounces it. A bounced action never blocks other actions or the save; an undeliverable return does not reveal whether the receiver unfriended or blocked the sender. Seven-day Mail expiry runs as a `pg_cron` job in the same database.

Server Item rows (`v3_items`) stay immutable and keep their Finder. A separate Custody record holds each moved Item's current Keeper and Item Location (Pack, Exchange Holding, or Mail); an Item with no Custody record is in its Finder's Pack. Giving or exchanging an Item changes only its Custody, so the Item keeps its identity, Property Values, and history. Species knowledge belongs to the Player: a Keeper who has not Discovered an Item's Base Item sees it as unidentified and identifies it to record their own Discovery and XP; Property Values are selected only the first time any Keeper identifies the Item.

## Amendment

The original decision rode Outbox actions on save checkpoint uploads and moved Items inside the Player Save. Implementation found that the local-save cutover never shipped: Pack is read from server `v3_items` (`fetch_v3_pack_items`), the save only mirrors it, and the checkpoint gate rejects new Items that lack receipts the client never writes. Items are therefore server-authoritative, and the Outbox is flushed by its own RPC instead of the checkpoint. If the local-save cutover ships later, only the transport and the place Items move need to change; the Outbox, Custody, and Item Location rules stay.

## Considered Options

- **Finish the local-save cutover first**, then keep the original design. Rejected for now: a large separate migration would block friends.
- **Online-only RPC with no Outbox.** Rejected: no offline Mail and a different flow from the rest of the game.
- **Re-issue a new Item for the receiver.** Rejected: the animal would lose its identity and story.
- **Rewrite the Item's owner.** Rejected: it rewrites who found and identified the Item and loosens core Item protections.
- **Reject everything on one invalid action.** Rejected: one stale Mail would strand all queued actions.
- **Edge Function or Railway worker.** Rejected for now: posting and replies complete synchronously in the RPC transaction.

## Consequences

- Pack, Identification, and Item projection queries resolve the current Keeper through Custody instead of `v3_items.user_id` alone.
- Identification and Discovery records name the identifying Keeper; Property Values remain bound to the Item.
- Mail queued offline posts on the next successful Outbox submission; senders see it as queued until then.
- Friend-facing views (Exchange Holding, Home Visit) read server state and never include location or `display_name`.
- Friendship, Mail, Mailbox Address, Block, and Custody are shared-world state outside the Player Save (ADR 0012).
