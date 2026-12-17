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

  /// What the native side answers, by method; unlisted methods answer null.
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

  /// Event id → icon name, from the last GeoJSON pushed to [sourceId]: the
  /// clustered pins by default, or `event-pin-selected`.
  Map<String, String> pinnedIcons([String sourceId = 'event-pins']) {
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

  /// Arguments of the only [method] call made for [layerId].
  Map<Object?, Object?> layerCall(String method, String layerId) =>
      calls
              .singleWhere(
                (call) =>
                    call.method == method &&
                    (call.arguments as Map)['layerId'] == layerId,
              )
              .arguments
          as Map<Object?, Object?>;

  /// Calls made with [method], in order.
  List<MethodCall> callsTo(String method) => [
    for (final call in calls)
      if (call.method == method) call,
  ];

  /// What `queryRenderedFeatures` answers: [features], as the native sides
  /// send them (one JSON string each).
  void renderFeatures(List<Object> features) {
    replies['map#queryRenderedFeatures'] = (_) => {
      'features': [for (final feature in features) jsonEncode(feature)],
    };
  }

  /// A group as MapLibre renders it.
  Map<String, Object> clusterFeature({
    required int id,
    required int count,
    required List<double> lngLat,
  }) => {
    'type': 'Feature',
    'id': id,
    'properties': {
      'cluster': true,
      'cluster_id': id,
      'point_count': count,
      'point_count_abbreviated': '$count',
    },
    'geometry': {'type': 'Point', 'coordinates': lngLat},
  };

  /// An event pin as the map's source holds it.
  Map<String, Object> pinFeature(String eventId) => {
    'type': 'Feature',
    'properties': {'eventId': eventId, 'icon': 'event-pin-$eventId-0'},
    'geometry': {
      'type': 'Point',
      'coordinates': [1.44, 43.6],
    },
  };

  /// A tap the native side reports on [layerId], for the feature [id].
  void tapFeature(String layerId, String id) {
    platform.onFeatureTappedPlatform({
      'id': id,
      'point': const Point<double>(120, 240),
      'latLng': const LatLng(43.61, 1.45),
      'layerId': layerId,
    });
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

  group('grouping', () {
    testWidgets('pins go to a clustered source sized to the pins', (
      tester,
    ) async {
      await pumpLoadedMap(tester, [_event('a'), _event('b')]);

      final source = callsTo('style#addSource').singleWhere(
        (call) => (call.arguments as Map)['sourceId'] == 'event-pins',
      );
      final properties = (source.arguments as Map)['properties'] as Map;
      expect(properties['cluster'], isTrue);
      expect(properties['clusterRadius'], map_widget.clusterRadius);
      expect(map_widget.clusterRadius, greaterThan(50));
      // Clustering runs up to the source's last level, so groups left there
      // never split.
      expect(properties['clusterMaxZoom'], map_widget.clusterMaxZoom);
      expect(properties['maxzoom'], map_widget.clusterMaxZoom);

      final bubbles = layerCall('circleLayer#add', 'event-clusters-layer');
      expect(bubbles['sourceId'], 'event-pins');
      expect(jsonDecode(bubbles['filter'] as String), ['has', 'point_count']);

      final count = layerCall('symbolLayer#add', 'event-cluster-count-layer');
      expect(jsonDecode(count['filter'] as String), ['has', 'point_count']);
      expect((count['properties'] as Map)['text-field'], [
        'get',
        'point_count_abbreviated',
      ]);
      expect(count['enableInteraction'], isFalse);

      final pins = layerCall('symbolLayer#add', 'event-pins-layer');
      expect(jsonDecode(pins['filter'] as String), [
        '!',
        ['has', 'point_count'],
      ]);
      expect(pinnedIcons().keys, unorderedEquals(['a', 'b']));
    });

    testWidgets('the open event is pinned apart from the groups', (
      tester,
    ) async {
      final events = [_event('a'), _event('b')];
      final controller = await pumpLoadedMap(
        tester,
        events,
        selected: events.first,
      );

      // A plain GeoJSON source: nothing in it is ever grouped.
      expect([
        for (final call in callsTo('source#addGeoJson'))
          (call.arguments as Map)['sourceId'],
      ], contains('event-pin-selected'));
      expect(
        layerCall('symbolLayer#add', 'event-pin-selected-layer')['sourceId'],
        'event-pin-selected',
      );
      expect(pinnedIcons().keys, ['b']);
      expect(pinnedIcons('event-pin-selected').keys, ['a']);

      // Closing its sheet puts it back with the others.
      await tester.pumpWidget(_host(controller));
      await settle(tester);
      expect(pinnedIcons().keys, unorderedEquals(['a', 'b']));
      expect(pinnedIcons('event-pin-selected'), isEmpty);
    });

    testWidgets('tapping a pin opens its event', (tester) async {
      final opened = <Event?>[];
      await pumpLoadedMap(tester, [
        _event('a'),
        _event('b'),
      ], onSelected: opened.add);

      renderFeatures([pinFeature('b')]);
      tapFeature('event-pins-layer', '42');
      await settle(tester);

      expect(opened.map((event) => event?.id), ['b']);
      expect(callsTo('source#getClusterExpansionZoom'), isEmpty);
    });

    testWidgets('tapping a group zooms in until it splits, centred on it', (
      tester,
    ) async {
      final opened = <Event?>[];
      await pumpLoadedMap(tester, [
        _event('a'),
        _event('b'),
      ], onSelected: opened.add);
      final animationsBefore = callsTo('camera#animate').length;

      renderFeatures([
        clusterFeature(id: 7, count: 2, lngLat: [1.5, 43.7]),
      ]);
      replies['source#getClusterExpansionZoom'] = (_) => 14;
      tapFeature('event-clusters-layer', '7');
      await settle(tester);

      final asked = callsTo('source#getClusterExpansionZoom').single;
      expect(asked.arguments, {'sourceId': 'event-pins', 'clusterId': 7});
      final animation = callsTo('camera#animate').skip(animationsBefore);
      expect((animation.single.arguments as Map)['cameraUpdate'], [
        'newLatLngZoom',
        [43.7, 1.5],
        14.5,
      ]);
      expect(find.byType(BottomSheet), findsNothing);
      expect(opened, isEmpty);
    });

    testWidgets('a group at one place lists its events; picking one opens it', (
      tester,
    ) async {
      final opened = <Event?>[];
      await pumpLoadedMap(tester, [
        _event('a', name: 'Quiz au bar', day: 3),
        _event('b', name: 'Concert au bar', day: 2),
        _event('c', name: 'Ailleurs'),
      ], onSelected: opened.add);
      final animationsBefore = callsTo('camera#animate').length;

      renderFeatures([
        clusterFeature(id: 3, count: 2, lngLat: [1.44, 43.6]),
      ]);
      // Past the last grouped level: zooming would never split it.
      replies['source#getClusterExpansionZoom'] = (_) =>
          map_widget.clusterMaxZoom.toInt() + 1;
      replies['source#getClusterLeaves'] = (_) => {
        'features': [jsonEncode(pinFeature('a')), jsonEncode(pinFeature('b'))],
      };
      tapFeature('event-clusters-layer', '3');
      await settle(tester);

      final leaves = callsTo('source#getClusterLeaves').single;
      expect(leaves.arguments, {
        'sourceId': 'event-pins',
        'clusterId': 3,
        'limit': 2,
        'offset': 0,
      });
      expect(callsTo('camera#animate').length, animationsBefore);
      expect(find.text('2 événements ici'), findsOneWidget);
      expect(find.text('Ailleurs'), findsNothing);
      // Soonest first.
      expect(
        tester.getTopLeft(find.text('Concert au bar')).dy,
        lessThan(tester.getTopLeft(find.text('Quiz au bar')).dy),
      );

      await tester.tap(find.text('Quiz au bar'));
      await settle(tester);

      expect(opened.map((event) => event?.id), ['a']);
      expect(find.text('2 événements ici'), findsNothing);
    });

    testWidgets('a group gone by the time it is tapped does nothing', (
      tester,
    ) async {
      final opened = <Event?>[];
      await pumpLoadedMap(tester, [
        _event('a'),
        _event('b'),
      ], onSelected: opened.add);
      final animationsBefore = callsTo('camera#animate').length;

      renderFeatures([]);
      // What both platforms answer for an unknown cluster.
      replies['source#getClusterExpansionZoom'] = (_) => 0;
      tapFeature('event-clusters-layer', '9');
      await settle(tester);

      expect(
        (callsTo('source#getClusterExpansionZoom').single.arguments
            as Map)['clusterId'],
        9,
      );
      expect(callsTo('camera#animate').length, animationsBefore);
      expect(callsTo('source#getClusterLeaves'), isEmpty);
      expect(find.byType(BottomSheet), findsNothing);
      expect(opened, isEmpty);
    });
  });
}
