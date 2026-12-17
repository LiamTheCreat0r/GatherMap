import 'dart:math' as math;
import 'dart:math' show Point;

import 'package:material_ui/material_ui.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/custom_colors.dart';
import '../../../../core/theme/custom_text_styles.dart';
import '../../../../core/widgets/loading_dots.dart';
import '../../../../services/location_service.dart';
import '../../../events/domain/event.dart';
import '../../../events/domain/event_category.dart';
import '../../../events/presentation/event_controller.dart';
import '../../../events/presentation/event_type_filter.dart';
import '../geojson_features.dart';
import '../map_focus.dart';
import 'event_cluster_sheet.dart';
import 'event_pin.dart';

/// Clustered GeoJSON source holding every pinned event as a point feature,
/// except the selected one (see [_selectedSourceId]).
const String _eventsSourceId = 'event-pins';

/// Symbol layer drawing the points of [_eventsSourceId] that are not grouped,
/// with the rendered pin images.
const String _eventsLayerId = 'event-pins-layer';

/// Circle layer drawing the groups of [_eventsSourceId] as accent bubbles.
const String _clustersLayerId = 'event-clusters-layer';

/// Symbol layer writing each group's event count over its bubble.
const String _clusterCountLayerId = 'event-cluster-count-layer';

/// Unclustered GeoJSON source holding only the selected event, so its pin is
/// never swallowed by a group while its sheet is open.
const String _selectedSourceId = 'event-pin-selected';

/// Symbol layer drawing the selected event's pin, above everything else.
const String _selectedLayerId = 'event-pin-selected-layer';

/// Grouping distance, in logical pixels, between two pins' coordinates.
///
/// A pin is about 80 px tall with a one-line name (pill, emoji bubble,
/// pointer and anchor dot, see `event_pin.dart`) and its pill is 50 to 148 px
/// wide, so two pins closer than this cover each other's emoji or name. The
/// plugin's default (50 px) would still let them overlap.
const double clusterRadius = 80;

/// Last zoom at which events are grouped. It is the source's own `maxzoom`:
/// above it MapLibre overzooms that level's tiles, so the groups left there
/// (events at the same place, or a few metres apart) never split, at any
/// zoom. Tapping one lists its events instead.
const double clusterMaxZoom = 18;

/// Fonts of the count over a group's bubble. The MapTiler style draws its own
/// labels with these, so its glyph server is known to have them.
const List<String> _clusterCountFonts = [
  'Inter Semi Bold',
  'Noto Sans Semi Bold',
];

/// GeoJSON source holding the device's last known position, once located.
const String _userLocationSourceId = 'user-location';

/// Circle layer drawing that position as an accent-coloured dot.
const String _userLocationLayerId = 'user-location-layer';

/// Map tab.
///
/// Like most map plugins, MapLibre builds its style asynchronously: a map that
/// exists is not yet a map whose style is loaded. Sources and layers can only
/// be added once the style is ready, so they are added from
/// [MapLibreMap.onStyleLoadedCallback] — not from `onMapCreated`, which fires
/// while the style is still null and makes the plugin throw `STYLE_NOT_READY`.
///
/// Events are drawn as native MapLibre symbols: each pin is rendered to a PNG
/// (see [renderEventPinPng]) and registered with [MapLibreMapController.addImage],
/// a GeoJSON point feature references it via its `icon` property, and a symbol
/// layer places `iconAnchor: 'bottom'` on the coordinate. MapLibre then keeps
/// the pins glued to their coordinates through every pan and zoom with no
/// Flutter-side projection.
///
/// Nearby pins are grouped by MapLibre itself (a clustered source, see
/// [clusterRadius]): a group is an accent bubble with its event count, and
/// tapping it zooms until it splits, or lists its events when it never does
/// (same place, see [clusterMaxZoom]). The selected event sits in a source of
/// its own, so its pin is never hidden in a group.
///
/// Until the style is ready the map is covered by a [LoadingDots] overlay so
/// the user sees the app's loader instead of a blank platform view. The
/// overlay fades out once the style (and the pin images) are in place.
///
/// A floating "locate me" button sits over the map. Tapping it asks for the
/// device's position through [LocationService] — which raises the platform's
/// permission prompt — then centres the camera on the fix and marks it with an
/// accent-coloured dot. Denials and disabled services surface as a snack bar
/// with a shortcut to the relevant settings.
class Map extends StatefulWidget {
  const Map({
    super.key,
    this.locationService = const LocationService(),
    this.selectedEvent,
    this.onSelectedEventChanged,
    this.focusRequest,
    this.obscuredBottom = 0,
  });

