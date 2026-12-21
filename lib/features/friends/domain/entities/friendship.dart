// Friends domain language from CONTEXT.md (Friendship, Friendship Step,
// Mail, Kindred Orb). Server state is authoritative; these types express the
// rules the client applies before queueing a Mailbox action.

/// Most Friends one Player may have at once.
const friendCap = 100;

/// One rung of the fixed Friendship ladder, in unlock order.
enum FriendshipStep {
  emojiLetters(level: 1, kindredOrbCost: 2),
  attachedItems(level: 2, kindredOrbCost: 3),
  exchangeProposals(level: 3, kindredOrbCost: 5),
  homeVisits(level: 4, kindredOrbCost: 8),
  // Locked until the free-text filter ships at public release (ADR 0014).
  freeTextLetters(level: 5, kindredOrbCost: 13, released: false);

  const FriendshipStep({
    required this.level,
    required this.kindredOrbCost,
    this.released = true,
  });

  final int level;
  final int kindredOrbCost;
  final bool released;

  static FriendshipStep? atLevel(int level) {
    for (final step in values) {
      if (step.level == level) return step;
    }
    return null;
  }
}

/// A mutual Friendship as seen from one Player. [nickname] is the viewer's
/// private name for the Friend; Players have no public username.
final class Friendship {
  Friendship({
    required this.id,
    required this.friendId,
    required this.level,
    this.nickname,
  }) {
    if (level < 0 || level > FriendshipStep.values.length) {
      throw ArgumentError.value(level, 'level', 'must be 0..5');
    }
  }

  final String id;
  final String friendId;

  /// Number of Friendship Steps unlocked (0 = newly formed).
  final int level;
  final String? nickname;

  bool hasUnlocked(FriendshipStep step) => level >= step.level;

  /// The Step either Friend may propose next, or null at the top of the
  /// released ladder.
  FriendshipStep? get nextProposableStep {
    final next = FriendshipStep.atLevel(level + 1);
    return next != null && next.released ? next : null;
  }

  Friendship copyWith({int? level, String? nickname}) => Friendship(
    id: id,
    friendId: friendId,
    level: level ?? this.level,
    nickname: nickname ?? this.nickname,
  );
}

enum MailKind {
  friendRequest,
  letter,
  kindredOrb,
  stepProposal,
  exchangeProposal,
}

enum MailStatus { posted, accepted, declined, expired, bounced }

/// Whether a Player may send Mail of [kind] to someone, given the Friendship
/// between them ([friendship] is null for non-Friends).
bool canSendMail({
  required MailKind kind,
  required Friendship? friendship,
  bool hasLetter = false,
  bool hasItems = false,
}) {
  if (kind == MailKind.friendRequest) {
    return friendship == null && !hasLetter && !hasItems;
  }
  if (friendship == null) return false;
  if (hasLetter && !friendship.hasUnlocked(FriendshipStep.emojiLetters)) {
    return false;
  }
  if (hasItems &&
      kind != MailKind.exchangeProposal &&
      !friendship.hasUnlocked(FriendshipStep.attachedItems)) {
    return false;
  }
  return switch (kind) {
    MailKind.friendRequest => false,
    MailKind.kindredOrb => !hasLetter && !hasItems,
    MailKind.stepProposal => friendship.nextProposableStep != null,
    MailKind.letter => hasLetter || hasItems,
    MailKind.exchangeProposal => friendship.hasUnlocked(
      FriendshipStep.exchangeProposals,
    ),
  };
}
