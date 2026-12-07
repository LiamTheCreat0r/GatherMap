import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/events/domain/bring_item.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/presentation/bring_list_controller.dart';
import 'package:gathermap/features/events/presentation/widgets/bring_list_tab.dart';

import '../support/fake_bring_list_repository.dart';

final _start = DateTime(2026, 12, 24, 20);
final _before = _start.subtract(const Duration(days: 1));
final _after = _start.add(const Duration(hours: 1));

Event _event() => Event(
  id: 'evt',
  ownerId: 'owner',
  scheduledAt: _start,
  location: 'Chez Maya',
  createdAt: DateTime(2026, 11, 1),
  name: 'Réveillon',
  emojiIcon: '🎄',
  color: '#FF5A1F',
  isPublic: true,
  latitude: null,
  longitude: null,
);

BringCommitment _c(String user, int quantity, {String item = 'beers'}) =>
    BringCommitment(
      id: 'c-$user-$item',
      itemId: item,
      person: EventPerson(id: user, displayName: user),
      quantity: quantity,
    );

BringItem _item({
  String id = 'beers',
  String name = 'Bières',
  int quantity = 12,
  String? note = 'bouteilles',
  String authorId = 'bob',
  List<BringCommitment> commitments = const [],
}) => BringItem(
  id: id,
  eventId: 'evt',
  authorId: authorId,
  name: name,
  quantity: quantity,
  note: note,
  createdAt: DateTime(2026, 11, 2),
  commitments: commitments,
);

