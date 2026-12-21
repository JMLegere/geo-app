# ADR 0015: Mailbox actions ride save uploads through the Outbox and are processed in Postgres

- Status: Accepted
- Date: 2026-12-21
- Authority: friends-system design grilling, confirmed by Jeremy 2026-12-21; see `docs/prd-friends-system.md`

Every Mailbox action — sending Mail (including Friend Requests, daily Kindred Orbs, Friendship Step proposals, and Exchange Proposals) and accepting or declining received Mail — is first recorded in the Outbox section of the Player Save. Items committed by an action move out of Pack into the Outbox locally, preserving the Item Location rule that every Item is in exactly one place. The action takes effect only when the save carrying it is accepted: inside the same `accept_player_checkpoint` transaction, Postgres validates each new action against server-owned Friendship, Mail, Mailbox Address, and Block state, then posts it or bounces it. A bounced action never rejects the save; its Items return to the sender through a Shared Interaction delivery, and an undeliverable return does not reveal whether the receiver unfriended or blocked the sender. Item and Kindred Orb grants reach saves only as deliveries carrying receipts. Seven-day Mail expiry runs as a `pg_cron` job in the same database.

## Considered Options

- **Separate online send RPC.** Rejected: the server could only check Items against the last accepted revision while the local save may have diverged, sending would need a network connection, and a second consistency path would sit beside checkpoints.
- **Outbox only for Mail with Items.** Rejected: two code paths for one Mailbox.
- **Reject the whole save on an invalid action.** Rejected: one stale Mail (blocked receiver, daily Orb already sent, requested Exchange Item withdrawn) would strand all offline progress.
- **Edge Function or Railway worker** driving `claim_next_shared_interaction` / `complete_shared_interaction`. Rejected for now: posting and replies complete synchronously inside the checkpoint transaction, so a worker adds code and a deployable without need. Revisit if rules outgrow SQL.

## Consequences

- `validate_player_save_progression` must change: an owned Item may move among Pack, Outbox, and Exchange Holding, and may leave the save only when an Outbox action processed in the same transaction accounts for it. This replaces the unconditional `owned_item_removed` rule from migration 106 and requires a save schema version bump.
- Mail sent offline posts on the next accepted upload; senders see "queued" until then.
- Friend-facing views (Exchange Holding, Home Visit) read from the Friend's latest accepted revision and are only as fresh as that upload.
- Friendship, Mail, Mailbox Address, and Block remain shared-world state outside the Player Save (ADR 0012).
