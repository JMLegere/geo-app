# ADR 0014: Free text only at the top Friendship Step, filtered for all ages

- Status: Accepted
- Date: 2026-12-21
- Authority: friends-system design grilling, confirmed by Jeremy 2026-12-21

Players communicate through Mail letters that carry only emoji until a Friendship reaches its final Friendship Step, which unlocks free-text letters. All free text passes an automated filter and offers report and Block, in the style of Old School RuneScape and Path of Exile whispers; the same rules apply to every age, with a minimum game age of 13. Placing free text last on a single fixed ladder (emoji letters, attached Items, Exchange Proposals, Home Visits, free-text letters), where each Step needs one Friend to spend Kindred Orbs and the other to accept, means open communication only exists between two Players who have both repeatedly consented.

## Considered Options

- **Free text from the start** was rejected: it removes the trust journey and exposes new Friendships to unfiltered contact.
- **Emoji and preset phrases only, forever** was rejected: too thin for close Friends.
- **Adult-verified-only free text** and **parental toggle** were rejected for now: they need age verification or guardian flows; filter, report, and Block for everyone is the baseline. Revisit if moderation data or regulation requires it.
- **Live whisper chat** was rejected in favour of asynchronous letters, consistent with ADR 0013.

## Consequences

- Free-text letters cannot ship without a working filter, a report path that reaches an operator, and Block; these are release blockers for the top Step, not follow-ups.
- Unfriend forfeits all Steps, so free text cannot be regained by re-adding without climbing the ladder again.
