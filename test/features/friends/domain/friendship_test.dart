import 'package:earth_nova/features/friends/domain/entities/friendship.dart';
import 'package:flutter_test/flutter_test.dart';

Friendship _at(int level) => Friendship(id: 'f1', friendId: 'p2', level: level);

void main() {
  test('ladder order and Fibonacci Kindred Orb costs', () {
    expect(FriendshipStep.values.map((s) => (s.level, s.kindredOrbCost)), [
      (1, 2),
      (2, 3),
      (3, 5),
      (4, 8),
      (5, 13),
    ]);
  });

  test('free-text Step cannot be proposed before public release', () {
    expect(_at(3).nextProposableStep, FriendshipStep.homeVisits);
    expect(_at(4).nextProposableStep, isNull);
    expect(
      canSendMail(kind: MailKind.stepProposal, friendship: _at(4)),
      isFalse,
    );
  });

  test('Friend Request only to non-Friends and carries nothing', () {
    expect(canSendMail(kind: MailKind.friendRequest, friendship: null), isTrue);
    expect(
      canSendMail(
        kind: MailKind.friendRequest,
        friendship: null,
        hasItems: true,
      ),
      isFalse,
    );
    expect(
      canSendMail(kind: MailKind.friendRequest, friendship: _at(0)),
      isFalse,
    );
    expect(
      canSendMail(kind: MailKind.letter, friendship: null, hasLetter: true),
      isFalse,
    );
  });

  test('Step gates letters, attached Items and Exchange Proposals', () {
    expect(canSendMail(kind: MailKind.kindredOrb, friendship: _at(0)), isTrue);
    expect(
      canSendMail(kind: MailKind.letter, friendship: _at(0), hasLetter: true),
      isFalse,
    );
    expect(
      canSendMail(kind: MailKind.letter, friendship: _at(1), hasLetter: true),
      isTrue,
    );
    expect(
      canSendMail(kind: MailKind.letter, friendship: _at(1), hasItems: true),
      isFalse,
    );
    expect(
      canSendMail(kind: MailKind.letter, friendship: _at(2), hasItems: true),
      isTrue,
    );
    expect(
      canSendMail(
        kind: MailKind.exchangeProposal,
        friendship: _at(2),
        hasItems: true,
      ),
      isFalse,
    );
    expect(
      canSendMail(
        kind: MailKind.exchangeProposal,
        friendship: _at(3),
        hasItems: true,
      ),
      isTrue,
    );
  });

  test('level outside the ladder is rejected', () {
    expect(() => _at(6), throwsArgumentError);
    expect(() => _at(-1), throwsArgumentError);
  });
}
