import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session, User;

import 'package:gathermap/app/app.dart';
import 'package:gathermap/core/routing/app_routes.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/auth/presentation/auth_controller.dart';
import 'package:gathermap/features/chats/domain/chat_message.dart';
import 'package:gathermap/features/chats/domain/chat_repository.dart';
import 'package:gathermap/features/chats/domain/chat_summary.dart';
import 'package:gathermap/features/chats/presentation/chat_list_controller.dart';
import 'package:gathermap/features/chats/presentation/chat_page.dart';
import 'package:gathermap/features/circles/domain/circle.dart';
import 'package:gathermap/features/circles/domain/circle_repository.dart';

import '../../../support/fake_chat_repository.dart';
import '../../../support/fake_circle_repository.dart';

Session _session() => Session(
  accessToken: 'access-token',
  tokenType: 'bearer',
  refreshToken: 'refresh-token',
  expiresIn: 3600,
  user: User(
    id: 'me',
    audience: 'authenticated',
    createdAt: DateTime(2026, 1, 1),
    email: 'me@example.com',
  ),
);

const _lea = CirclePerson(
  id: 'lea',
  displayName: 'Léa Martin',
  username: 'lea',
);
const _tom = CirclePerson(
  id: 'tom',
  displayName: 'Tom Durand',
  username: 'tom',
);

ChatSummary _eventChat(String id, String title, Duration fromNow) =>
    ChatSummary(
      id: id,
      kind: ChatKind.event,
      targetId: 'evt-$id',
      title: title,
      emoji: '🧺',
      scheduledAt: DateTime.now().add(fromNow),
    );

final _circleChat = ChatSummary(
  id: 'chat-circle',
  kind: ChatKind.circle,
  targetId: 'circle-1',
  title: 'Les Carmes',
  memberNames: const ['Léa', 'Tom'],
  unreadCount: 2,
  lastMessage: ChatPreview(
    content: 'On se retrouve place du Salin ?',
    senderId: 'lea',
    senderName: 'Léa',
    sentAt: DateTime.now().subtract(const Duration(minutes: 5)),
  ),
);

const _friendChat = ChatSummary(
  id: 'chat-friend',
  kind: ChatKind.friend,
  targetId: 'friendship-1',
  friendId: 'lea',
  friendName: 'Léa Martin',
);

/// Creating a circle also gives it a chat, as the database trigger does.
class _LinkedCircleRepository extends FakeCircleRepository {
  _LinkedCircleRepository(this.chats, {super.friends, super.circles})
    : super(viewerId: 'me');

  final FakeChatRepository chats;

  @override
  Future<String> create({
    required String ownerId,
    required String name,
    Set<String> memberIds = const {},
  }) async {
    final id = await super.create(
      ownerId: ownerId,
      name: name,
      memberIds: memberIds,
    );
    chats.summaries.add(
      ChatSummary(
        id: 'chat-$id',
        kind: ChatKind.circle,
        targetId: id,
        title: name.trim(),
      ),
    );
    return id;
  }

  @override
  Future<void> delete(String circleId) async {
    await super.delete(circleId);
    chats.summaries.removeWhere((chat) => chat.circleId == circleId);
  }

  @override
  Future<void> removeMember(String circleId, String userId) async {
    await super.removeMember(circleId, userId);
    if (userId == viewerId) {
      chats.summaries.removeWhere((chat) => chat.circleId == circleId);
    }
  }
}

Future<({FakeChatRepository chats, FakeCircleRepository circles})> _pump(
  WidgetTester tester, {
  List<ChatSummary> summaries = const [],
  Map<String, List<ChatMessage>> messages = const {},
  List<CirclePerson> friends = const [_lea, _tom],
  List<CircleDetails> circles = const [],
}) async {
  final chats = FakeChatRepository(summaries: summaries, messages: messages);
  final circleRepository = _LinkedCircleRepository(
    chats,
    friends: friends,
    circles: circles,
  );
  final auth = AuthController()..setSessionForTest(_session());
  final list = ChatListController(chats)..syncSession('me');
  addTearDown(auth.dispose);
  addTearDown(list.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: auth),
        ChangeNotifierProvider<ChatListController>.value(value: list),
        Provider<ChatRepository>.value(value: chats),
        Provider<CircleRepository>.value(value: circleRepository),
      ],
      child: MaterialApp(
        theme: AppThemes.lightTheme,
        navigatorObservers: [currentRouteObserver],
        onGenerateRoute: onGenerateAppRoute,
        home: const ChatPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (chats: chats, circles: circleRepository);
}

Finder _composer() => find.descendant(
  of: find.byKey(const ValueKey('chat-composer-field')),
  matching: find.byType(EditableText),
);

