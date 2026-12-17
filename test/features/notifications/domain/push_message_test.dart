import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/notifications/domain/push_message.dart';

void main() {
  group('PushMessage.fromData', () {
    test('an invitation opens its event', () {
      final message = PushMessage.fromData(
        {'type': 'event_invitation', 'recipient_id': 'me', 'event_id': 'e1'},
        title: 'Nouvelle invitation',
        body: 'Camille vous invite à « Pique-nique »',
      );

      expect(message, isNotNull);
      expect(message!.kind, PushKind.eventInvitation);
      expect(message.target, const OpenEvent('e1'));
      expect(message.recipientId, 'me');
      expect(message.title, 'Nouvelle invitation');
    });

    test('a friend request and an acceptance open the friends', () {
      for (final type in ['friend_request', 'friend_accepted']) {
        final message = PushMessage.fromData({
          'type': type,
          'recipient_id': 'me',
        });
        expect(message?.target, const OpenFriends(), reason: type);
      }
    });

    test('anything incomplete or unknown is ignored', () {
      for (final data in <Map<String, Object?>>[
        {},
        {'type': 'poll', 'recipient_id': 'me'},
        {'type': 'friend_request'},
        {'type': 'friend_request', 'recipient_id': ''},
        {'type': 'event_invitation', 'recipient_id': 'me'},
        {'type': 'event_invitation', 'recipient_id': 'me', 'event_id': 3},
      ]) {
        expect(PushMessage.fromData(data), isNull, reason: '$data');
      }
    });

    test('knows who it was sent to', () {
      final message = PushMessage.fromData({
        'type': 'friend_request',
        'recipient_id': 'me',
      })!;

      expect(message.isFor('me'), isTrue);
      expect(message.isFor('someone-else'), isFalse);
      expect(message.isFor(null), isFalse);
    });
  });

  test('every kind has the wire name the database uses', () {
    expect(PushKind.values.map((kind) => kind.wireName), [
      'event_invitation',
      'friend_request',
      'friend_accepted',
    ]);
  });
}
