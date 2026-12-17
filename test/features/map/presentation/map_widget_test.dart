import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:gathermap/core/theme/custom_colors.dart';
import 'package:gathermap/core/theme/custom_text_styles.dart';
import 'package:gathermap/features/events/domain/event.dart';
import 'package:gathermap/features/events/domain/event_repository.dart';
import 'package:gathermap/features/events/domain/event_category.dart';
import 'package:gathermap/features/events/presentation/event_controller.dart';
import 'package:gathermap/features/events/presentation/event_type_filter.dart';
import 'package:gathermap/features/map/presentation/widgets/map_widget.dart'
    as map_widget;

/// MapLibre platform whose native side is a mocked method channel.
///
/// The view is "created" once, after the first frame, so the plugin's real
/// channel code runs and every style call it makes reaches [calls].
class _RecordingMapPlatform extends MapLibreMethodChannel {
  bool _created = false;

  @override
  Widget buildView(
    Map<String, dynamic> creationParams,
    OnPlatformViewCreatedCallback onPlatformViewCreated,
    Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers,
  ) {
    if (!_created) {
      _created = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => onPlatformViewCreated(0),
      );
    }
    return const SizedBox.expand();
  }
}

/// Serves whatever [events] holds when the map loads on mount.
class _EventRepository implements EventRepository {
  _EventRepository(this.events);

  List<Event> events;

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

Event _event(String id, {String? name, String emoji = '🎉'}) => Event(
  id: id,
  ownerId: 'owner-1',
  // Always upcoming, so the map pins it.
  scheduledAt: DateTime(DateTime.now().year + 1, 6, 1, 20),
  location: 'Toulouse',
  createdAt: null,
  name: name ?? 'Event $id',
  emojiIcon: emoji,
  color: '#FF5A1F',
  latitude: 43.6,
  longitude: 1.44,
);

/// The app palette with plain text styles. The pins are rendered with real
/// async work, which would let the app theme's Google Fonts loads run and
/// fail noisily against the test HTTP client.
final _theme = ThemeData(
  extensions: const <ThemeExtension<dynamic>>[
    CustomColors.light,
    CustomTextStyles(
      pageTitleStyle: TextStyle(fontSize: 24),
      mainTitleStyle: TextStyle(fontSize: 20),
      subTitleStyle: TextStyle(fontSize: 16),
      bodyTextStyle: TextStyle(fontSize: 14),
      actionStyle: TextStyle(fontSize: 14),
      labelStyle: TextStyle(fontSize: 12),
      legendStyle: TextStyle(fontSize: 10),
    ),
  ],
);

Widget _host(
  EventController controller, {
  Event? selected,
  EventTypeFilter? filter,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<EventController>.value(value: controller),
      if (filter != null)
        ChangeNotifierProvider<EventTypeFilter>.value(value: filter),
    ],
    child: MaterialApp(
      theme: _theme,
      home: Scaffold(body: map_widget.Map(selectedEvent: selected)),
    ),
  );
}

void main() {
  const channel = MethodChannel('plugins.flutter.io/maplibre_gl_0');
  final originalCreateInstance = MapLibrePlatform.createInstance;
  late _RecordingMapPlatform platform;
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    platform = _RecordingMapPlatform();
    MapLibrePlatform.createInstance = () => platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
  });

  tearDown(() {
    MapLibrePlatform.createInstance = originalCreateInstance;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  /// Lets the pin rendering (real image encoding, outside the fake clock) and
  /// the platform calls that follow it run to completion.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Names passed to `addImage`, in order.
  List<String> uploadedImages() => [
    for (final call in calls)
      if (call.method == 'style#addImage')
        (call.arguments as Map)['name'] as String,
  ];

  /// Event id → icon name, from the last pin GeoJSON pushed to the map.
  Map<String, String> pinnedIcons() {
    final call = calls.lastWhere(
      (call) =>
          call.method == 'source#setGeoJson' &&
          (call.arguments as Map)['sourceId'] == 'event-pins',
    );
    final raw = (call.arguments as Map)['geojson'];
    final geojson = (raw is String ? jsonDecode(raw) : raw) as Map;
    return {
      for (final feature in geojson['features'] as List)
        (feature['properties'] as Map)['eventId'] as String:
            (feature['properties'] as Map)['icon'] as String,
    };
  }

  Future<EventController> pumpLoadedMap(
    WidgetTester tester,
    List<Event> events, {
    EventTypeFilter? filter,
  }) async {
    final controller = EventController(_EventRepository(events));
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(controller, filter: filter));
    await settle(tester);
    platform.onMapStyleLoadedPlatform(null);
    await settle(tester);
    return controller;
  }

  testWidgets('loading the style uploads one image per pin', (tester) async {
    await pumpLoadedMap(tester, [_event('a'), _event('b')]);

    expect(uploadedImages(), hasLength(2));
    expect(pinnedIcons().keys, unorderedEquals(['a', 'b']));
  });

  // Re-adding an image MapLibre is drawing corrupts its icon atlas: pins came
  // out sliced every time the event sheet opened or closed.
  testWidgets('rebuilding the map does not upload its pins again', (
    tester,
  ) async {
    final events = [_event('a'), _event('b')];
    final controller = await pumpLoadedMap(tester, events);
    final before = uploadedImages();

    await tester.pumpWidget(_host(controller, selected: events.first));
    await settle(tester);
    await tester.pumpWidget(_host(controller));
    await settle(tester);

    expect(uploadedImages(), before);
  });

  testWidgets('the type filter keeps only the picked pins', (tester) async {
    final filter = EventTypeFilter();
    addTearDown(filter.dispose);
    await pumpLoadedMap(tester, [
      _event('party'),
      _event('match', emoji: '⚽'),
    ], filter: filter);
    expect(pinnedIcons().keys, unorderedEquals(['party', 'match']));

    filter.toggle(EventCategory.sport);
    await settle(tester);
    expect(pinnedIcons().keys, ['match']);

    filter.clear();
    await settle(tester);
    expect(pinnedIcons().keys, unorderedEquals(['party', 'match']));
  });

  testWidgets('a changed pin is uploaded under a new name', (tester) async {
    final controller = await pumpLoadedMap(tester, [_event('a'), _event('b')]);
    final before = uploadedImages();
    final iconsBefore = pinnedIcons();

    controller.events = [_event('a', name: 'Renamed'), _event('b')];
    await settle(tester);

    final added = uploadedImages().skip(before.length).toList();
    expect(added, hasLength(1));
    expect(before, isNot(contains(added.single)));
    expect(pinnedIcons(), {'a': added.single, 'b': iconsBefore['b']});
  });
}