void main() {
  late FakeBringListRepository repository;
  late BringListController controller;

  setUp(() {
    repository = FakeBringListRepository();
    controller = BringListController(repository);
    addTearDown(controller.dispose);
    addTearDown(repository.dispose);
  });

  Future<void> mount(
    WidgetTester tester, {
    String? viewer = 'alice',
    bool accepted = true,
    DateTime? now,
    List<BringItem>? items,
  }) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider<BringListController>.value(
        value: controller,
        child: MaterialApp(
          theme: AppThemes.darkTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: BringListTab(
                event: _event(),
                viewerId: viewer,
                viewerAccepted: accepted,
                now: now ?? _before,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(); // post-frame open()
    if (items != null) {
      repository.emit(items);
      await tester.pump();
    }
  }

  Future<void> settleSheet(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('US1 viewing and adding', () {
    testWidgets('opens the event list and shows the empty state', (
      tester,
    ) async {
      await mount(tester, items: const []);

      expect(repository.watchedEventIds, ['evt']);
      expect(find.text('Rien n’est encore prévu'), findsOneWidget);
      expect(
        find.text('Ajoute le premier élément à apporter.'),
        findsOneWidget,
      );
    });

    testWidgets('renders items with their totals and contributors', (
      tester,
    ) async {
      await mount(
        tester,
        items: [
          _item(commitments: [_c('carol', 8)]),
          _item(
            id: 'chips',
            name: 'Chips',
            quantity: 3,
            note: 'paquets',
            commitments: [_c('dan', 3, item: 'chips')],
          ),
        ],
      );

      expect(find.text('8 / 12 bouteilles'), findsOneWidget);
      expect(find.text('Manque 4'), findsOneWidget);
      expect(find.text('3 / 3 paquets'), findsOneWidget);
      expect(find.text('Couvert'), findsOneWidget);
      expect(find.text('carol ×8'), findsOneWidget);
      // Needed items come before covered ones.
      expect(
        tester.getTopLeft(find.text('Bières')).dy,
        lessThan(tester.getTopLeft(find.text('Chips')).dy),
      );
    });

    testWidgets('an attendee can add an item with trimmed values', (
      tester,
    ) async {
      await mount(tester, items: const []);

      await tester.tap(find.byKey(const ValueKey('bring-add')));
      await settleSheet(tester);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('bring-form-name')),
          matching: find.byType(EditableText),
        ),
        '  Chips ',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('bring-form-note')),
          matching: find.byType(EditableText),
        ),
        'paquets',
      );
      await tester.tap(find.byKey(const ValueKey('stepper-plus')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('stepper-plus')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('bring-form-submit')));
      await settleSheet(tester);

      final (name, args) = repository.calls.single;
      expect(name, 'add');
      final draft = args as NewBringItem;
      expect(draft.name, 'Chips');
      expect(draft.quantity, 3);
      expect(draft.note, 'paquets');
      expect(draft.authorId, 'alice');
      expect(draft.eventId, 'evt');
    });

    testWidgets('an empty name is refused in the form', (tester) async {
      await mount(tester, items: const []);

      await tester.tap(find.byKey(const ValueKey('bring-add')));
      await settleSheet(tester);
      await tester.tap(find.byKey(const ValueKey('bring-form-submit')));
      await tester.pump();

      expect(find.text('Donne un nom à cet élément.'), findsOneWidget);
      expect(repository.calls, isEmpty);
    });

    testWidgets('a duplicate name asks before adding', (tester) async {
      await mount(tester, items: [_item()]);

      await tester.tap(find.byKey(const ValueKey('bring-add')));
      await settleSheet(tester);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('bring-form-name')),
          matching: find.byType(EditableText),
        ),
        'bières',
      );
      await tester.tap(find.byKey(const ValueKey('bring-form-submit')));
      await settleSheet(tester);

      expect(find.textContaining('existe déjà'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bring-duplicate-confirm')));
      await settleSheet(tester);
      expect(repository.calls.single.$1, 'add');
    });

    testWidgets('a viewer who is not attending gets no controls', (
      tester,
    ) async {
      await mount(
        tester,
        viewer: 'stranger',
        accepted: false,
        items: [_item()],
      );

      expect(find.byKey(const ValueKey('bring-add')), findsNothing);
      expect(find.text('Toucher pour en ramener'), findsNothing);
      expect(find.byKey(const ValueKey('bring-edit-beers')), findsNothing);
      expect(find.text('0 / 12 bouteilles'), findsOneWidget);
    });

    testWidgets('a started event is read-only', (tester) async {
      await mount(tester, viewer: 'owner', now: _after, items: [_item()]);

      expect(find.byKey(const ValueKey('bring-read-only')), findsOneWidget);
      expect(find.byKey(const ValueKey('bring-add')), findsNothing);
      expect(find.byKey(const ValueKey('bring-edit-beers')), findsNothing);
    });
  });

  group('US2 committing', () {
    testWidgets('committing sends the chosen quantity in three taps', (
      tester,
    ) async {
      await mount(
        tester,
        items: [
          _item(commitments: [_c('carol', 8)]),
        ],
      );

      await tester.tap(find.byKey(const ValueKey('bring-item-beers')));
      await settleSheet(tester);
      expect(find.text('Je ramène 4'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('stepper-minus')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('bring-commit-confirm')));
      await settleSheet(tester);

      expect(repository.calls.single, ('commit', ('beers', 'alice', 3)));
    });

    testWidgets('a covered item offers nothing to a non-contributor', (
      tester,
    ) async {
      await mount(
        tester,
        items: [
          _item(commitments: [_c('carol', 12)]),
        ],
      );

      expect(find.text('Toucher pour en ramener'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('bring-item-beers')));
      await settleSheet(tester);
      expect(find.byKey(const ValueKey('bring-commit-confirm')), findsNothing);
    });

    testWidgets('a refusal is shown and the list stays', (tester) async {
      await mount(
        tester,
        items: [
          _item(commitments: [_c('carol', 8)]),
        ],
      );
      repository.failWith = const BringListException(
        BringListErrorKind.overCommit,
        amount: 4,
      );

      await tester.tap(find.byKey(const ValueKey('bring-item-beers')));
      await settleSheet(tester);
      await tester.tap(find.byKey(const ValueKey('bring-commit-confirm')));
      await settleSheet(tester);

      expect(find.text('Il n’en manque plus que 4.'), findsOneWidget);
      expect(find.text('8 / 12 bouteilles'), findsOneWidget);
    });
  });

  group('US3 changing a commitment', () {
    testWidgets('prefills the current amount, caps at maxFor, withdraws', (
      tester,
    ) async {
      await mount(
        tester,
        items: [
          _item(commitments: [_c('alice', 8), _c('bob', 4)]),
        ],
      );

      await tester.tap(find.byKey(const ValueKey('bring-item-beers')));
      await settleSheet(tester);
      expect(find.text('Je ramène 8'), findsOneWidget);
      // 12 − 4 = 8 is the most Alice can hold: + is disabled.
      final plus = tester.widget<IconButton>(
        find.byKey(const ValueKey('stepper-plus')),
      );
      expect(plus.onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('bring-commit-withdraw')));
      await settleSheet(tester);
      expect(repository.calls.single, ('withdraw', ('beers', 'alice')));
    });
  });

  group('US4 editing items', () {
    testWidgets('author and organiser may edit, other attendees may not', (
      tester,
    ) async {
      await mount(tester, viewer: 'carol', items: [_item()]);
      expect(find.byKey(const ValueKey('bring-edit-beers')), findsNothing);
    });

    testWidgets('the organiser saves a patch', (tester) async {
      await mount(tester, viewer: 'owner', items: [_item()]);

      await tester.tap(find.byKey(const ValueKey('bring-edit-beers')));
      await settleSheet(tester);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('bring-form-name')),
          matching: find.byType(EditableText),
        ),
        'Bières blondes',
      );
      await tester.tap(find.byKey(const ValueKey('bring-form-submit')));
      await settleSheet(tester);

      final (name, args) = repository.calls.single;
      expect(name, 'update');
      final (id, patch) = args as (String, BringItemPatch);
      expect(id, 'beers');
      expect(patch.name, 'Bières blondes');
      expect(patch.quantity, 12);
      expect(patch.note, 'bouteilles');
    });

    testWidgets('the target can\'t go below what is committed', (tester) async {
      await mount(
        tester,
        viewer: 'bob',
        items: [
          _item(quantity: 8, commitments: [_c('carol', 8)]),
        ],
      );

      await tester.tap(find.byKey(const ValueKey('bring-edit-beers')));
      await settleSheet(tester);
      final minus = tester.widget<IconButton>(
        find.byKey(const ValueKey('stepper-minus')),
      );
      expect(minus.onPressed, isNull);
      expect(find.text('8 déjà promis.'), findsOneWidget);
    });

    testWidgets('delete asks for confirmation first', (tester) async {
      await mount(tester, viewer: 'bob', items: [_item()]);

      await tester.tap(find.byKey(const ValueKey('bring-edit-beers')));
      await settleSheet(tester);
      await tester.tap(find.byKey(const ValueKey('bring-form-delete')));
      await settleSheet(tester);
      expect(repository.calls, isEmpty);
      expect(find.textContaining('et ses engagements'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('bring-delete-confirm')));
      await settleSheet(tester);
      expect(repository.calls.single, ('delete', 'beers'));
    });

    testWidgets('a target refused by the server is explained', (tester) async {
      await mount(tester, viewer: 'bob', items: [_item()]);
      repository.failWith = const BringListException(
        BringListErrorKind.targetBelowCommitted,
        amount: 8,
      );

      await tester.tap(find.byKey(const ValueKey('bring-edit-beers')));
      await settleSheet(tester);
      await tester.tap(find.byKey(const ValueKey('bring-form-submit')));
      await settleSheet(tester);

      expect(
        find.text('8 sont déjà promis : impossible de descendre en dessous.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('US5 another person\'s change appears without any action', (
    tester,
  ) async {
    await mount(tester, items: [_item()]);
    expect(find.text('0 / 12 bouteilles'), findsOneWidget);

    repository.emit([
      _item(commitments: [_c('carol', 8)]),
    ]);
    await tester.pump();

    expect(find.text('8 / 12 bouteilles'), findsOneWidget);
  });

  testWidgets('leaving the tab stops following the list', (tester) async {
    await mount(tester, items: [_item()]);
    expect(repository.hasListener, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(repository.hasListener, isFalse);
    expect(controller.eventId, isNull);
  });
}
