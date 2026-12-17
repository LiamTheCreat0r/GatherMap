// Basic widget tests for the app's navigation shell.
//
// The shell is hosted directly on `buildProviderScope` rather than through
// `MyApp`: these tests are about the tab bar, and going through the gate would
// mean stubbing a session first. Everything else — providers, routes, theme —
// is the same wiring the app uses, so the shell under test is the real one.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import 'package:gathermap/app/shell/nav_bar_shell.dart';
import 'package:gathermap/app/shell/navbar.dart';
import 'package:gathermap/core/di/providers.dart';
import 'package:gathermap/core/routing/app_routes.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_guest.dart';
import 'package:gathermap/features/events/domain/event_guest_repository.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/features/events/presentation/widgets/event_detail_sheet.dart';

import 'support/fake_event_photo_repository.dart';

/// A no-op MapLibre platform used while the navbar shell is under test.
///
/// [NavBarShell] holds every tab in an [IndexedStack] and only builds a tab
/// once it has been visited, so `MapLibreMap` is created when a test taps the
/// Map tab. A real map only initializes its method channel once a platform
/// view is created, which never happens in widget tests; disposing it then
/// throws a `LateInitializationError`. Returning an inert widget and skipping
/// disposal keeps the plugin out of the way without changing production code.
class _FakeMapLibrePlatform extends MapLibreMethodChannel {
  @override
  Widget buildView(
    Map<String, dynamic> creationParams,
    OnPlatformViewCreatedCallback onPlatformViewCreated,
    Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers,
  ) {
    return const SizedBox.shrink();
  }

  // The real implementation dereferences the method channel, which is never
  // initialized without a platform view.
  @override
  // ignore: must_call_super
  void dispose() {}
}

/// Serves a fixed event table so the Events tab, which loads on mount, never
/// reaches for Supabase.
class _InMemoryEventRepository implements EventRepository {
  _InMemoryEventRepository([this.events = const []]);

  final List<Event> events;

  @override
  Future<List<Event>> fetch({EventScope scope = EventScope.all}) async =>
      events;

  @override
  Future<Event?> fetchById(String id) async => null;

  @override
  Future<Event> create(NewEvent draft) => throw UnimplementedError();

  @override
  Future<Event?> update(String id, EventPatch patch) async => null;

  @override
  Future<void> delete(String id) async {}

  @override
  Stream<void> watchChanges(String userId) => const Stream.empty();
}

