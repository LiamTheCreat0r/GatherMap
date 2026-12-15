import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/invitations/domain/event_invite_repository.dart';
import 'package:gathermap/features/invitations/domain/invite_options.dart';
import 'package:gathermap/features/invitations/presentation/event_invite_page.dart';

import '../support/fake_event_invite_repository.dart';

final _event = Event(
  id: 'event-1',
  ownerId: 'owner-1',
  scheduledAt: DateTime(DateTime.now().year + 1, 6, 1, 20),
  location: 'Place du Capitole',
  createdAt: null,
  name: 'Apéro',
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: 43.6,
  longitude: 1.44,
);

void main() {
  late FakeEventInviteRepository repository;
  late bool closed;

  /// Pushes the page over a home screen, so popping it can be observed.
  Future<void> openPage(
    WidgetTester tester, {
    InviteOptions options = sampleInviteOptions,
    Object? sendFailure,
    Object? selectionFailure,
    InviteSelection selection = const InviteSelection(),
    bool editing = false,
  }) async {
    repository = FakeEventInviteRepository(
      options: options,
      sendFailure: sendFailure,
      selection: selection,
      selectionFailure: selectionFailure,
    );
    closed = false;
    await tester.pumpWidget(
      Provider<EventInviteRepository>.value(
        value: repository,
        child: MaterialApp(
          theme: AppThemes.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  await showEventInvitePage(context, _event, editing: editing);
                  closed = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('lists the organiser’s circles and friends', (tester) async {
    await openPage(tester);

    expect(repository.loadedFor, 'owner-1');
    expect(find.text('Qui inviter à Apéro ?'), findsOneWidget);
    expect(find.text('Coloc'), findsOneWidget);
    expect(find.text('2 membres'), findsOneWidget);
    // An unnamed circle is shown by its members.
    expect(find.text('Marc'), findsOneWidget);
    expect(find.text('Léa Martin'), findsOneWidget);
    expect(find.text('@lea'), findsOneWidget);
    expect(find.text('Terminer'), findsOneWidget);
  });

  testWidgets('sends the ticked friends and circles, then closes', (
    tester,
  ) async {
    await openPage(tester);

    await tester.tap(find.byKey(const ValueKey('invite-friend-lea')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('invite-circle-coloc')));
    await tester.pump();
    expect(find.text('Inviter (2)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('invite-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(repository.sent.single.eventId, 'event-1');
    expect(repository.sent.single.friendIds, {'lea'});
    expect(repository.sent.single.circleIds, {'coloc'});
    expect(closed, isTrue);
  });

  testWidgets('skipping closes without inviting anyone', (tester) async {
    await openPage(tester);
    await tester.tap(find.byKey(const ValueKey('invite-friend-lea')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('invite-skip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(repository.sent, isEmpty);
    expect(closed, isTrue);
  });

  testWidgets('a failed send stays open with the error', (tester) async {
    await openPage(tester, sendFailure: StateError('offline'));
    await tester.tap(find.byKey(const ValueKey('invite-friend-lea')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('invite-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(closed, isFalse);
    expect(find.textContaining('offline'), findsOneWidget);
    expect(find.text('Inviter (1)'), findsOneWidget);
  });

  testWidgets('without friends or circles it says so and can finish', (
    tester,
  ) async {
    await openPage(tester, options: const InviteOptions());

    expect(
      find.text('Aucun ami ni cercle à inviter pour l’instant.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Terminer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(closed, isTrue);
  });

  testWidgets('edit mode pre-ticks the stored guests and saves changes', (
    tester,
  ) async {
    await openPage(
      tester,
      editing: true,
      selection: const InviteSelection(
        friendIds: {'lea'},
        circleIds: {'coloc'},
      ),
    );

    expect(find.text('Modifier les invités'), findsOneWidget);
    expect(find.text('Invités de Apéro'), findsOneWidget);
    expect(find.text('Annuler'), findsOneWidget);
    expect(find.text('Enregistrer'), findsOneWidget);
    expect(repository.selectionLoadedFor, 'event-1');

    await tester.tap(find.byKey(const ValueKey('invite-friend-lea')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('invite-friend-tom')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('invite-friend-tom')));
    await tester.pump();
    expect(find.text('Enregistrer (2)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('invite-send')));
    await tester.pumpAndSettle();
    // Unticking Léa removes a stored invitation, so the page asks first.
    expect(find.text('Retirer 1 invitation ?'), findsOneWidget);
    expect(repository.saved, isEmpty);

    await tester.tap(find.byKey(const ValueKey('invite-remove-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final call = repository.saved.single;
    expect(call.eventId, 'event-1');
    expect(call.initial.friendIds, {'lea'});
    expect(call.next.friendIds, {'tom'});
    expect(call.initial.circleIds, {'coloc'});
    expect(call.next.circleIds, {'coloc'});
    expect(closed, isTrue);
  });

  testWidgets('declining the removal confirmation keeps the page open', (
    tester,
  ) async {
    await openPage(
      tester,
      editing: true,
      selection: const InviteSelection(friendIds: {'lea'}),
    );

    await tester.tap(find.byKey(const ValueKey('invite-friend-lea')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('invite-send')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annuler').last);
    await tester.pumpAndSettle();

    expect(repository.saved, isEmpty);
    expect(closed, isFalse);
    expect(find.text('Enregistrer (1)'), findsOneWidget);
  });

  testWidgets('adding guests only saves without asking', (tester) async {
    await openPage(
      tester,
      editing: true,
      selection: const InviteSelection(friendIds: {'lea'}),
    );

    await tester.ensureVisible(find.byKey(const ValueKey('invite-friend-tom')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('invite-friend-tom')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('invite-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey('invite-remove-confirm')), findsNothing);
    expect(repository.saved.single.next.friendIds, {'lea', 'tom'});
    expect(closed, isTrue);
  });

  testWidgets('cancelling edit mode closes without saving', (tester) async {
    await openPage(
      tester,
      editing: true,
      selection: const InviteSelection(friendIds: {'lea'}),
    );

    await tester.tap(find.byKey(const ValueKey('invite-friend-lea')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('invite-skip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(repository.saved, isEmpty);
    expect(closed, isTrue);
  });
}