  /// Resolves the device's position (with permission) for the locate button.
  /// Injectable so tests can supply a fake provider.
  final LocationService locationService;

  /// Event whose detail sheet is open, or `null` when no sheet is shown.
  ///
  /// The sheet itself lives one level up in `MapPage`, above the header and
  /// floating button; this widget only reports pin selections.
  final Event? selectedEvent;

  /// Reports a pin tap (`event`) or a map-background tap (`null`).
  final ValueChanged<Event?>? onSelectedEventChanged;

  /// Latest request to move the camera onto an event, e.g. one tapped in the
  /// Events tab. Each new request moves the camera once — as soon as the
  /// style is ready if it arrives before — and cancels the initial fit to all
  /// pins. Opening the event's sheet is `MapPage`'s job.
  final MapFocusRequest? focusRequest;

  /// Height in logical pixels hidden by the detail sheet at the bottom of the
  /// map; a focused pin is centred in the area above it.
  final double obscuredBottom;

  @override
  State<Map> createState() => _MapState();
}

class _MapState extends State<Map> {
  /// Kept from `onMapCreated` so the style callback can drive the map.
  MapLibreMapController? _controller;

  /// Drives the loading overlay; flipped once the style has loaded.
  bool _isStyleLoaded = false;

  /// The controller's full event list as of the last build, kept only to
  /// detect when it changes (the controller hands out a new list per change).
  List<Event> _sourceEvents = const [];

  /// Upcoming events from [_sourceEvents] of the types picked in the
  /// [EventTypeFilter]. The controller is shared with the Events tab, which
  /// also needs past events, so the filter happens here rather than in the
  /// query. [_pinned] adds the selected event on top.
  List<Event> _events = const [];

  /// Filter selection as of the last build, to detect a change.
  Set<EventCategory> _typesBeforeBuild = const {};

  /// [focusRequest] already acted on, so a rebuild never refocuses.
  MapFocusRequest? _handledFocus;

  /// Event to move the camera onto once the style is ready.
  Event? _pendingFocus;

  /// Set when a pin sync is asked for while another is running, so the
  /// running pass syncs once more instead of dropping the change.
  bool _syncAgain = false;

  /// True once the camera has been fitted to the pins. The fit runs a single
  /// time — on the first pinnable events after the style loads — so the view
  /// doesn't yank itself around every time the event list refreshes or the
  /// user pans away.
  bool _hasFitCamera = false;

  /// True while a pin sync is in flight, so overlapping triggers (style load
  /// + an event refresh landing together) queue into one pass.
  bool _syncing = false;

  /// Latest device position, drawn as an accent dot. Null until a locate
  /// succeeds.
  LatLng? _userLocation;

  /// True while a locate is in flight; the button shows a spinner.
  bool _isLocating = false;

  /// Latest theme values captured during build, so the async sync can render
  /// pin bitmaps without touching `Theme.of` outside the build phase.
  CustomColors? _colors;
  CustomTextStyles? _textStyles;

  /// Device pixel ratio the pin bitmaps are rendered at — MapLibre registers
  /// images with the device pixel ratio as their pixel ratio (iOS passes
  /// `UIScreen.main.scale`), so the PNG must match it for correct sizing.
  double _devicePixelRatio = 1;

  /// Palette captured on the previous build, used to detect theme changes.
  Color? _accentBeforeBuild;
  Color? _cardBeforeBuild;