/// No guests, so the detail sheet opened by the list never reaches Supabase.
class _EmptyGuestRepository implements EventGuestRepository {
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

Event _event(String name, DateTime scheduledAt) => Event(
  id: 'id-$name',
  ownerId: 'owner-1',
  scheduledAt: scheduledAt,
  location: 'Place du Capitole',
  createdAt: null,
  name: name,
  emojiIcon: '',
  color: '#FF5A1F',
  latitude: 43.6045,
  longitude: 1.4442,
);

/// The signed-in app: the tab shell on the app's own controller wiring, with
/// only the event tables swapped for in-memory ones.
Widget _shell({List<Event> events = const []}) {
  return buildProviderScope(
    dependencies: AppDependencies(
      eventRepository: _InMemoryEventRepository(events),
      eventGuestRepository: _EmptyGuestRepository(),
      eventPhotoRepository: FakeEventPhotoRepository(signUrls: false),
    ),
    child: MaterialApp(
      theme: AppThemes.lightTheme,
      navigatorObservers: [currentRouteObserver],
      onGenerateRoute: AppRoutes.onGenerateRoute,
      home: const NavBarShell(),
    ),
  );
}

void main() {
  final originalCreateInstance = MapLibrePlatform.createInstance;

  setUp(() {
    // Each test starts with the bar visible.
    CurrentRoute.name.value = null;
    // Keep the map plugin from creating (and later disposing) a platform view.
    MapLibrePlatform.createInstance = () => _FakeMapLibrePlatform();
  });

  tearDown(() {
    MapLibrePlatform.createInstance = originalCreateInstance;
  });

  testWidgets('App renders navbar with four icon-only tabs', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_shell());
    await tester.pumpAndSettle();

    expect(find.byType(Navbar), findsOneWidget);
    expect(find.byType(NavBarShell), findsOneWidget);
    expect(find.byType(SvgPicture), findsNWidgets(4));

    // Icon-only: no Material tabs and no text labels anywhere.
    expect(find.byType(Tab), findsNothing);
    for (final tab in NavTab.values) {
      expect(find.text(tab.label), findsNothing);
    }
  });

  testWidgets('Active tab is orange and inactive tabs are warm gray', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_shell());
    await tester.pumpAndSettle();

    final pictures = tester
        .widgetList<SvgPicture>(find.byType(SvgPicture))
        .toList();

    final activeFilter = pictures.first.colorFilter;
    final inactiveFilter = pictures.last.colorFilter;

    expect(
      activeFilter,
      const ColorFilter.mode(
        Color.fromARGB(255, 255, 128, 0),
        BlendMode.srcIn,
      ),
    );
    expect(
      inactiveFilter,
      const ColorFilter.mode(
        Color.fromARGB(255, 154, 143, 131),
        BlendMode.srcIn,
      ),
    );
  });

  testWidgets('Tapping a tab changes the active index', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_shell());
    await tester.pumpAndSettle();

    // Tap the Map tab (index 1).
    // LoadingDots animates forever under the fake map platform (the style
    // never loads), so pumpAndSettle would never quiesce while that tab is
    // alive. Pump a bounded number of frames instead.
    await tester.tap(find.byType(SvgPicture).at(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final navbar = tester.widget<Navbar>(find.byType(Navbar));
    expect(navbar.currentIndex, 1);

    // Tap the Profile tab (index 3). The map tab stays mounted in the
    // IndexedStack, so bounded pumps again. The account page reads the
    // signed-in profile, which this harness does not provide: it renders the
    // empty state, which is what this test is not about.
    await tester.tap(find.byType(SvgPicture).at(3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.widget<Navbar>(find.byType(Navbar)).currentIndex, 3);
  });

  group('Opening an event from the list', () {
    final now = DateTime.now();

    /// Text inside the open detail sheet, rather than the list row behind it.
    Finder inSheet(String text) => find.descendant(
      of: find.byType(EventDetailSheet),
      matching: find.text(text),
    );

    /// Taps [name] in the Events tab, then pumps a bounded number of frames:
    /// the Map tab's loader never settles under the fake platform.
    Future<void> openFromList(WidgetTester tester, String name) async {
      await tester.tap(find.text(name));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('switches to the Map tab with its sheet open', (tester) async {
      await tester.pumpWidget(
        _shell(
          events: [
            _event('Apéro', now.add(const Duration(days: 2))),
            _event('Brunch', now.add(const Duration(days: 5))),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await openFromList(tester, 'Brunch');

      expect(tester.widget<Navbar>(find.byType(Navbar)).currentIndex, 1);
      expect(find.byType(EventDetailSheet), findsOneWidget);
      expect(inSheet('Brunch'), findsOneWidget);
      expect(inSheet('À venir'), findsOneWidget);
    });

    testWidgets('a past event stays open on the map', (tester) async {
      await tester.pumpWidget(
        _shell(
          events: [_event('Concert', now.subtract(const Duration(days: 3)))],
        ),
      );
      await tester.pumpAndSettle();

      await openFromList(tester, 'Concert');
      // Give the map's stale-selection check a few frames to (not) close it.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(inSheet('Concert'), findsOneWidget);
      expect(inSheet('Passé'), findsOneWidget);
    });

    testWidgets('a second event replaces the first', (tester) async {
      await tester.pumpWidget(
        _shell(
          events: [
            _event('Apéro', now.add(const Duration(days: 2))),
            _event('Concert', now.subtract(const Duration(days: 3))),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await openFromList(tester, 'Apéro');
      await tester.tap(find.byType(SvgPicture).at(0));
      await tester.pump();
      await openFromList(tester, 'Concert');

      expect(tester.widget<Navbar>(find.byType(Navbar)).currentIndex, 1);
      expect(inSheet('Concert'), findsOneWidget);
      expect(inSheet('Apéro'), findsNothing);
    });
  });

  testWidgets('Detail route hides the navbar, popping restores it', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_shell());
    await tester.pumpAndSettle();

    expect(find.byType(Navbar), findsOneWidget);

    // Push a named event detail route.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.eventDetail.replaceAll(':id', '42'));
    await tester.pumpAndSettle();

    expect(find.byType(Navbar), findsNothing);
    expect(find.text('Event details'), findsOneWidget);

    // Pop back to the shell.
    navigator.pop();
    await tester.pumpAndSettle();

    expect(find.byType(Navbar), findsOneWidget);
  });

  testWidgets('Navbar spans the full width as a short bar at the bottom', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_shell());
    await tester.pumpAndSettle();

    final box = tester.renderObject<RenderBox>(find.byType(Navbar));
    final topLeft = box.localToGlobal(Offset.zero);
    final screen = tester.getSize(find.byType(MaterialApp));

    // Full width, flush left.
    expect(box.size.width, screen.width);
    expect(topLeft.dx, 0);

    // A bar, not a screen-height block: 24px icon + 12px padding either side.
    expect(box.size.height, 48);

    // Pinned to the bottom edge.
    expect(topLeft.dy + box.size.height, screen.height);

    // The four icons sit at the centre of four equal quarters, so their
    // centres are evenly spaced by a quarter of the bar width.
    final centers =
        tester
            .widgetList<SvgPicture>(find.byType(SvgPicture))
            .map((picture) => tester.getCenter(find.byWidget(picture)).dx)
            .toList()
          ..sort();

    final spacing = screen.width / NavTab.values.length;
    for (var i = 1; i < centers.length; i++) {
      expect(centers[i] - centers[i - 1], closeTo(spacing, 0.01));
    }
  });
}
