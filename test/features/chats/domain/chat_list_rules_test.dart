import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/chats/domain/chat_list_rules.dart';
import 'package:gathermap/features/chats/domain/chat_summary.dart';

final _now = DateTime(2026, 12, 10, 18);

ChatSummary _event(String id, DateTime start, {DateTime? lastAt}) =>
    ChatSummary(
      id: id,
      kind: ChatKind.event,
      targetId: 'evt-$id',
      title: id,
      scheduledAt: start,
      lastMessage: lastAt == null ? null : _preview(lastAt),
    );

ChatSummary _circle(String id, {String title = '', DateTime? lastAt}) =>
    ChatSummary(
      id: id,
      kind: ChatKind.circle,
      targetId: 'circle-$id',
      title: title,
      lastMessage: lastAt == null ? null : _preview(lastAt),
    );

ChatSummary _friend(String id, String name, {DateTime? lastAt}) => ChatSummary(
  id: id,
  kind: ChatKind.friend,
  targetId: 'friendship-$id',
  friendName: name,
  lastMessage: lastAt == null ? null : _preview(lastAt),
);

ChatPreview _preview(DateTime at) =>
    ChatPreview(content: 'salut', senderId: 'x', senderName: 'X', sentAt: at);

void main() {
  group('what can be sent', () {
    test('text, a photo, or both', () {
      expect(ChatRules.canSend('Salut'), isTrue);
      expect(ChatRules.canSend('   '), isFalse);
      expect(ChatRules.canSend('   ', withImage: true), isTrue);
      expect(ChatRules.canSend('Vue du sommet', withImage: true), isTrue);
    });

    test('never a text over the limit, even with a photo', () {
      final long = 'a' * (ChatRules.maxMessageLength + 1);
      expect(ChatRules.canSend(long, withImage: true), isFalse);
    });

    test('a photo fits up to 5 MB', () {
      expect(ChatRules.imageFits(ChatRules.maxImageBytes), isTrue);
      expect(ChatRules.imageFits(ChatRules.maxImageBytes + 1), isFalse);
    });
  });

  group('event chat window', () {
    test('an event that started less than 12 hours ago is listed', () {
      expect(
        ChatRules.isEventChatListed(
          _now.subtract(const Duration(hours: 11, minutes: 59)),
          _now,
        ),
        isTrue,
      );
    });

    test('exactly 12 hours after the start counts as gone', () {
      expect(
        ChatRules.isEventChatListed(
          _now.subtract(const Duration(hours: 12)),
          _now,
        ),
        isFalse,
      );
    });

    test('an upcoming event is listed', () {
      expect(
        ChatRules.isEventChatListed(_now.add(const Duration(days: 3)), _now),
        isTrue,
      );
    });

    test('the cutoff sent to the server is now minus 12 hours', () {
      expect(ChatRules.eventCutoff(_now), DateTime(2026, 12, 10, 6));
    });
  });

  group('sectionChats', () {
    test('splits by kind and drops event chats outside the window', () {
      final sections = sectionChats([
        _friend('f', 'Camille'),
        _circle('c', title: 'Les Carmes'),
        _event('soon', _now.add(const Duration(hours: 2))),
        _event('old', _now.subtract(const Duration(days: 1))),
      ], _now);

      expect(sections.events.map((c) => c.id), ['soon']);
      expect(sections.circles.map((c) => c.id), ['c']);
      expect(sections.friends.map((c) => c.id), ['f']);
    });

    test('latest message first, then silent chats by name', () {
      final sections = sectionChats([
        _friend('zoe', 'Zoé'),
        _friend('old', 'Théo', lastAt: _now.subtract(const Duration(days: 2))),
        _friend('adam', 'Adam'),
        _friend(
          'new',
          'Léa',
          lastAt: _now.subtract(const Duration(minutes: 1)),
        ),
      ], _now);

      expect(sections.friends.map((c) => c.id), ['new', 'old', 'adam', 'zoe']);
    });

    test('silent event chats are ordered by start', () {
      final sections = sectionChats([
        _event('later', _now.add(const Duration(days: 5))),
        _event('talked', _now.add(const Duration(days: 9)), lastAt: _now),
        _event('sooner', _now.add(const Duration(days: 1))),
      ], _now);

      expect(sections.events.map((c) => c.id), ['talked', 'sooner', 'later']);
    });

    test('an empty list has no section', () {
      expect(sectionChats(const [], _now).isEmpty, isTrue);
    });
  });

  group('sendable', () {
    test('trims what was typed', () {
      expect(ChatRules.sendable('  coucou \n'), 'coucou');
    });

    test('nothing but spaces is not sent', () {
      expect(ChatRules.sendable('   \n '), isNull);
    });

    test('over 2000 characters is refused', () {
      expect(ChatRules.sendable('a' * 2000), isNotNull);
      expect(ChatRules.sendable('a' * 2001), isNull);
    });
  });

  group('displayTitle', () {
    test('an unnamed circle is shown by its members', () {
      const circle = ChatSummary(
        id: 'c',
        kind: ChatKind.circle,
        targetId: 'circle',
        memberNames: ['Léa', 'Tom', 'Inès', 'Hugo'],
      );
      expect(circle.displayTitle, 'Léa, Tom +2');
    });

    test('a named circle keeps its name', () {
      expect(_circle('c', title: '  Les Carmes ').displayTitle, 'Les Carmes');
    });

    test('a direct message is titled by the friend', () {
      expect(_friend('f', 'Camille Martin').displayTitle, 'Camille Martin');
    });
  });
}
