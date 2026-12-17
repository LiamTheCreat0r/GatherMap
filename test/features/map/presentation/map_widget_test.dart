import 'dart:convert';
import 'dart:math' show Point;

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

/// A rendered group feature, as `queryRenderedFeatures` reports it.
String _groupFeature({required int id, required int count}) => jsonEncode({
  'type': 'Feature',
  'id': id,
  'properties': {'cluster': true, 'cluster_id': id, 'point_count': count},
  'geometry': {
    'type': 'Point',
    'coordinates': [1.45, 43.61],
  },
});

/// A single pin feature, as the map hands it back.
String _pinFeature(String eventId) => jsonEncode({
  'type': 'Feature',
  'id': eventId,
  'properties': {'eventId': eventId, 'icon': 'event-pin-$eventId-0'},
  'geometry': {
    'type': 'Point',
    'coordinates': [1.44, 43.6],
  },
});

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

Event _event(String id, {String? name, String emoji = '🎉', int day = 1}) =>
    Event(
      id: id,
      ownerId: 'owner-1',
      // Always upcoming, so the map pins it.
      scheduledAt: DateTime(DateTime.now().year + 1, 6, day, 20),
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
  ValueChanged<Event?>? onSelected,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<EventController>.value(value: controller),
      if (filter != null)
        ChangeNotifierProvider<EventTypeFilter>.value(value: filter),
    ],
    child: MaterialApp(
      theme: _theme,
      home: Scaffold(
        body: map_widget.Map(
          selectedEvent: selected,
          onSelectedEventChanged: onSelected,
        ),
      ),
    ),
  );
}

