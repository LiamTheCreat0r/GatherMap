import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/chats/domain/chat_message.dart';
import 'package:gathermap/features/chats/domain/chat_repository.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_guest_repository.dart';
import 'package:gathermap/features/events/presentation/event_guest_controller.dart';
import 'package:gathermap/features/events/presentation/widgets/event_detail_sheet.dart';

import '../../../support/fake_chat_repository.dart';

class _NoGuests implements EventGuestRepository {
  @override
  Future<EventGuestBook> fetchForEvent(
    String eventId, {
    required String ownerId,
  }) async => const EventGuestBook();

  @override
  Future<void> respond(String eventId, {required bool attending}) async {}

  @override
  Future<void> removeGuest(String eventId, String userId) async {}

  @override
  Stream<void> watchChanges(String eventId) => const Stream.empty();
}

/// Two days ago: long gone from the Messages list.
final _pastEvent = Event(
  id: 'evt-1',
  ownerId: 'owner-1',
  scheduledAt: DateTime.now().subtract(const Duration(days: 2)),
  location: 'Prairie des Filtres',
  createdAt: null,
  name: 'Pique-nique',
  emojiIcon: '🧺',
  color: '#FF5A1F',
  latitude: 43.6,
  longitude: 1.44,
);

Future<FakeChatRepository> _pump(
  WidgetTester tester, {
  String? currentUserId = 'me',
}) async {
  final chats = FakeChatRepository(
    eventChats: {'evt-1': 'chat-evt'},
    messages: {
      'chat-evt': [
        ChatMessage(
          id: 'm1',
          chatId: 'chat-evt',
          senderId: 'lea',
          senderName: 'Léa',
          content: 'Merci pour hier !',
          sentAt: DateTime.now().subtract(const Duration(days: 1)),
        ),
      ],
    },
  );
  final guests = EventGuestController(_NoGuests());
  addTearDown(guests.dispose);
  // A phone-sized surface, so the sheet's tab strip is on screen.
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<EventGuestController>.value(value: guests),
        Provider<ChatRepository>.value(value: chats),
      ],
      child: MaterialApp(
        theme: AppThemes.lightTheme,
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 844,
            child: Stack(
              children: [
                Positioned.fill(
                  child: EventDetailSheet(
                    event: _pastEvent,
                    onClose: () {},
                    currentUserId: currentUserId,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('CHAT'));
  await tester.pumpAndSettle();
  return chats;
}

void main() {
  testWidgets('a past event keeps its chat in the sheet, still writable', (
    tester,
  ) async {
    final chats = await _pump(tester);

    expect(find.text('Merci pour hier !'), findsOneWidget);
    expect(find.text('Léa'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('chat-composer-field')),
        matching: find.byType(EditableText),
      ),
      'Avec plaisir',
    );
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('chat-composer-send')),
    );
    await tester.tap(find.byKey(const ValueKey('chat-composer-send')));
    await tester.pumpAndSettle();

    expect(chats.sent.single.chatId, 'chat-evt');
    expect(find.text('Avec plaisir'), findsOneWidget);
  });

  testWidgets('signed out, the tab asks to sign in', (tester) async {
    await _pump(tester, currentUserId: null);

    expect(find.textContaining('Connectez-vous'), findsOneWidget);
  });
}
