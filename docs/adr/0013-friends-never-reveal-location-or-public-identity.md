# ADR 0013: Friends never reveal location or a public identity

- Status: Accepted
- Date: 2026-12-21
- Authority: friends-system design grilling, confirmed by Jeremy 2026-12-21

EarthNova is a real-world location game that minors may play, so the social layer never transmits a Player's live or real-world location to another Player and gives Players no public username. Friends connect only by sending a Friend Request Mail to a Mailbox Address shared between people who already know each other; each Friend is shown only by a private Nickname. All Friend interaction is asynchronous Mail delivered to the Mailbox and processed as Shared Interactions, and a Home Visit shows a read-only published snapshot that never includes the Home's map position, Cell, or District.

## Considered Options

- **Live same-Cell matching** (meet whoever is nearby now) was rejected: it proves a stranger is at a specific real place at a specific time.
- **Opt-in coarse live area for close Friends** was rejected: it requires adults-only play or heavy safety work, and coarse areas narrow quickly when combined with routine.
- **Public usernames and search** were rejected: they enlarge the harassment and contact surface and conflict with Friendship being earned rather than one-click.
- **Anonymous Traces** (strangers meet through async marks left in Cells) remain the intended future stranger path; they are deferred past the first release and must preserve the same rule — no free text between strangers and enough delay that a Trace does not reveal live presence.

## Consequences

- Any future social feature (leaderboards, community goals, ambient presence, Traces) must pass this rule; a feature that needs live co-location requires superseding this ADR.
- Real-time features such as live chat or co-op are out of scope; "chat" is free-text Mail at the top Friendship Step (see ADR 0014).
- Friendship and Mail are shared-world state, not Player Save content (ADR 0012); deliveries reference accepted checkpoint revisions and must be idempotent.