void main() {
  const channel = MethodChannel('plugins.flutter.io/maplibre_gl_0');
  final originalCreateInstance = MapLibrePlatform.createInstance;
  late _RecordingMapPlatform platform;
  late List<MethodCall> calls;

  /// Native answers by method name; anything else answers `null`.
  late Map<String, Object? Function(MethodCall call)> replies;

  setUp(() {
    calls = [];
    replies = {};
    platform = _RecordingMapPlatform();
    MapLibrePlatform.createInstance = () => platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return replies[call.method]?.call(call);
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

  /// Names of the uploaded pin images, in order.
  List<String> uploadedPins() =>
      uploadedImages().where((name) => name.startsWith('event-pin-')).toList();

  /// Names of the uploaded group bubbles, in order.
  List<String> uploadedBubbles() => uploadedImages()
      .where((name) => name.startsWith('event-cluster-'))
      .toList();

  /// The arguments of the last [method] call made for [id] (a source or a
  /// layer).
  Map<Object?, Object?> lastCall(String method, {String? sourceId}) =>
      calls
              .lastWhere(
                (call) =>
                    call.method == method &&
                    (sourceId == null ||
                        (call.arguments as Map)['sourceId'] == sourceId),
              )
              .arguments
          as Map<Object?, Object?>;

  /// Event id → icon name, from the last GeoJSON pushed to [sourceId]: the
  /// grouped pins by default, or the selected pin's own source.
  Map<String, String> pinnedIcons({String sourceId = 'event-pins'}) {
    final call = calls.lastWhere(
      (call) =>
          call.method == 'source#setGeoJson' &&
          (call.arguments as Map)['sourceId'] == sourceId,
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
    Event? selected,
    ValueChanged<Event?>? onSelected,
  }) async {
    final controller = EventController(_EventRepository(events));
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        controller,
        filter: filter,
        selected: selected,
        onSelected: onSelected,
      ),
    );
    await settle(tester);
    platform.onMapStyleLoadedPlatform(null);
    await settle(tester);
    return controller;
  }

  testWidgets('loading the style uploads one image per pin', (tester) async {
    await pumpLoadedMap(tester, [_event('a'), _event('b')]);

    expect(uploadedPins(), hasLength(2));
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

    // Moving a pin in and out of the selected source re-uploads nothing.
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
    final before = uploadedPins();
    final iconsBefore = pinnedIcons();

    controller.events = [_event('a', name: 'Renamed'), _event('b')];
    await settle(tester);

    final added = uploadedPins().skip(before.length).toList();
    expect(added, hasLength(1));
    expect(before, isNot(contains(added.single)));
    expect(pinnedIcons(), {'a': added.single, 'b': iconsBefore['b']});
  });

  /// Arguments of the last `symbolLayer#add` for [layerId].
  Map<Object?, Object?> layerAdded(String layerId) =>
      calls
              .lastWhere(
                (call) =>
                    call.method == 'symbolLayer#add' &&
                    (call.arguments as Map)['layerId'] == layerId,
              )
              .arguments
          as Map<Object?, Object?>;

  /// Simulates a native tap on a feature of [layerId].
  void tapFeature(String layerId) => platform.onFeatureTappedPlatform({
    'id': 'feature',
    'point': const Point<double>(120, 200),
    'latLng': const LatLng(43.6, 1.44),
    'layerId': layerId,
  });

  group('grouping nearby events', () {
    testWidgets('events go to a clustered source, its groups drawn as '
        'bubbles under the pins', (tester) async {
      await pumpLoadedMap(tester, [_event('a'), _event('b'), _event('c')]);

      final source =
          lastCall('style#addSource', sourceId: 'event-pins')['properties']
              as Map;
      expect(source['cluster'], isTrue);
      expect(source['clusterRadius'], map_widget.eventClusterRadius);
      expect(source['clusterMaxZoom'], map_widget.eventClusterMaxZoom);

      final groups = layerAdded('event-clusters-layer');
      expect(groups['sourceId'], 'event-pins');
      expect(jsonDecode(groups['filter'] as String), ['has', 'point_count']);
      expect(groups['belowLayerId'], 'event-pins-layer');
      expect((groups['properties'] as Map)['icon-anchor'], 'center');
      expect(jsonDecode(layerAdded('event-pins-layer')['filter'] as String), [
        '!',
        ['has', 'point_count'],
      ]);

      // A group holds at most the 3 grouped events.
      expect(uploadedBubbles(), ['event-cluster-0-2', 'event-cluster-0-3']);
    });

    testWidgets('more events upload only the bubbles still missing', (
      tester,
    ) async {
      final controller = await pumpLoadedMap(tester, [
        _event('a'),
        _event('b'),
      ]);
      expect(uploadedBubbles(), ['event-cluster-0-2']);

      controller.events = [_event('a'), _event('b'), _event('c')];
      await settle(tester);
      expect(uploadedBubbles(), ['event-cluster-0-2', 'event-cluster-0-3']);

      controller.events = [_event('a')];
      await settle(tester);
      expect(uploadedBubbles(), hasLength(2));
    });

    testWidgets('the selected event is pinned alone, outside the groups', (
      tester,
    ) async {
      final events = [_event('a'), _event('b'), _event('c')];
      final controller = await pumpLoadedMap(
        tester,
        events,
        selected: events.first,
      );

      expect(pinnedIcons().keys, unorderedEquals(['b', 'c']));
      expect(pinnedIcons(sourceId: 'event-pin-selected').keys, ['a']);
      expect(
        layerAdded('event-pin-selected-layer')['sourceId'],
        'event-pin-selected',
      );

      // Closing the sheet puts it back among the others.
      await tester.pumpWidget(_host(controller));
      await settle(tester);
      expect(pinnedIcons().keys, unorderedEquals(['a', 'b', 'c']));
      expect(pinnedIcons(sourceId: 'event-pin-selected'), isEmpty);
    });

    testWidgets('tapping a group closes the sheet and zooms until it splits', (
      tester,
    ) async {
      final events = [_event('a'), _event('b'), _event('c')];
      final selections = <Event?>[];
      replies['map#queryRenderedFeatures'] = (_) => {
        'features': [_groupFeature(id: 7, count: 2)],
      };
      replies['source#getClusterExpansionZoom'] = (_) => 14;
      await pumpLoadedMap(
        tester,
        events,
        selected: events.first,
        onSelected: selections.add,
      );

      tapFeature('event-clusters-layer');
      await settle(tester);

      expect(lastCall('source#getClusterExpansionZoom'), {
        'sourceId': 'event-pins',
        'clusterId': 7,
      });
      final update = lastCall('camera#animate')['cameraUpdate'] as List;
      expect(update[0], 'newLatLngZoom');
      expect(update[1] as List, [closeTo(43.61, 1e-9), closeTo(1.45, 1e-9)]);
      expect(update[2], 14.5);
      expect(selections, [null]);
      expect(
        calls.map((call) => call.method),
        isNot(contains('source#getClusterLeaves')),
      );
    });

    testWidgets('a group that never splits lists its events, soonest first, '
        'and opens the one picked', (tester) async {
      final events = [
        _event('a', name: 'Apéro', day: 3),
        _event('b', name: 'Brunch', day: 2),
        _event('c', name: 'Ailleurs'),
      ];
      final selections = <Event?>[];
      replies['map#queryRenderedFeatures'] = (_) => {
        'features': [_groupFeature(id: 9, count: 2)],
      };
      replies['source#getClusterExpansionZoom'] = (_) => 18;
      replies['source#getClusterLeaves'] = (_) => {
        'features': [_pinFeature('a'), _pinFeature('b')],
      };
      await pumpLoadedMap(tester, events, onSelected: selections.add);

      tapFeature('event-clusters-layer');
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));

      final leaves = lastCall('source#getClusterLeaves');
      expect(leaves['clusterId'], 9);
      expect(leaves['limit'], 2);
      expect(find.text('2 événements ici'), findsOneWidget);
      expect(find.text('Ailleurs'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Brunch')).dy,
        lessThan(tester.getTopLeft(find.text('Apéro')).dy),
      );
      // No sheet was open, so nothing to close; the camera stays put.
      expect(selections, isEmpty);

      await tester.tap(find.text('Apéro'));
      await settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(selections.single?.id, 'a');
      expect(find.text('2 événements ici'), findsNothing);
    });

    testWidgets('tapping a pin still opens its event', (tester) async {
      final events = [_event('a'), _event('b')];
      final selections = <Event?>[];
      replies['map#queryRenderedFeatures'] = (_) => {
        'features': [_pinFeature('b')],
      };
      await pumpLoadedMap(tester, events, onSelected: selections.add);

      tapFeature('event-pins-layer');
      await settle(tester);

      expect(selections.single?.id, 'b');
      expect(
        calls.map((call) => call.method),
        isNot(contains('source#getClusterExpansionZoom')),
      );
    });
  });
}