  /// Pin image registered with the current style for each event id, with what
  /// it was drawn from.
  ///
  /// MapLibre packs every icon into a shared atlas, and replacing an image the
  /// symbol layer is drawing (re-adding it under the same name) can leave pins
  /// sampling the wrong slice of it — they show up cut into pieces. So an
  /// unchanged pin is never uploaded again, and a pin whose look changed is
  /// uploaded under a fresh name rather than over its old one.
  final _pinImages = <String, ({_PinLook look, String iconId})>{};

  /// Makes every uploaded pin image name unique; see [_pinImages].
  int _pinImageSerial = 0;

  @override
  void initState() {
    super.initState();
    // Load the events to pin as soon as the tab opens; the map renders them
    // as soon as the style is ready. Deferred a frame so the controller's
    // loading notification lands after this build rather than during it
    // (calling it synchronously here would notify mid-build).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<EventController>().fetch();
    });
    _takeFocus(widget.focusRequest);
  }

  @override
  void didUpdateWidget(covariant Map oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedEvent?.id != widget.selectedEvent?.id) {
      // The selected pin moves to its own unclustered source (and the one
      // closed back into the groups), or joins or leaves the pins altogether
      // (a past event opened from the Events tab, then closed).
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncPinsToMap());
    }
    _takeFocus(widget.focusRequest);
  }

  /// Id of [selected] when it is pinned only because it is selected — i.e.
  /// it is not an upcoming event — otherwise `null`.
  String? _extraPinId(Event? selected) {
    if (selected == null) return null;
    if (_events.any((event) => event.id == selected.id)) return null;
    return selected.id;
  }

  /// Every event drawn on the map: the upcoming ones plus the selected event,
  /// whatever its date. The selection is always pinned — a past event opened
  /// from the Events tab included — so keep it that way if pins ever get
  /// filtered.
  List<Event> get _pinned {
    final selected = widget.selectedEvent;
    if (_extraPinId(selected) == null) return _events;
    return [..._events, selected!];
  }

  /// Records a new [request] and moves the camera onto its event as soon as
  /// the map can. The initial fit to all pins is skipped from then on: the
  /// user already said where to look.
  void _takeFocus(MapFocusRequest? request) {
    if (request == null || identical(request, _handledFocus)) return;
    _handledFocus = request;
    _hasFitCamera = true;
    _pendingFocus = request.event;
    WidgetsBinding.instance.addPostFrameCallback((_) => _runPendingFocus());
  }

  /// Animates onto [_pendingFocus], keeping the pin clear of the detail
  /// sheet. Waits (by doing nothing) until the style is loaded; the style
  /// callback runs it again. Events without coordinates leave the camera be.
  Future<void> _runPendingFocus() async {
    final controller = _controller;
    final event = _pendingFocus;
    if (controller == null || !_isStyleLoaded || event == null || !mounted) {
      return;
    }
    _pendingFocus = null;
    final latitude = event.latitude;
    final longitude = event.longitude;
    if (latitude == null || longitude == null) return;

    final target = focusCameraTarget(
      LatLng(latitude, longitude),
      zoom: focusZoom,
      offsetY: widget.obscuredBottom / 2,
    );
    await controller.animateCamera(
      CameraUpdate.newLatLngZoom(target, focusZoom),
      duration: const Duration(milliseconds: 600),
    );
  }

  @override
  void dispose() {
    _controller?.onFeatureTapped.remove(_onFeatureTapped);
    super.dispose();
  }

  /// Wires the controller up as soon as the platform view exists.
  ///
  /// The listener is registered here rather than in [_onStyleLoaded]: a style
  /// reload does not recreate the controller, and registering per style load
  /// would accumulate duplicate callbacks.
  void _onMapCreated(MapLibreMapController controller) {
    _controller = controller;
    controller.onFeatureTapped.add(_onFeatureTapped);
  }

  /// Routes a tap on the map's features: a group ([_clustersLayerId]) zooms
  /// in or lists its events, a pin opens its event's sheet.
  Future<void> _onFeatureTapped(
    Point<double> point,
    LatLng coordinates,
    String id,
    String layerId,
    Annotation? annotation,
  ) async {
    switch (layerId) {
      case _clustersLayerId:
        await _onClusterTapped(point, coordinates, id);
      case _eventsLayerId || _selectedLayerId:
        await _onPinTapped(point, id, layerId);
    }
  }

  /// The first feature of [layerId] drawn under [point], or `null` when the
  /// query fails or finds nothing.
  Future<Object?> _featureAt(Point<double> point, String layerId) async {
    final controller = _controller;
    if (controller == null) return null;
    try {
      final features = await controller.queryRenderedFeatures(point, [
        layerId,
      ], null);
      return features.isEmpty ? null : features.first;
    } on Object {
      return null;
    }
  }

  /// Opens the bottom detail sheet for a tapped event pin.
  ///
  /// The tapped feature id is not guaranteed to be the event id across
  /// platforms, so the feature's own `eventId` property is read back with
  /// [MapLibreMapController.queryRenderedFeatures]; the callback id is only a
  /// fallback when that query fails.
  Future<void> _onPinTapped(
    Point<double> point,
    String id,
    String layerId,
  ) async {
    if (_controller == null || !mounted) return;
    final eventId = featureEventId(await _featureAt(point, layerId)) ?? id;
    if (!mounted) return;

    final tapped = _pinnedById(eventId);
    if (tapped == null) return;
    widget.onSelectedEventChanged?.call(tapped);
  }

  /// The pinned event with [id], if any.
  Event? _pinnedById(String id) {
    for (final event in _pinned) {
      if (event.id == id) return event;
    }
    return null;
  }

  /// Zooms onto a tapped group until it splits, centred on it. A group that
  /// never splits (its events share a place, see [clusterMaxZoom]) lists its
  /// events instead, and picking one opens its sheet.
  ///
  /// The group's `cluster_id` and position are read back from the rendered
  /// feature; the callback id (MapLibre uses the cluster id as the feature id)
  /// and the tap position are the fallbacks.
  Future<void> _onClusterTapped(
    Point<double> point,
    LatLng tappedAt,
    String id,
  ) async {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final feature = await _featureAt(point, _clustersLayerId);
    final clusterId = featureClusterId(feature) ?? int.tryParse(id);
    if (clusterId == null || !mounted || controller != _controller) return;

    final int expansionZoom;
    try {
      expansionZoom = await controller.getClusterExpansionZoom(
        _eventsSourceId,
        clusterId,
      );
    } on Object {
      return;
    }
    // 0 means the group no longer exists: the pins changed under the tap.
    if (expansionZoom <= 0 || !mounted || controller != _controller) return;

    if (expansionZoom > clusterMaxZoom) {
      await _listClusterEvents(
        clusterId,
        size: featurePointCount(feature) ?? _pinned.length,
      );
      return;
    }

    final center = featurePoint(feature) ?? tappedAt;
    // Half a level past the split, so the camera settles on tiles where the
    // group is already apart rather than right on the boundary.
    final zoom = expansionZoom + 0.5;
    await controller.animateCamera(
      CameraUpdate.newLatLngZoom(
        focusCameraTarget(
          center,
          zoom: zoom,
          // An open sheet hides the bottom of the map: centre the group in
          // what is left.
          offsetY: widget.selectedEvent == null ? 0 : widget.obscuredBottom / 2,
        ),
        zoom,
      ),
      duration: const Duration(milliseconds: 500),
    );
  }

  /// Lists the events of the group [clusterId] (of [size] events) in a
  /// bottom sheet, then opens the one picked.
  Future<void> _listClusterEvents(int clusterId, {required int size}) async {
    final controller = _controller;
    if (controller == null) return;
    // Not `List<Map<String, dynamic>>`: `Map` here would name this widget.
    final List<Object> leaves;
    try {
      leaves = await controller.getClusterLeaves(
        _eventsSourceId,
        clusterId,
        limit: math.max(size, 1),
      );
    } on Object {
      return;
    }
    if (!mounted || controller != _controller) return;

    final events = [
      for (final leaf in leaves)
        if (featureEventId(leaf) case final id?) ?_pinnedById(id),
    ]..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    if (events.isEmpty) return;

    final picked = await showEventClusterSheet(context, events);
    if (picked == null || !mounted) return;
    widget.onSelectedEventChanged?.call(picked);
  }

  /// Closes the detail sheet when the map background is tapped.
  void _dismissSelectedEvent(Point<double> point, LatLng coordinates) {
    if (widget.selectedEvent == null) return;
    widget.onSelectedEventChanged?.call(null);
  }

  Future<void> _onStyleLoaded() async {
    final controller = _controller;
    if (controller == null || _isStyleLoaded || !mounted) return;
    setState(() => _isStyleLoaded = true);
    // Images belong to the style: a fresh one holds none of them yet.
    _pinImages.clear();

    final accent = _hexColor(_colors?.accentColor ?? const Color(0xFFFF8000));

    // Sources and layers may only be created once the style is loaded — before
    // this point the plugin rejects every style call with STYLE_NOT_READY.
    await controller.addSource(
      _eventsSourceId,
      const GeojsonSourceProperties(
        data: _emptyFeatureCollection,
        cluster: true,
        clusterRadius: clusterRadius,
        clusterMaxZoom: clusterMaxZoom,
        maxzoom: clusterMaxZoom,
      ),
    );
    // A group: an accent bubble ringed in white like the anchor dots, a
    // little larger as it holds more events. The accent is the same in the
    // light and dark palettes, so the theme never restyles it.
    await controller.addCircleLayer(
      _eventsSourceId,
      _clustersLayerId,
      CircleLayerProperties(
        circleRadius: [
          Expressions.step,
          [Expressions.get, 'point_count'],
          18,
          10,
          22,
          100,
          26,
        ],
        circleColor: accent,
        circleStrokeWidth: 3,
        circleStrokeColor: '#FFFFFF',
      ),
      filter: _isCluster,
    );
    await controller.addSymbolLayer(
      _eventsSourceId,
      _clusterCountLayerId,
      const SymbolLayerProperties(
        textField: [Expressions.get, 'point_count_abbreviated'],
        textFont: _clusterCountFonts,
        textSize: 14,
        textColor: '#FFFFFF',
        textAllowOverlap: true,
        textIgnorePlacement: true,
      ),
      filter: _isCluster,
      // Taps land on the bubble underneath.
      enableInteraction: false,
    );
    await controller.addSymbolLayer(
      _eventsSourceId,
      _eventsLayerId,
      _pinLayerProperties,
      filter: const [
        Expressions.not,
        [Expressions.has, 'point_count'],
      ],
    );
    await controller.addGeoJsonSource(
      _selectedSourceId,
      _emptyFeatureCollection,
    );
    await controller.addSymbolLayer(
      _selectedSourceId,
      _selectedLayerId,
      _pinLayerProperties,
    );
    // The tab can be closed while those platform calls are in flight; a
    // disposed map must not be handed more work.
    if (!mounted || controller != _controller) return;
    await controller.addGeoJsonSource(
      _userLocationSourceId,
      _emptyFeatureCollection,
    );
    await controller.addCircleLayer(
      _userLocationSourceId,
      _userLocationLayerId,
      CircleLayerProperties(
        // A dot the size of a fingertip, ringed in white so it stays legible
        // over any basemap.
        circleRadius: 7,
        circleColor: accent,
        circleStrokeWidth: 3,
        circleStrokeColor: '#FFFFFF',
        circleOpacity: 0.95,
      ),
    );
    if (!mounted || controller != _controller) return;
    await _syncPinsToMap();
    await _runPendingFocus();
    await _fitToPins();
    await _syncUserLocationToMap();
  }

  // Typed by inference: this class is itself named `Map`, so an explicit
  // `Map<String, dynamic>` annotation would resolve to the widget.
  static const _emptyFeatureCollection = {
    'type': 'FeatureCollection',
    'features': <dynamic>[],
  };

  /// Layer filter keeping the groups of the clustered source.
  static const _isCluster = [Expressions.has, 'point_count'];

  /// How a pin is drawn, in the clustered source and the selected one alike.
  static const _pinLayerProperties = SymbolLayerProperties(
    // Data-driven: each feature points at its own uploaded pin image.
    iconImage: [Expressions.get, 'icon'],
    // The PNG's bottom edge (the anchor dot's base) sits on the coordinate,
    // matching the FractionalTranslation(-0.5, -1) of the old overlay.
    iconAnchor: 'bottom',
    // Pins always render, even when several overlap: grouping is what keeps
    // them apart, and a pin MapLibre chose to hide could not be tapped.
    iconAllowOverlap: true,
    iconIgnorePlacement: true,
  );

  /// Events that can actually be pinned: they carry coordinates and an id to
  /// key their image by.
  List<Event> get _pinnableEvents =>
      _pinned.where((event) => event.isPinnable).toList();

  /// Renders each pinnable event's pin to a PNG, uploads it as a style image,
  /// and points the GeoJSON source at the matching features.
  ///
  /// Only new or changed pins are rendered and uploaded; see [_pinImages] for
  /// why an image is never replaced in place.
  ///
  /// Images are added before the source data so every feature's `icon` exists
  /// by the time the layer needs it — adding both in one frame can let the
  /// platform drop the freshly registered icon from the texture atlas.
  Future<void> _syncPinsToMap() async {
    final controller = _controller;
    final colors = _colors;
    final textStyles = _textStyles;
    if (controller == null ||
        colors == null ||
        textStyles == null ||
        !_isStyleLoaded) {
      return;
    }
    if (_syncing) {
      _syncAgain = true;
      return;
    }

    _syncing = true;
    try {
      // Collected as `dynamic` because `Map<String, dynamic>` would name this
      // widget class rather than the core collection type.
      final features = <dynamic>[];
      final selectedFeatures = <dynamic>[];
      final selectedId = widget.selectedEvent?.id;
      for (final event in _pinnableEvents) {
        final look = (
          name: event.name,
          emoji: event.emojiIcon,
          accent: colors.accentColor,
          card: colors.cardColor,
          label: textStyles.labelStyle,
          pixelRatio: _devicePixelRatio,
        );
        final uploaded = _pinImages[event.id];
        var iconId = uploaded?.iconId;
        if (uploaded == null || uploaded.look != look) {
          final bytes = await renderEventPinPng(
            name: event.name,
            emoji: event.emojiIcon,
            colors: colors,
            textStyles: textStyles,
            devicePixelRatio: _devicePixelRatio,
          );
          // The map or the events may have been replaced mid-render; the
          // successor's own sync will handle the current state.
          if (!mounted || controller != _controller) return;

          iconId = 'event-pin-${event.id}-${_pinImageSerial++}';
          await controller.addImage(iconId, bytes);
          _pinImages[event.id] = (look: look, iconId: iconId);
        }
        // The open event goes to its own unclustered source, so its pin
        // stays visible whatever groups form around it.
        (event.id == selectedId ? selectedFeatures : features).add({
          'type': 'Feature',
          'id': event.id,
          'properties': {
            'icon': iconId,
            'name': event.name,
            'eventId': event.id,
          },
          'geometry': {
            'type': 'Point',
            'coordinates': [event.longitude!, event.latitude!],
          },
        });
      }

      // A pin moving between the two sources is added to its new one before
      // it leaves the old one: drawn twice for a frame at worst, never
      // missing. With a selection it moves into the selected source,
      // without one it moves back into the groups.
      final updates = [
        (_selectedSourceId, selectedFeatures),
        (_eventsSourceId, features),
      ];
      for (final (sourceId, sourceFeatures)
          in selectedFeatures.isEmpty ? updates.reversed : updates) {
        if (!mounted || controller != _controller) return;
        await controller.setGeoJsonSource(sourceId, {
          'type': 'FeatureCollection',
          'features': sourceFeatures,
        });
      }
    } finally {
      _syncing = false;
    }

    if (_syncAgain) {
      _syncAgain = false;
      await _syncPinsToMap();
    }
  }

  /// Frames the camera around every pinnable event, once, after the style is
  /// ready and events have loaded.
  ///
  /// With several events the camera fits their bounding box (inset by
  /// [padding] so pins aren't flush to the edges). A lone event can't use the
  /// bounds API — a zero-size box zooms to the maximum — so it falls back to a
  /// fixed street-level zoom on that point instead.
  Future<void> _fitToPins() async {
    final controller = _controller;
    if (controller == null || !_isStyleLoaded || _hasFitCamera) return;

    final events = _pinnableEvents;
    if (events.isEmpty) return;
    // Mark up front so a second trigger while the animation runs is a no-op.
    _hasFitCamera = true;

    const padding = 60.0;
    // Extra room at the top so the topmost pin clears the header area.
    const topPadding = padding + 40;

    if (events.length == 1) {
      final only = events.single;
      await controller.animateCamera(
        CameraUpdate.newLatLngZoom(LatLng(only.latitude!, only.longitude!), 13),
        duration: const Duration(milliseconds: 500),
      );
      return;
    }

    var minLat = events.first.latitude!;
    var maxLat = events.first.latitude!;
    var minLng = events.first.longitude!;
    var maxLng = events.first.longitude!;
    for (final event in events.skip(1)) {
      minLat = math.min(minLat, event.latitude!);
      maxLat = math.max(maxLat, event.latitude!);
      minLng = math.min(minLng, event.longitude!);
      maxLng = math.max(maxLng, event.longitude!);
    }

    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        left: padding,
        top: topPadding,
        right: padding,
        bottom: padding,
      ),
      duration: const Duration(milliseconds: 700),
    );
  }

  /// Pushes the stored device fix into its GeoJSON source, if the style is
  /// ready. Safe to call before a fix exists or before the style loads.
  Future<void> _syncUserLocationToMap() async {
    final controller = _controller;
    final location = _userLocation;
    if (controller == null || location == null || !_isStyleLoaded) return;

    await controller.setGeoJsonSource(_userLocationSourceId, {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [location.longitude, location.latitude],
          },
        },
      ],
    });
  }

  /// Asks for the device's position — prompting for permission — then centres
  /// the camera on the fix and marks it.
  Future<void> _locateUser() async {
    if (_isLocating) return;
    setState(() => _isLocating = true);

    final result = await widget.locationService.locate();
    if (!mounted) return;
    setState(() => _isLocating = false);

    final location = result.location;
    if (location == null) {
      _showLocationFailure(result.failure!);
      return;
    }

    final target = LatLng(location.latitude, location.longitude);
    setState(() => _userLocation = target);
    await _syncUserLocationToMap();

    final controller = _controller;
    if (controller == null || !_isStyleLoaded) return;
    await controller.animateCamera(
      CameraUpdate.newLatLngZoom(target, 15),
      duration: const Duration(milliseconds: 600),
    );
  }

  /// Explains why a locate failed, with a shortcut to the settings that can
  /// unblock it.
  void _showLocationFailure(LocationFailure failure) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(_locationFailureMessage(failure)),
        action: switch (failure) {
          LocationFailure.serviceDisabled => SnackBarAction(
            label: 'Paramètres',
            onPressed: () => widget.locationService.openLocationSettings(),
          ),
          LocationFailure.permissionDeniedForever => SnackBarAction(
            label: 'Paramètres',
            onPressed: () => widget.locationService.openAppSettings(),
          ),
          LocationFailure.permissionDenied ||
          LocationFailure.unavailable => null,
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<CustomColors>()!;
    final textStyles = Theme.of(context).extension<CustomTextStyles>()!;
    _colors = colors;
    _textStyles = textStyles;
    _devicePixelRatio = MediaQuery.devicePixelRatioOf(context);

    // Subscribe to the event list so the pins refresh when it changes.
    final events = context.select<EventController, List<Event>>(
      (controller) => controller.events,
    );
    // The type filter shared with the Events tab; absent in some tests.
    final types = context.select<EventTypeFilter?, Set<EventCategory>>(
      (filter) => filter?.selected ?? const {},
    );
    // Re-render when the event list or the filter changes, and when the theme
    // changes — the pin bitmaps bake in the theme's colours, so a palette
    // switch has to re-upload them to stay in step.
    final themeChanged =
        colors.accentColor != _accentBeforeBuild ||
        colors.cardColor != _cardBeforeBuild;
    if (!identical(events, _sourceEvents) ||
        !identical(types, _typesBeforeBuild) ||
        themeChanged) {
      _sourceEvents = events;
      _typesBeforeBuild = types;
      _events = filterByCategories(
        EventController.splitUpcoming(events).upcoming,
        types,
      );
      _accentBeforeBuild = colors.accentColor;
      _cardBeforeBuild = colors.cardColor;
      // Sync after this build: MapLibre may still be loading its style, in
      // which case the style callback runs this itself. Fit once real events
      // land so the camera doesn't lock onto an empty map.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _syncPinsToMap();
        await _fitToPins();
      });
    }

    // An event dropped by a refresh (deleted, or no longer visible) closes its
    // sheet in `MapPage`, which waits for a finished load and says why.

    return Stack(
      children: [
        MapLibreMap(
          onMapCreated: _onMapCreated,
          onStyleLoadedCallback: _onStyleLoaded,
          onMapClick: _dismissSelectedEvent,
          initialCameraPosition: const CameraPosition(
            target: LatLng(43.57, 1.464),
            zoom: 12,
          ),
          styleString:
              'https://api.maptiler.com/maps/01a1343d-e0c3-7e05-93c1-743d65f9b644/style.json?key=nHhdC9Q6mdTwQ6qo9eiV',
        ),
        // Opaque overlay covers the blank map until the style is ready, then
        // fades out. [IgnorePointer] releases taps as soon as loading ends so
        // the map underneath is interactive during the fade.
        Positioned.fill(
          child: IgnorePointer(
            ignoring: _isStyleLoaded,
            child: AnimatedOpacity(
              opacity: _isStyleLoaded ? 0 : 1,
              duration: const Duration(milliseconds: 250),
              child: Container(
                color: colors.mainBackgroundColor,
                alignment: Alignment.center,
                child: LoadingDots(color: colors.accentColor),
              ),
            ),
          ),
        ),
        // Locate control. Sits above the loading overlay so it stays tappable
        // from the first frame.
        Positioned(
          top: 16,
          right: 16,
          child: _LocateButton(
            isLoading: _isLocating,
            colors: colors,
            onPressed: _locateUser,
          ),
        ),
      ],
    );
  }
}

