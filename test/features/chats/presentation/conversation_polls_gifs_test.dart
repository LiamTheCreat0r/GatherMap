import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/chats/domain/chat_message.dart';
import 'package:gathermap/features/chats/domain/gif.dart';
import 'package:gathermap/features/chats/domain/poll.dart';
import 'package:gathermap/features/chats/presentation/conversation_controller.dart';
import 'package:gathermap/features/chats/presentation/widgets/conversation_view.dart';

import '../../../support/fake_chat_repository.dart';

class _FakeGifs implements GifSearch {
  final List<String> queries = [];

  static const _gif = Gif(
    id: 'party',
    url: 'https://media.giphy.com/media/party/200w.gif',
    previewUrl: 'https://media.giphy.com/media/party/200w_d.gif',
    title: 'Party',
  );

  @override
  Future<List<Gif>> trending({int limit = 24}) async => const [_gif];

  @override
  Future<List<Gif>> search(String query, {int limit = 24}) async {
    queries.add(query);
    return const [_gif];
  }
}

Future<ConversationController> _pump(
  WidgetTester tester,
  FakeChatRepository chats, {
  GifSearch? gifs,
}) async {
  final controller = ConversationController(
    chats,
    userId: 'me',
    refreshDelay: Duration.zero,
  )..open('chat-1');
  addTearDown(controller.dispose);
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MultiProvider(
      providers: [Provider<GifSearch?>.value(value: gifs)],
      child: MaterialApp(
        theme: AppThemes.lightTheme,
        home: Scaffold(body: ConversationView(controller: controller)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Poll _poll() => const Poll(
  id: 'p1',
  messageId: 'm-poll',
  chatId: 'chat-1',
  authorId: 'me',
  question: 'On mange où ?',
  options: [
    PollOption(id: 'a', label: 'Pizzeria'),
    PollOption(id: 'b', label: 'Crêperie'),
  ],
  votes: {
    'a': {'lea'},
    'b': {},
  },
);

void main() {
  testWidgets('a poll shows its counts, takes a vote and can be closed', (
    tester,
  ) async {
    final chats = FakeChatRepository(
      messages: {
        'chat-1': [
          ChatMessage(
            id: 'm-poll',
            chatId: 'chat-1',
            senderId: 'me',
            content: 'On mange où ?',
            sentAt: DateTime.now(),
            kind: MessageKind.poll,
          ),
        ],
      },
      polls: {
        'chat-1': [_poll()],
      },
    );
    await _pump(tester, chats);

    expect(find.text('On mange où ?'), findsOneWidget);
    expect(find.text('SONDAGE · UN SEUL CHOIX'), findsOneWidget);
    expect(find.text('1 votant'), findsOneWidget);

    await tester.tap(find.text('Crêperie'));
    await tester.pumpAndSettle();

    expect(chats.polls['chat-1']!.single.choicesOf('me'), {'b'});
    expect(find.text('2 votants'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('poll-close-p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('poll-close-confirm')));
    await tester.pumpAndSettle();

    expect(chats.polls['chat-1']!.single.isClosed, isTrue);
    expect(find.text('SONDAGE CLOS'), findsOneWidget);
    expect(find.byKey(const ValueKey('poll-close-p1')), findsNothing);
  });

  testWidgets('the composer creates a multiple-choice poll', (tester) async {
    final chats = FakeChatRepository();
    await _pump(tester, chats);

    await tester.tap(find.byKey(const ValueKey('chat-composer-attach')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('chat-attach-gif')),
      findsNothing,
      reason: 'no GIF search configured',
    );
    await tester.tap(find.byKey(const ValueKey('chat-attach-poll')));
    await tester.pumpAndSettle();

    Finder field(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field('poll-form-question'), 'Quel soir ?');
    await tester.enterText(field('poll-form-option-0'), 'Vendredi');
    await tester.enterText(field('poll-form-option-1'), 'Samedi');
    await tester.tap(find.byKey(const ValueKey('poll-form-add-option')));
    await tester.pumpAndSettle();
    await tester.enterText(field('poll-form-option-2'), 'Dimanche');
    await tester.tap(find.byKey(const ValueKey('poll-form-multiple')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('poll-form-submit')));
    await tester.tap(find.byKey(const ValueKey('poll-form-submit')));
    await tester.pumpAndSettle();

    final poll = chats.polls['chat-1']!.single;
    expect(poll.question, 'Quel soir ?');
    expect(poll.options.map((o) => o.label), [
      'Vendredi',
      'Samedi',
      'Dimanche',
    ]);
    expect(poll.allowsMultiple, isTrue);
    expect(find.text('SONDAGE · PLUSIEURS CHOIX'), findsOneWidget);
  });

  testWidgets('an incomplete poll stays open with the reason', (tester) async {
    final chats = FakeChatRepository();
    await _pump(tester, chats);

    await tester.tap(find.byKey(const ValueKey('chat-composer-attach')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-attach-poll')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('poll-form-submit')));
    await tester.pumpAndSettle();

    expect(find.text('Posez une question.'), findsOneWidget);
    expect(chats.polls, isEmpty);
  });

  testWidgets('a GIF is picked from the search and sent', (tester) async {
    final chats = FakeChatRepository();
    final gifs = _FakeGifs();
    await _pump(tester, chats, gifs: gifs);

    await tester.tap(find.byKey(const ValueKey('chat-composer-attach')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-attach-gif')));
    await tester.pumpAndSettle();

    expect(find.text('Powered by GIPHY'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('gif-search-field')),
      'fête',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(gifs.queries, ['fête']);

    await tester.tap(find.byKey(const ValueKey('gif-party')));
    await tester.pumpAndSettle();

    expect(chats.sentGifs.single.gif.url, _FakeGifs._gif.url);
    final shown = tester.widget<Image>(find.byType(Image));
    expect((shown.image as NetworkImage).url, _FakeGifs._gif.url);
  });
}