void main() {
  group('Messages list', () {
    testWidgets('shows events, then circles, then friends', (tester) async {
      await _pump(
        tester,
        summaries: [
          _friendChat,
          _circleChat,
          _eventChat('chat-evt', 'Pique-nique', const Duration(days: 1)),
        ],
      );

      final events = tester.getTopLeft(find.text('ÉVÉNEMENTS')).dy;
      final circles = tester.getTopLeft(find.text('CERCLES')).dy;
      final friends = tester.getTopLeft(find.text('AMIS')).dy;
      expect(events, lessThan(circles));
      expect(circles, lessThan(friends));

      expect(find.text('Pique-nique'), findsOneWidget);
      expect(find.text('Les Carmes'), findsOneWidget);
      expect(
        find.text('Léa : On se retrouve place du Salin ?'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('chat-unread-chat-circle')), findsOne);
      // A friend with no message yet is still listed.
      expect(find.text('Léa Martin'), findsOneWidget);
      expect(find.text('Dites bonjour 👋'), findsOneWidget);
    });

    testWidgets('an event chat leaves the list 12 hours after the start', (
      tester,
    ) async {
      await _pump(
        tester,
        summaries: [
          _eventChat('recent', 'Brunch', const Duration(hours: -2)),
          _eventChat('past', 'Marché', const Duration(hours: -13)),
        ],
      );

      expect(find.text('Brunch'), findsOneWidget);
      expect(find.text('Marché'), findsNothing);
    });

    testWidgets('a photo is previewed as such', (tester) async {
      await _pump(
        tester,
        summaries: [
          ChatSummary(
            id: 'chat-friend',
            kind: ChatKind.friend,
            targetId: 'friendship-1',
            friendId: 'lea',
            friendName: 'Léa Martin',
            lastMessage: ChatPreview(
              content: '',
              isPhoto: true,
              senderId: 'me',
              senderName: 'Moi',
              sentAt: DateTime.now(),
            ),
          ),
        ],
      );

      expect(find.text('Vous : 📷 Photo'), findsOneWidget);
    });

    testWidgets('with nothing to show it says how to start', (tester) async {
      await _pump(tester);

      expect(find.textContaining('Aucune conversation'), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-create-circle')), findsOneWidget);
    });
  });

  group('conversation', () {
    testWidgets('opens from the list and sends a message', (tester) async {
      final repos = await _pump(
        tester,
        summaries: [_friendChat],
        messages: {
          'chat-friend': [
            ChatMessage(
              id: 'm1',
              chatId: 'chat-friend',
              senderId: 'lea',
              content: 'Un café aux Carmes ?',
              sentAt: DateTime.now(),
            ),
          ],
        },
      );

      await tester.tap(find.byKey(const ValueKey('chat-row-chat-friend')));
      await tester.pumpAndSettle();

      expect(CurrentRoute.name.value, '/chats/chat-friend');
      expect(AppRoutes.isNavHidden(CurrentRoute.name.value), isTrue);
      expect(find.text('Un café aux Carmes ?'), findsOneWidget);
      expect(repos.chats.readChats, contains('chat-friend'));

      await tester.enterText(_composer(), '  Avec plaisir !  ');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('chat-composer-send')));
      await tester.pumpAndSettle();

      expect(repos.chats.sent.single.content, 'Avec plaisir !');
      expect(find.text('Avec plaisir !'), findsOneWidget);
      expect(tester.widget<EditableText>(_composer()).controller.text, isEmpty);
    });

    testWidgets('the send button waits for text', (tester) async {
      await _pump(tester, summaries: [_friendChat]);
      await tester.tap(find.byKey(const ValueKey('chat-row-chat-friend')));
      await tester.pumpAndSettle();

      final send = find.byKey(const ValueKey('chat-composer-send'));
      expect(tester.widget<IconButton>(send).onPressed, isNull);

      await tester.enterText(_composer(), '   ');
      await tester.pump();
      expect(tester.widget<IconButton>(send).onPressed, isNull);
    });
  });

  group('creating a circle', () {
    testWidgets('needs a name, then opens the new conversation', (
      tester,
    ) async {
      final repos = await _pump(tester);

      await tester.tap(find.byKey(const ValueKey('chat-create-circle')));
      await tester.pumpAndSettle();
      expect(find.text('Nouveau cercle'), findsOneWidget);

      final submit = find.byKey(const ValueKey('create-circle-submit'));
      FilledButton button() => tester.widget<FilledButton>(
        find.descendant(of: submit, matching: find.byType(FilledButton)),
      );
      expect(button().onPressed, isNull);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('create-circle-name')),
          matching: find.byType(EditableText),
        ),
        'Les copains',
      );
      await tester.pump();
      expect(button().onPressed, isNotNull);

      await tester.tap(find.byKey(const ValueKey('create-circle-friend-lea')));
      await tester.pump();
      expect(find.text('Créer avec 1 ami'), findsOneWidget);

      await tester.tap(submit);
      await tester.pumpAndSettle();

      final created = repos.circles.circles.values.single;
      expect(created.name, 'Les copains');
      expect(created.ownerId, 'me');
      expect(created.members.map((m) => m.id), ['me', 'lea']);
      // Straight into the new circle's conversation.
      expect(CurrentRoute.name.value, '/chats/chat-${created.id}');
      expect(find.text('Les copains'), findsOneWidget);
    });

    testWidgets('a circle can start with nobody else in it', (tester) async {
      final repos = await _pump(tester, friends: const []);

      await tester.tap(find.byKey(const ValueKey('chat-create-circle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('pas encore d’amis'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('create-circle-name')),
          matching: find.byType(EditableText),
        ),
        'Solo',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('create-circle-submit')));
      await tester.pumpAndSettle();

      expect(repos.circles.circles.values.single.members.single.id, 'me');
    });

    testWidgets('closing the form creates nothing', (tester) async {
      final repos = await _pump(tester);

      await tester.tap(find.byKey(const ValueKey('chat-create-circle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('create-circle-close')));
      await tester.pumpAndSettle();

      expect(repos.circles.circles, isEmpty);
      expect(find.text('Messages'), findsOneWidget);
    });
  });

  group('circle info', () {
    const owned = CircleDetails(
      id: 'circle-1',
      name: 'Les Carmes',
      ownerId: 'me',
      members: [
        CirclePerson(id: 'me', displayName: 'Moi'),
        _lea,
      ],
    );

    Future<void> openInfo(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('chat-row-chat-circle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('conversation-circle-info')));
      await tester.pumpAndSettle();
    }

    testWidgets('the owner adds a friend and removes a member', (tester) async {
      final repos = await _pump(
        tester,
        summaries: [_circleChat],
        circles: [owned],
      );
      await openInfo(tester);

      expect(find.text('MEMBRES (2)'), findsOneWidget);
      expect(find.byKey(const ValueKey('circle-delete')), findsOneWidget);
      expect(find.byKey(const ValueKey('circle-leave')), findsNothing);
      // Nobody removes the owner.
      expect(find.byKey(const ValueKey('circle-remove-me')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('circle-add-friends')));
      await tester.pumpAndSettle();
      // Léa is already in; only Tom is offered.
      expect(find.byKey(const ValueKey('circle-add-lea')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('circle-add-tom')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('circle-add-confirm')));
      await tester.pumpAndSettle();

      expect(find.text('MEMBRES (3)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('circle-remove-lea')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('circle-confirm')));
      await tester.pumpAndSettle();

      expect(repos.circles.circles['circle-1']!.members.map((m) => m.id), [
        'me',
        'tom',
      ]);
    });

    testWidgets('the owner renames the circle', (tester) async {
      final repos = await _pump(
        tester,
        summaries: [_circleChat],
        circles: [owned],
      );
      await openInfo(tester);

      await tester.tap(find.byKey(const ValueKey('circle-rename')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('circle-rename-field')),
        'Les Carmes 2',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('circle-rename-save')));
      await tester.pumpAndSettle();

      expect(repos.circles.circles['circle-1']!.name, 'Les Carmes 2');
    });

    testWidgets('deleting the circle closes its conversation', (tester) async {
      final repos = await _pump(
        tester,
        summaries: [_circleChat],
        circles: [owned],
      );
      await openInfo(tester);

      await tester.tap(find.byKey(const ValueKey('circle-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('circle-confirm')));
      await tester.pumpAndSettle();

      expect(repos.circles.circles, isEmpty);
      expect(find.text('Messages'), findsOneWidget);
      expect(find.text('Les Carmes'), findsNothing);
    });

    testWidgets('a member can only leave', (tester) async {
      final repos = await _pump(
        tester,
        summaries: [_circleChat],
        circles: const [
          CircleDetails(
            id: 'circle-1',
            name: 'Les Carmes',
            ownerId: 'lea',
            members: [
              _lea,
              CirclePerson(id: 'me', displayName: 'Moi'),
            ],
          ),
        ],
      );
      await openInfo(tester);

      expect(find.byKey(const ValueKey('circle-delete')), findsNothing);
      expect(find.byKey(const ValueKey('circle-add-friends')), findsNothing);
      expect(find.byKey(const ValueKey('circle-remove-lea')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('circle-leave')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('circle-confirm')));
      await tester.pumpAndSettle();

      expect(repos.circles.circles['circle-1']!.members.map((m) => m.id), [
        'lea',
      ]);
      expect(find.text('Messages'), findsOneWidget);
      expect(find.text('Les Carmes'), findsNothing);
    });
  });
}