/// Everything a pin bitmap is drawn from. Records compare by value, so two
/// equal looks render the same image.
typedef _PinLook = ({
  String name,
  String emoji,
  Color accent,
  Color card,
  TextStyle label,
  double pixelRatio,
});

/// `#RRGGBB` for a MapLibre style colour, dropping the alpha channel.
String _hexColor(Color color) {
  final rgb = color.toARGB32() & 0xFFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// User-facing explanation for a failed locate.
String _locationFailureMessage(LocationFailure failure) => switch (failure) {
  LocationFailure.serviceDisabled =>
    'Activez la localisation de votre appareil pour vous situer sur la carte.',
  LocationFailure.permissionDenied => 'Autorisation de localisation refusée.',
  LocationFailure.permissionDeniedForever =>
    'Autorisation refusée. Activez-la dans les paramètres.',
  LocationFailure.unavailable =>
    'Impossible de récupérer votre position pour le moment.',
};

/// Circular, tappable "locate me" control floating over the map.
///
/// Shows a spinner in place of the crosshair while a fix is in flight, and is
/// inert in that state so a second tap cannot start a parallel lookup.
class _LocateButton extends StatelessWidget {
  const _LocateButton({
    required this.isLoading,
    required this.colors,
    required this.onPressed,
  });

  final bool isLoading;
  final CustomColors colors;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Ma position',
      child: Material(
        color: colors.cardColor,
        elevation: 3,
        shape: CircleBorder(
          side: BorderSide(color: colors.borderColor, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isLoading ? null : onPressed,
          child: SizedBox(
            width: 44,
            height: 44,
            child: isLoading
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.accentColor,
                    ),
                  )
                : Icon(Icons.my_location, size: 22, color: colors.accentColor),
          ),
        ),
      ),
    );
  }
}
