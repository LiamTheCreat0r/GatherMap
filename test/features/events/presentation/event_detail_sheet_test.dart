import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_guest_repository.dart';
import 'package:gathermap/features/events/presentation/event_guest_controller.dart';
import 'package:gathermap/features/events/presentation/widgets/event_detail_sheet.dart';
import 'package:gathermap/features/invitations/domain/event_invite_repository.dart';
import 'package:gathermap/features/invitations/domain/invite_options.dart';

import '../../invitations/support/fake_event_invite_repository.dart';

Event _event({String id = 'evt-1', DateTime? scheduledAt}) => Event(
  id: id,
  ownerId: 'owner-1',
  // 25 October next year: always upcoming, whatever day the suite runs.
  scheduledAt: scheduledAt ?? DateTime(DateTime.now().year + 1, 10, 25, 20),
  location: 'Rooftop, Place du Capitole',
  createdAt: DateTime(2026, 10, 1, 9),
  name: 'Rooftop Party',
  emojiIcon: '🎉',
  color: '#FF5A1F',
  latitude: 43.6045,
  longitude: 1.4442,
);

EventGuestBook _book() => EventGuestBook(
  organizer: const EventPerson(
    id: 'owner-1',
    displayName: 'Maya Chen',
    username: 'maya',
  ),
  guests: const [
    EventGuest(
      person: EventPerson(id: 'lea', displayName: 'Léa', username: 'lea'),
      accepted: true,
    ),
    EventGuest(
      person: EventPerson(id: 'tom', displayName: 'Tom', username: 'tom'),
      accepted: true,
    ),
    EventGuest(
      person: EventPerson(id: 'ines', displayName: 'Inès', username: 'ines'),
      accepted: null,
    ),
    EventGuest(
      person: EventPerson(id: 'marc', displayName: 'Marc', username: 'marc'),
      accepted: false,
    ),
  ],
);

class _FakeGuestRepository implements EventGuestRepository {
  _FakeGuestRepository({this.book, this.respondError, this.removeError});

  EventGuestBook? book;
  final Object? respondError;
  final Object? removeError;
  final List<String> requestedEventIds = [];
  final List<(String, bool)> answers = [];
  final List<(String, String)> removals = [];

  /// Who [respond] answers for.
  String viewer = 'ines';

  @override
  Future<EventGuestBook> fetchForEvent(
    String eventId, {
    required String ownerId,
  }) async {
    requestedEventIds.add(eventId);
    return book ?? const EventGuestBook();
  }

  @override
  Future<void> respond(String eventId, {required bool attending}) async {
    answers.add((eventId, attending));
    if (respondError != null) throw respondError!;
    book = (book ?? const EventGuestBook()).withAnswer(viewer, attending);
  }

  @override
  Future<void> removeGuest(String eventId, String userId) async {
    removals.add((eventId, userId));
    if (removeError != null) throw removeError!;
    final current = book ?? const EventGuestBook();
    book = EventGuestBook(
      organizer: current.organizer,
      guests: [
        for (final guest in current.guests)
          if (guest.person.id != userId) guest,
      ],
    );
  }

  /// Realtime signals per event id; `hasListener` tells whether the
  /// controller follows that event.
  final Map<String, StreamController<void>> changes = {};

  StreamController<void> changesFor(String eventId) =>
      changes.putIfAbsent(eventId, StreamController<void>.broadcast);

  @override
  Stream<void> watchChanges(String eventId) => changesFor(eventId).stream;
}

/// Whether the RSVP button under [key] can be tapped.
bool _tappable(WidgetTester tester, String key) =>
    tester
        .widget<InkWell>(
          find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(InkWell),
          ),
        )
        .onTap !=
    null;

/// Whether the RSVP button under [key] is marked as the viewer's answer.
bool _selected(WidgetTester tester, String key) =>
    tester
        .widget<Semantics>(
          find
              .descendant(
                of: find.byKey(ValueKey(key)),
                matching: find.byType(Semantics),
              )
              .first,
        )
        .properties
        .selected ==
    true;

Widget _harness(
  Event event,
  EventGuestController controller, {
  VoidCallback? onClose,
  String? currentUserId,
  double height = 700,
  EventInviteRepository? inviteRepository,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<EventGuestController>.value(value: controller),
      Provider<EventInviteRepository>.value(
        value: inviteRepository ?? FakeEventInviteRepository(),
      ),
    ],
    child: MaterialApp(
      theme: AppThemes.darkTheme,
      home: Scaffold(
        body: SizedBox(
          width: 390,
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: EventDetailSheet(
                  event: event,
                  onClose: onClose ?? () {},
                  currentUserId: currentUserId,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Expands the sheet and opens the guests tab.
Future<void> _openGuestsTab(WidgetTester tester) async {
  await tester.drag(
    find.byKey(const ValueKey('event-detail-handle')),
    const Offset(0, -600),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('INVITÉS'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('compact sheet shows event summary and RSVP actions', (
    tester,
  ) async {
    final repository = _FakeGuestRepository(book: _book());
    final controller = EventGuestController(repository);
    addTearDown(controller.dispose);

    await tester.pumpWidget(_harness(_event(), controller));
    await tester.pumpAndSettle();

    expect(find.text('Rooftop Party'), findsOneWidget);
    expect(find.text('À venir'), findsOneWidget);
    expect(find.textContaining('25 oct.'), findsOneWidget);
    expect(find.textContaining('peut-être', findRichText: true), findsNothing);
    // The answer counts are the RSVP buttons; there is no separate bar.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('rsvp-attend')),
        // The organiser plus the two guests who said yes.
        matching: find.text('3 présents', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('rsvp-decline')),
        matching: find.text('1 absent', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(find.text('Je viens'), findsNothing);
    expect(find.text('Absent'), findsNothing);
    expect(repository.requestedEventIds, ['evt-1']);
  });

  testWidgets('shows the organiser returned with the guest book', (
    tester,
  ) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_harness(_event(), controller));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('organisé par', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('dragging up expands the sheet', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_harness(_event(), controller));
    await tester.pumpAndSettle();

    final panel = find.byKey(const ValueKey('event-detail-panel'));
    final before = tester.getTopLeft(panel).dy;

    await tester.drag(
      find.byKey(const ValueKey('event-detail-handle')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();

    final after = tester.getTopLeft(panel).dy;
    expect(after, lessThan(before));
    expect(after, moreOrLessEquals(0, epsilon: 1));
  });

  testWidgets('dragging the header expands the sheet', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_harness(_event(), controller));
    await tester.pumpAndSettle();

    final panel = find.byKey(const ValueKey('event-detail-panel'));
    final before = tester.getTopLeft(panel).dy;

    await tester.drag(
      find.byKey(const ValueKey('event-detail-header')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();

    final after = tester.getTopLeft(panel).dy;
    expect(after, lessThan(before));
    expect(after, moreOrLessEquals(0, epsilon: 1));
  });

  group('flicking', () {
    late EventGuestController controller;
    var closed = false;

    Finder panel() => find.byKey(const ValueKey('event-detail-panel'));
    Finder handle() => find.byKey(const ValueKey('event-detail-handle'));

    Future<double> pumpCompact(WidgetTester tester) async {
      closed = false;
      controller = EventGuestController(_FakeGuestRepository(book: _book()));
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _harness(_event(), controller, onClose: () => closed = true),
      );
      await tester.pumpAndSettle();
      return tester.getTopLeft(panel()).dy;
    }

    testWidgets('a short flick up on the handle expands the sheet', (
      tester,
    ) async {
      await pumpCompact(tester);

      await tester.fling(handle(), const Offset(0, -80), 1500);
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(panel()).dy, moreOrLessEquals(0, epsilon: 1));
    });

    testWidgets('a short flick up on the header expands the sheet', (
      tester,
    ) async {
      await pumpCompact(tester);

      await tester.fling(
        find.byKey(const ValueKey('event-detail-header')),
        const Offset(0, -80),
        1500,
      );
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(panel()).dy, moreOrLessEquals(0, epsilon: 1));
    });

    testWidgets('a short slow drag up snaps back to compact', (tester) async {
      final compactTop = await pumpCompact(tester);

      await tester.timedDrag(
        handle(),
        const Offset(0, -80),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(panel()).dy,
        moreOrLessEquals(compactTop, epsilon: 1),
      );
    });

    testWidgets('a short flick down from expanded returns to compact', (
      tester,
    ) async {
      final compactTop = await pumpCompact(tester);
      await tester.fling(handle(), const Offset(0, -80), 1500);
      await tester.pumpAndSettle();

      await tester.fling(handle(), const Offset(0, 80), 1500);
      await tester.pumpAndSettle();

      expect(closed, isFalse);
      expect(
        tester.getTopLeft(panel()).dy,
        moreOrLessEquals(compactTop, epsilon: 1),
      );
    });

    testWidgets('a short flick down from compact closes the sheet', (
      tester,
    ) async {
      await pumpCompact(tester);

      // Short enough that a slow release here snaps back instead (see below).
      await tester.fling(handle(), const Offset(0, 50), 800);
      await tester.pumpAndSettle();

      expect(closed, isTrue);
    });

    testWidgets('a short slow drag down from compact snaps back', (
      tester,
    ) async {
      final compactTop = await pumpCompact(tester);

      await tester.timedDrag(
        handle(),
        const Offset(0, 50),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();

      expect(closed, isFalse);
      expect(
        tester.getTopLeft(panel()).dy,
        moreOrLessEquals(compactTop, epsilon: 1),
      );
    });
  });

  group('dragging the content', () {
    late EventGuestController controller;
    var closed = false;

    Finder panel() => find.byKey(const ValueKey('event-detail-panel'));
    Finder content() => find.byKey(const ValueKey('event-detail-scroll'));
    double sheetTop(WidgetTester tester) => tester.getTopLeft(panel()).dy;

    /// The tab strip: content that, unlike the header, never used to move
    /// the sheet.
    Finder tabs() => find.text('APERÇU');

    Future<double> pumpCompact(WidgetTester tester) async {
      closed = false;
      controller = EventGuestController(_FakeGuestRepository(book: _book()));
      addTearDown(controller.dispose);
      // Tall enough that the compact sheet shows the tab strip.
      tester.view
        ..physicalSize = const Size(390, 1200)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _harness(
          _event(),
          controller,
          onClose: () => closed = true,
          height: 1100,
        ),
      );
      await tester.pumpAndSettle();
      return sheetTop(tester);
    }

    /// Drags like a finger does, in many small moves.
    Future<void> slowDrag(
      WidgetTester tester,
      Finder finder,
      double dy, {
      int steps = 30,
    }) async {
      final gesture = await tester.startGesture(tester.getCenter(finder));
      for (var i = 0; i < steps; i++) {
        await gesture.moveBy(Offset(0, dy / steps));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Hold still before lifting, so the release carries no velocity.
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    testWidgets('up expands the sheet', (tester) async {
      await pumpCompact(tester);

      await slowDrag(tester, tabs(), -800);

      expect(sheetTop(tester), moreOrLessEquals(0, epsilon: 1));
    });

    testWidgets('a short flick up expands the sheet', (tester) async {
      await pumpCompact(tester);

      await tester.fling(tabs(), const Offset(0, -80), 1500);
      await tester.pumpAndSettle();

      expect(sheetTop(tester), moreOrLessEquals(0, epsilon: 1));
    });

    testWidgets('down from compact closes the sheet', (tester) async {
      await pumpCompact(tester);

      await slowDrag(tester, tabs(), 300);

      expect(closed, isTrue);
    });

    testWidgets('scrolls an expanded sheet before moving it', (tester) async {
      // The usual size, where the expanded content is taller than the sheet.
      closed = false;
      controller = EventGuestController(_FakeGuestRepository(book: _book()));
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _harness(_event(), controller, onClose: () => closed = true),
      );
      await tester.pumpAndSettle();
      final compactTop = sheetTop(tester);
      await slowDrag(
        tester,
        find.byKey(const ValueKey('event-detail-handle')),
        -500,
      );
      final tabTop = tester.getTopLeft(find.text('APERÇU')).dy;

      // Up: the sheet is full, so the content scrolls.
      await slowDrag(tester, content(), -40, steps: 8);
      expect(sheetTop(tester), moreOrLessEquals(0, epsilon: 1));
      expect(tester.getTopLeft(find.text('APERÇU')).dy, lessThan(tabTop));

      // Down: the content scrolls back to its top, then the sheet follows,
      // in the same drag.
      await slowDrag(tester, content(), 400);
      expect(
        tester.getTopLeft(find.text('APERÇU')).dy,
        greaterThan(tabTop),
        reason: 'the sheet moved down with the content at its top',
      );
      expect(sheetTop(tester), moreOrLessEquals(compactTop, epsilon: 1));
      expect(closed, isFalse);
    });
  });

  testWidgets('dragging down closes the sheet', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);
    var closed = false;

    await tester.pumpWidget(
      _harness(_event(), controller, onClose: () => closed = true),
    );
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const ValueKey('event-detail-handle')),
      const Offset(0, 240),
    );
    await tester.pumpAndSettle();

    expect(closed, isTrue);
  });

  testWidgets('guest tab lists invitations with their answers', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_harness(_event(), controller));
    await tester.pumpAndSettle();

    // Expand with the drag handle so the tab strip is visible.
    await tester.drag(
      find.byKey(const ValueKey('event-detail-handle')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('INVITÉS'));
    await tester.pumpAndSettle();

    expect(find.text('Léa'), findsOneWidget);
    expect(find.text('Tom'), findsOneWidget);
    expect(find.text('Inès'), findsOneWidget);
    expect(find.text('Marc'), findsOneWidget);
    expect(find.text('Présent'), findsNWidgets(2));
    expect(find.text('En attente'), findsOneWidget);
    expect(find.text('Absent'), findsOneWidget);
  });

  testWidgets('the organiser sees the guest list editing controls', (
    tester,
  ) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _harness(_event(), controller, currentUserId: 'owner-1'),
    );
    await tester.pumpAndSettle();
    await _openGuestsTab(tester);

    expect(find.byKey(const ValueKey('event-manage-guests')), findsOneWidget);
    expect(find.byKey(const ValueKey('guest-remove-lea')), findsOneWidget);
    // The organiser cannot remove themselves.
    expect(find.byKey(const ValueKey('guest-remove-owner-1')), findsNothing);
  });

  testWidgets('a guest cannot edit the guest list', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _harness(_event(), controller, currentUserId: 'lea'),
    );
    await tester.pumpAndSettle();
    await _openGuestsTab(tester);

    expect(find.byKey(const ValueKey('event-manage-guests')), findsNothing);
    expect(find.byKey(const ValueKey('guest-remove-lea')), findsNothing);
  });

  testWidgets('the organiser removes a guest after confirming', (tester) async {
    final repository = _FakeGuestRepository(book: _book());
    final controller = EventGuestController(repository);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _harness(_event(), controller, currentUserId: 'owner-1'),
    );
    await tester.pumpAndSettle();
    await _openGuestsTab(tester);

    await tester.tap(find.byKey(const ValueKey('guest-remove-lea')));
    await tester.pumpAndSettle();
    expect(find.text('Retirer Léa ?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('event-guest-remove-confirm')));
    await tester.pumpAndSettle();

    expect(repository.removals, [('evt-1', 'lea')]);
    expect(find.text('Léa'), findsNothing);
    expect(repository.requestedEventIds, ['evt-1', 'evt-1']);
  });

  testWidgets('a failed guest removal is explained and keeps the row', (
    tester,
  ) async {
    final repository = _FakeGuestRepository(
      book: _book(),
      removeError: StateError('refusé'),
    );
    final controller = EventGuestController(repository);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _harness(_event(), controller, currentUserId: 'owner-1'),
    );
    await tester.pumpAndSettle();
    await _openGuestsTab(tester);

    await tester.tap(find.byKey(const ValueKey('guest-remove-lea')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('event-guest-remove-confirm')));
    await tester.pumpAndSettle();

    expect(find.textContaining('refusé'), findsOneWidget);
    expect(find.text('Léa'), findsOneWidget);
    expect(repository.requestedEventIds, ['evt-1']);
  });

  testWidgets('the organiser edits the guest list from the guests tab', (
    tester,
  ) async {
    final repository = _FakeGuestRepository(book: _book());
    final controller = EventGuestController(repository);
    addTearDown(controller.dispose);
    final invites = FakeEventInviteRepository(
      options: sampleInviteOptions,
      selection: const InviteSelection(friendIds: {'lea'}),
    );

    await tester.pumpWidget(
      _harness(
        _event(),
        controller,
        currentUserId: 'owner-1',
        inviteRepository: invites,
      ),
    );
    await tester.pumpAndSettle();
    await _openGuestsTab(tester);

    await tester.tap(find.byKey(const ValueKey('event-manage-guests')));
    await tester.pumpAndSettle();

    expect(find.text('Modifier les invités'), findsOneWidget);
    expect(find.text('Invités de Rooftop Party'), findsOneWidget);
    expect(invites.selectionLoadedFor, 'evt-1');

    await tester.tap(find.byKey(const ValueKey('invite-skip')));
    await tester.pumpAndSettle();

    // Coming back reloads the guest book.
    expect(repository.requestedEventIds, ['evt-1', 'evt-1']);
  });

  testWidgets('placeholder tabs render their empty state', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_harness(_event(), controller));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const ValueKey('event-detail-handle')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('PHOTOS'));
    await tester.pumpAndSettle();

    expect(find.text('Aucune photo'), findsOneWidget);
  });

  testWidgets('nobody signed in: the counts show, nothing to tap', (
    tester,
  ) async {
    final repository = _FakeGuestRepository(book: _book());
    final controller = EventGuestController(repository);
    addTearDown(controller.dispose);

    await tester.pumpWidget(_harness(_event(), controller));
    await tester.pumpAndSettle();

    expect(_tappable(tester, 'rsvp-attend'), isFalse);
    expect(_tappable(tester, 'rsvp-decline'), isFalse);
    expect(find.text('3 présents', findRichText: true), findsOneWidget);
  });

  testWidgets('a guest answers « Je viens », then changes their mind', (
    tester,
  ) async {
    final repository = _FakeGuestRepository(book: _book());
    final controller = EventGuestController(repository);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _harness(_event(), controller, currentUserId: 'ines'),
    );
    await tester.pumpAndSettle();
    expect(_tappable(tester, 'rsvp-attend'), isTrue);
    expect(_tappable(tester, 'rsvp-decline'), isTrue);
    expect(_selected(tester, 'rsvp-attend'), isFalse);
    expect(_selected(tester, 'rsvp-decline'), isFalse);

    await tester.tap(find.byKey(const ValueKey('rsvp-attend')));
    await tester.pumpAndSettle();

    expect(repository.answers, [('evt-1', true)]);
    expect(_selected(tester, 'rsvp-attend'), isTrue);
    expect(find.text('4 présents', findRichText: true), findsOneWidget);

    // The answer already given is not sent again.
    await tester.tap(find.byKey(const ValueKey('rsvp-attend')));
    await tester.pumpAndSettle();
    expect(repository.answers, hasLength(1));

    await tester.tap(find.byKey(const ValueKey('rsvp-decline')));
    await tester.pumpAndSettle();

    expect(repository.answers.last, ('evt-1', false));
    expect(_selected(tester, 'rsvp-decline'), isTrue);
    expect(_selected(tester, 'rsvp-attend'), isFalse);
    expect(find.text('3 présents', findRichText: true), findsOneWidget);
    expect(find.text('2 absents', findRichText: true), findsOneWidget);
  });

  testWidgets('a refused answer is rolled back and explained', (tester) async {
    final repository = _FakeGuestRepository(
      book: _book(),
      respondError: const RsvpException(RsvpErrorKind.notInvited),
    );
    final controller = EventGuestController(repository);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _harness(_event(), controller, currentUserId: 'ines'),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('rsvp-attend')));
    await tester.pumpAndSettle();

    expect(find.text('Tu n’es pas invité à cet événement.'), findsOneWidget);
    expect(_selected(tester, 'rsvp-attend'), isFalse);
    expect(find.text('3 présents', findRichText: true), findsOneWidget);
  });

  testWidgets('a started event no longer takes answers', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _harness(
        _event(scheduledAt: DateTime.now().subtract(const Duration(hours: 1))),
        controller,
        currentUserId: 'lea',
      ),
    );
    await tester.pumpAndSettle();

    expect(_tappable(tester, 'rsvp-attend'), isFalse);
    expect(_tappable(tester, 'rsvp-decline'), isFalse);
    // Léa's answer still shows.
    expect(_selected(tester, 'rsvp-attend'), isTrue);
  });

  testWidgets('the organiser cannot answer their own event', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _harness(_event(), controller, currentUserId: 'owner-1'),
    );
    await tester.pumpAndSettle();

    expect(_tappable(tester, 'rsvp-attend'), isFalse);
    expect(_tappable(tester, 'rsvp-decline'), isFalse);
    // The counts still show.
    expect(find.text('3 présents', findRichText: true), findsOneWidget);
  });

  testWidgets('the guest tab lists the organiser first', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_harness(_event(), controller));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('event-detail-handle')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('INVITÉS'));
    await tester.pumpAndSettle();

    expect(find.text('Organisateur'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Organisateur')).dy,
      lessThan(tester.getTopLeft(find.text('Présent').first).dy),
    );
  });

  testWidgets('the overview has no emoji banner', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_harness(_event(), controller));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('event-detail-handle')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();

    // Only the header's emoji; the overview starts with « À PROPOS ».
    expect(find.text('🎉'), findsOneWidget);
    expect(find.text('À PROPOS'), findsOneWidget);
  });

  testWidgets('close button calls onClose', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    var closed = false;
    await tester.pumpWidget(
      _harness(_event(), controller, onClose: () => closed = true),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('event-detail-close')));
    await tester.pump();

    expect(closed, isTrue);
  });

  testWidgets('past events are labelled Passé', (tester) async {
    final controller = EventGuestController(
      _FakeGuestRepository(book: _book()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _harness(
        _event(scheduledAt: DateTime.now().subtract(const Duration(days: 2))),
        controller,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Passé'), findsOneWidget);
  });
}
