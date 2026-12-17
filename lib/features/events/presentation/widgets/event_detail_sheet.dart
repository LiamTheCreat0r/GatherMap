import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/theme/custom_colors.dart';
import '../../../../core/theme/custom_text_styles.dart';
import '../../../../core/widgets/avatar_row.dart';
import '../../../../core/widgets/loading_dots.dart';
import '../../../chats/presentation/widgets/event_chat_tab.dart';
import '../../../invitations/presentation/event_invite_page.dart';
import '../../domain/address_search.dart';
import '../../domain/event.dart';
import '../../domain/event_guest.dart';
import '../event_controller.dart';
import '../event_formatters.dart';
import '../event_guest_controller.dart';
import '../event_photo_controller.dart';
import 'bring_list_tab.dart';
import 'event_form_fields.dart';
import 'event_photos_tab.dart';

/// The tabs of the event detail sheet, in display order.
enum _DetailTab { overview, guests, chat, bring, photos }

extension on _DetailTab {
  String get label => switch (this) {
    _DetailTab.overview => 'APERÇU',
    _DetailTab.guests => 'INVITÉS',
    _DetailTab.chat => 'CHAT',
    _DetailTab.bring => 'APPORTER',
    _DetailTab.photos => 'PHOTOS',
  };

  IconData get icon => switch (this) {
    _DetailTab.overview => Icons.description_outlined,
    _DetailTab.guests => Icons.group_outlined,
    _DetailTab.chat => Icons.chat_bubble_outline,
    _DetailTab.bring => Icons.shopping_bag_outlined,
    _DetailTab.photos => Icons.photo_camera_outlined,
  };
}

/// Google Maps-style bottom panel for one event.
///
/// Non-modal: it is placed in the map page's `Stack`, above the map, header and
/// create-event button, so the map remains interactive behind it. It starts
/// compact (title, date and the RSVP buttons, which show the answer counts).
///
/// The whole sheet can be dragged, like the Google Maps place sheet: dragging
/// up grows it to fill the page body before the content scrolls, and dragging
/// down scrolls the content back to its top before shrinking or closing the
/// sheet. A flick moves it on to the next size.
class EventDetailSheet extends StatefulWidget {
  const EventDetailSheet({
    super.key,
    required this.event,
    required this.onClose,
    this.currentUserId,
  });

  /// The event whose details are shown.
  final Event event;

  /// The signed-in user, or `null` when unknown. The event's organiser cannot
  /// answer the RSVP: they are counted as coming.
  final String? currentUserId;

  /// Closes the sheet; the map clears its selected event.
  final VoidCallback onClose;

  /// Height the sheet opens at, as a fraction of the height it is given.
  /// Public so the map can keep a focused pin clear of it.
  static const double compactSize = 0.36;

  @override
  State<EventDetailSheet> createState() => _EventDetailSheetState();
}

class _EventDetailSheetState extends State<EventDetailSheet>
    with SingleTickerProviderStateMixin {
  static const double _minSize = 0.18;
  static const double _compactSize = EventDetailSheet.compactSize;
  static const double _expandedSize = 1;

  /// Sizes the sheet rests at, smallest first. Releasing below the first one
  /// closes the sheet.
  static const List<double> _snapSizes = [_compactSize, _expandedSize];

  /// Release speed, in logical pixels per second, above which a drag counts as
  /// a flick: the sheet moves on to the next snap size in the flick's
  /// direction, however short the drag was.
  static const double _flingVelocity = 500;

  /// How far past a snap size the sheet must be before a flick treats that
  /// size as already left behind.
  static const double _snapTolerance = 0.02;

  /// Critically damped, so a released sheet settles without bouncing.
  static final SpringDescription _settleSpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 500, ratio: 1);

  late final AnimationController _sheetAnimation;

  /// Scrolls the panel content, handing drags to the sheet first; see
  /// [_SheetScrollPosition].
  late final ScrollController _contentController = _SheetScrollController(this);

  /// Height the sheet sizes against, from the last layout.
  double _availableHeight = 0;

  _DetailTab _activeTab = _DetailTab.overview;

  /// Guards against closing more than once after a downward drag.
  bool _isDismissing = false;

  /// The shared guest controller, read once in [initState].
  late final EventGuestController _guests;

  /// The shared photo controller, when the app provides one. Loaded with the
  /// sheet so the tab shows its count before it is opened.
  late final EventPhotoController? _photos;

  @override
  void initState() {
    super.initState();
    _sheetAnimation = AnimationController(
      vsync: this,
      lowerBound: _minSize,
      upperBound: _expandedSize,
      value: _compactSize,
      duration: const Duration(milliseconds: 260),
    );
    // Kept so `dispose` can stop following the guest list without looking the
    // controller up from a deactivated context.
    _guests = context.read<EventGuestController>();
    _photos = context.read<EventPhotoController?>();
    // Deferred so the controller's loading notification lands after this build
    // rather than during it. Loading also follows the guest list over
    // realtime until the sheet closes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _guests.loadFor(widget.event);
      _photos?.loadFor(widget.event.id);
    });
  }

  @override
  void dispose() {
    _guests.stopFollowing();
    _photos?.stopFollowing();
    _sheetAnimation.dispose();
    _contentController.dispose();
    super.dispose();
  }

  void _selectTab(_DetailTab tab) {
    setState(() => _activeTab = tab);
    if (_sheetAnimation.value < 0.6) {
      _sheetAnimation.animateTo(
        _expandedSize,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// True when the sheet fills the page body, so drags scroll the content.
  bool get _isExpanded => _sheetAnimation.value >= _expandedSize - 0.001;

  /// Stops a settle in progress so a new drag takes over from where it is.
  void _stopSheet() => _sheetAnimation.stop();

  /// Moves the sheet with the finger by [delta] logical pixels (positive is
  /// down) and returns the part it could not absorb, having hit its full or
  /// smallest size.
  double _dragSheetBy(double delta) {
    if (_availableHeight <= 0 || _isDismissing) return delta;
    final current = _sheetAnimation.value;
    final next = (current - delta / _availableHeight).clamp(
      _minSize,
      _expandedSize,
    );
    _sheetAnimation.value = next;
    return delta - (current - next) * _availableHeight;
  }

  /// Settles the sheet once a drag on it is released, given the finger's
  /// downward [velocity] in logical pixels per second.
  ///
  /// A flick moves to the next snap size in its direction, like the Google
  /// Maps place sheet, so the sheet can be thrown open without dragging it
  /// past halfway. A slow release snaps to the nearest size instead.
  ///
  /// The sheet then springs to that size starting at the finger's release
  /// speed, so a throw keeps its momentum instead of restarting from rest.
  void _settleSheet(double velocity) {
    if (_isDismissing) return;

    final target = _releaseTarget(_sheetAnimation.value, velocity);
    if (target == null) {
      _dismiss();
      return;
    }

    // Downward pixels per second → sheet-size fractions per second, growing
    // upward like the size does.
    final sizeVelocity = _availableHeight > 0
        ? -velocity / _availableHeight
        : 0.0;
    _sheetAnimation.animateWith(
      SpringSimulation(
        _settleSpring,
        _sheetAnimation.value,
        target,
        sizeVelocity,
      ),
    );
  }

  /// The snap size the sheet should settle at after a release at [size] with
  /// a downward [velocity] in pixels per second, or `null` to close it.
  double? _releaseTarget(double size, double velocity) {
    if (velocity < -_flingVelocity) {
      for (final snap in _snapSizes) {
        if (snap > size + _snapTolerance) return snap;
      }
      return _snapSizes.last;
    }

    if (velocity > _flingVelocity) {
      for (final snap in _snapSizes.reversed) {
        if (snap < size - _snapTolerance) return snap;
      }
      return null;
    }

    final closeThreshold = (_minSize + _snapSizes.first) / 2;
    if (size < closeThreshold) return null;

    var nearest = _snapSizes.first;
    for (final snap in _snapSizes) {
      if ((snap - size).abs() < (nearest - size).abs()) nearest = snap;
    }
    return nearest;
  }

  /// Runs an edit through [EventController], explaining a failure in a snack
  /// bar. The sheet picks the updated event up from the controller.
  Future<void> _save(
    Future<Event?> Function(EventController events) write,
  ) async {
    final events = context.read<EventController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final updated = await write(events);
    if (!mounted || updated != null) return;
    messenger?.showSnackBar(
      SnackBar(content: Text(events.error ?? 'La modification a échoué.')),
    );
  }

  /// Asks for the « À propos » text.
  Future<void> _editDescription(Event event) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _DescriptionEditor(initialValue: event.description),
    );
    if (text == null || text == event.description || !mounted) return;
    await _save((events) => events.update(event.id, description: text));
  }

  /// Asks for a new place, picked from the geocoder so the pin can move.
  Future<void> _editLocation(Event event) async {
    final picked = await showDialog<AddressSuggestion>(
      context: context,
      builder: (_) => _LocationEditor(initialValue: event.location),
    );
    if (picked == null || !mounted) return;
    await _save(
      (events) => events.update(
        event.id,
        location: picked.placeName,
        latitude: picked.latitude,
        longitude: picked.longitude,
      ),
    );
  }

  /// Asks for a new date, then a new time.
  Future<void> _editSchedule(Event event) async {
    final current = event.scheduledAt;
    final today = DateUtils.dateOnly(DateTime.now());
    final day = DateUtils.dateOnly(current);
    final date = await showDatePicker(
      context: context,
      initialDate: day,
      // A past event keeps its own date pickable.
      firstDate: day.isBefore(today) ? day : today,
      lastDate: today.add(const Duration(days: 365 * 5)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    final scheduledAt = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    await _save((events) => events.update(event.id, scheduledAt: scheduledAt));
  }

  /// Opens the invite page in edit mode, then reloads the guest book so the
  /// tab and counts reflect the additions and removals.
  Future<void> _manageGuests(Event event) async {
    await showEventInvitePage(context, event, editing: true);
    if (!mounted) return;
    await context.read<EventGuestController>().loadFor(event);
  }

  /// Asks to remove [person] from the event, then deletes their invitation
  /// and explains a refusal in a snack bar.
  Future<void> _removeGuest(EventPerson person) async {
    final colors = context.colors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.cardColor,
        title: Text('Retirer ${person.displayName} ?'),
        content: const Text(
          'Son invitation et sa réponse seront supprimées. Si l’événement est '
          'partagé avec un de ses cercles, elle pourra toujours le voir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            key: const ValueKey('event-guest-remove-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: colors.dangerColor),
            child: const Text('Retirer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final guests = context.read<EventGuestController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failure = await guests.removeGuest(person.id);
    if (!mounted || failure == null) return;
    messenger?.showSnackBar(SnackBar(content: Text(failure)));
  }

  /// Saves the viewer's RSVP, explaining a refusal in a snack bar. Tapping
  /// the answer already given does nothing.
  Future<void> _respond(bool attending) async {
    final viewerId = widget.currentUserId;
    if (viewerId == null) return;
    final guests = context.read<EventGuestController>();
    if (guests.answerOf(viewerId) == attending) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failure = await guests.respond(
      userId: viewerId,
      attending: attending,
    );
    if (!mounted || failure == null) return;
    messenger?.showSnackBar(SnackBar(content: Text(failure)));
  }

  void _dismiss() {
    if (_isDismissing) return;
    _isDismissing = true;
    _sheetAnimation.stop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onClose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final guestController = context.watch<EventGuestController>();
    // The freshest copy, so an edit (or a realtime update) shows at once.
    final event =
        context.select<EventController?, Event?>(
          (events) => events?.events
              .where((candidate) => candidate.id == widget.event.id)
              .firstOrNull,
        ) ??
        widget.event;
    final accent = eventColorFromHex(event.color, colors.accentColor);
    final isUpcoming = eventIsUpcoming(event.scheduledAt);
    final isOrganizer =
        widget.currentUserId != null && widget.currentUserId == event.ownerId;
    // The organiser is always coming, so they have nothing to answer; nobody
    // answers once the event has started.
    final canAnswer =
        widget.currentUserId != null &&
        !isOrganizer &&
        RsvpRules.isOpen(event.scheduledAt, DateTime.now());
    final answer = guestController.answerOf(widget.currentUserId);
    final photoCount = context.select<EventPhotoController?, int?>(
      (photos) =>
          photos != null && photos.eventId == event.id && photos.hasLoaded
          ? photos.photos.length
          : null,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        _availableHeight = availableHeight;
        return AnimatedBuilder(
          animation: _sheetAnimation,
          builder: (context, _) {
            return Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                key: const ValueKey('event-detail-sheet'),
                width: double.infinity,
                height: availableHeight * _sheetAnimation.value,
                child: DecoratedBox(
                  key: const ValueKey('event-detail-panel'),
                  decoration: BoxDecoration(
                    color: colors.cardColor,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(22),
                    ),
                    border: Border(top: BorderSide(color: colors.borderColor)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.24),
                        blurRadius: 18,
                        offset: const Offset(0, -4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      // The handle sits above the scrolling content, so it
                      // drives the sheet itself; the content hands its drags
                      // over through [_SheetScrollPosition].
                      GestureDetector(
                        key: const ValueKey('event-detail-handle'),
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragStart: (_) => _stopSheet(),
                        onVerticalDragUpdate: (details) =>
                            _dragSheetBy(details.delta.dy),
                        onVerticalDragEnd: (details) =>
                            _settleSheet(details.velocity.pixelsPerSecond.dy),
                        child: const SizedBox(
                          width: double.infinity,
                          child: _DragHandle(),
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          key: const ValueKey('event-detail-scroll'),
                          controller: _contentController,
                          // Always scrollable, so short content still takes
                          // the drags that move the sheet. Clamping, so the
                          // content never bounces while the sheet moves.
                          physics: const AlwaysScrollableScrollPhysics(
                            parent: ClampingScrollPhysics(),
                          ),
                          padding: EdgeInsets.zero,
                          children: [
                            KeyedSubtree(
                              key: const ValueKey('event-detail-header'),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _CompactHeader(
                                    event: event,
                                    accent: accent,
                                    isUpcoming: isUpcoming,
                                    organizer: guestController.organizer,
                                    onClose: widget.onClose,
                                  ),
                                  _RsvpButtons(
                                    attending: guestController.attending,
                                    declined: guestController.declined,
                                    answer: answer,
                                    onAttend: canAnswer
                                        ? () => _respond(true)
                                        : null,
                                    onDecline: canAnswer
                                        ? () => _respond(false)
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                            _TabStrip(
                              active: _activeTab,
                              accent: accent,
                              photoCount: photoCount,
                              onSelected: _selectTab,
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                              child: _buildTab(
                                guestController,
                                event: event,
                                isOrganizer: isOrganizer,
                                accent: accent,
                                colors: colors,
                                textStyles: textStyles,
                              ),
                            ),
                            const SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// The bring-list of [event] (the live one, so edits to its date move the
  /// lock at once) for the signed-in viewer. Attendance comes from the
  /// viewer's own invitation, which RLS always lets them read.
  Widget _bringTab(EventGuestController guests, Event event) {
    return BringListTab(
      event: event,
      viewerId: widget.currentUserId,
      viewerAccepted: _viewerAccepted(guests),
    );
  }

  /// Whether the viewer answered « Je viens »: their own invitation, which
  /// RLS always lets them read.
  bool _viewerAccepted(EventGuestController guests) {
    final viewerId = widget.currentUserId;
    return guests.guests.any(
      (guest) => guest.person.id == viewerId && guest.accepted == true,
    );
  }

  Widget _buildTab(
    EventGuestController controller, {
    required Event event,
    required bool isOrganizer,
    required Color accent,
    required CustomColors colors,
    required CustomTextStyles textStyles,
  }) {
    return switch (_activeTab) {
      _DetailTab.overview => _OverviewTab(
        event: event,
        accent: accent,
        colors: colors,
        textStyles: textStyles,
        // Only the organiser may change their event (the `event_update_own`
        // policy enforces it too).
        onEditDescription: isOrganizer ? () => _editDescription(event) : null,
        onEditLocation: isOrganizer ? () => _editLocation(event) : null,
        onEditSchedule: isOrganizer ? () => _editSchedule(event) : null,
      ),
      _DetailTab.guests => _GuestsTab(
        controller: controller,
        accent: accent,
        colors: colors,
        textStyles: textStyles,
        onManage: isOrganizer ? () => _manageGuests(event) : null,
        onRemove: isOrganizer ? _removeGuest : null,
      ),
      // Still reachable here once the event is past and its chat has left
      // the Messages list.
      _DetailTab.chat => EventChatTab(
        eventId: event.id,
        viewerId: widget.currentUserId,
      ),
      _DetailTab.bring => _bringTab(controller, event),
      _DetailTab.photos =>
        _photos == null
            ? _EmptyTab(
                icon: Icons.photo_camera_outlined,
                title: 'Aucune photo',
                message: 'Les photos partagées apparaîtront ici.',
                colors: colors,
                textStyles: textStyles,
              )
            : EventPhotosTab(
                event: event,
                viewerId: widget.currentUserId,
                viewerAccepted: _viewerAccepted(controller),
              ),
    };
  }
}

/// Small centred grabber at the top of the sheet.
class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 12),
      child: Center(
        child: Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: colors.borderColor,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

/// Compact, always-visible row: emoji, title, status, date and organiser.
class _CompactHeader extends StatelessWidget {
  const _CompactHeader({
    required this.event,
    required this.accent,
    required this.isUpcoming,
    required this.organizer,
    required this.onClose,
  });

  final Event event;
  final Color accent;
  final bool isUpcoming;
  final EventPerson? organizer;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              shape: BoxShape.circle,
              border: Border.all(color: accent.withValues(alpha: 0.45)),
            ),
            child: Text(
              event.emojiIcon.isEmpty ? '📅' : event.emojiIcon,
              style: const TextStyle(fontSize: 24, height: 1.2),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        event.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textStyles.mainTitleStyle.copyWith(
                          color: colors.primaryTextColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _StatusPill(isUpcoming: isUpcoming, accent: accent),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  formatEventShortDate(event.scheduledAt),
                  style: textStyles.labelStyle.copyWith(
                    color: colors.secondaryTextColor,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 14,
                      color: colors.secondaryTextColor,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        event.location,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textStyles.labelStyle.copyWith(
                          color: colors.secondaryTextColor,
                        ),
                      ),
                    ),
                  ],
                ),
                if (organizer != null) ...[
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Avatar(
                        name: organizer!.displayName,
                        index: 0,
                        ringColor: colors.cardColor,
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'organisé par ',
                                style: textStyles.legendStyle.copyWith(
                                  color: colors.secondaryTextColor,
                                ),
                              ),
                              TextSpan(
                                text: organizer!.displayName,
                                style: textStyles.labelStyle.copyWith(
                                  color: colors.primaryTextColor,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('event-detail-close'),
            onPressed: onClose,
            tooltip: 'Fermer',
            icon: const Icon(Icons.close),
            color: colors.secondaryTextColor,
          ),
        ],
      ),
    );
  }
}

/// `À venir` / `Passé` pill.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.isUpcoming, required this.accent});

  final bool isUpcoming;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final color = isUpcoming ? accent : colors.secondaryTextColor;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        isUpcoming ? 'À venir' : 'Passé',
        style: textStyles.legendStyle.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// The two RSVP answers, each a button showing how many guests gave it.
///
/// Tapping one is how the signed-in user answers; the one matching their
/// [answer] is highlighted. A `null` callback (the organiser's view, a started
/// event) leaves the counts showing but not tappable.
class _RsvpButtons extends StatelessWidget {
  const _RsvpButtons({
    required this.attending,
    required this.declined,
    required this.answer,
    required this.onAttend,
    required this.onDecline,
  });

  final int attending;
  final int declined;

  /// The viewer's answer: `true` coming, `false` not, `null` none yet.
  final bool? answer;
  final VoidCallback? onAttend;
  final VoidCallback? onDecline;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: _RsvpButton(
              key: const ValueKey('rsvp-attend'),
              icon: Icons.check,
              count: attending,
              label: attending == 1 ? 'présent' : 'présents',
              color: colors.successColor,
              selected: answer == true,
              onTap: onAttend,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _RsvpButton(
              key: const ValueKey('rsvp-decline'),
              icon: Icons.close,
              count: declined,
              label: declined == 1 ? 'absent' : 'absents',
              color: colors.dangerColor,
              selected: answer == false,
              onTap: onDecline,
            ),
          ),
        ],
      ),
    );
  }
}

class _RsvpButton extends StatelessWidget {
  const _RsvpButton({
    super.key,
    required this.icon,
    required this.count,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final int count;
  final String label;
  final Color color;

  /// Whether this is the viewer's answer.
  final bool selected;

  /// `null` shows the count without the button look.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textStyles = context.textStyles;
    final enabled = onTap != null;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(999),
      side: BorderSide(
        color: enabled || selected ? color : color.withValues(alpha: 0.45),
        width: selected ? 2.5 : (enabled ? 1.5 : 1),
      ),
    );

    return Semantics(
      button: enabled,
      selected: selected,
      child: Material(
        color: color.withValues(
          alpha: selected ? 0.32 : (enabled ? 0.16 : 0.08),
        ),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashColor: color.withValues(alpha: 0.24),
          highlightColor: color.withValues(alpha: 0.12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$count',
                          style: textStyles.actionStyle.copyWith(
                            color: color,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        TextSpan(
                          text: ' $label',
                          style: textStyles.actionStyle.copyWith(color: color),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Icon-above-label tab strip with an orange underline for the active tab.
class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.active,
    required this.accent,
    required this.onSelected,
    this.photoCount,
  });

  final _DetailTab active;
  final Color accent;
  final ValueChanged<_DetailTab> onSelected;

  /// Shown next to « PHOTOS » once loaded, when there are any.
  final int? photoCount;

  String _labelOf(_DetailTab tab) => switch (tab) {
    _DetailTab.photos when (photoCount ?? 0) > 0 =>
      '${tab.label} ($photoCount)',
    _ => tab.label,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.borderColor)),
        ),
        child: Row(
          children: [
            for (final tab in _DetailTab.values)
              Expanded(
                child: InkWell(
                  onTap: () => onSelected(tab),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          tab.icon,
                          size: 20,
                          color: tab == active
                              ? accent
                              : colors.secondaryTextColor,
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _labelOf(tab),
                            maxLines: 1,
                            style: context.textStyles.legendStyle.copyWith(
                              color: tab == active
                                  ? accent
                                  : colors.secondaryTextColor,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          height: 2,
                          width: tab == active ? 26 : 0,
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Overview tab: hero block, about, location and model-derived details.
class _OverviewTab extends StatelessWidget {
  const _OverviewTab({
    required this.event,
    required this.accent,
    required this.colors,
    required this.textStyles,
    this.onEditDescription,
    this.onEditLocation,
    this.onEditSchedule,
  });

  final Event event;
  final Color accent;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  /// Edit actions, set only for the organiser; `null` leaves a section
  /// read-only.
  final VoidCallback? onEditDescription;
  final VoidCallback? onEditLocation;
  final VoidCallback? onEditSchedule;

  @override
  Widget build(BuildContext context) {
    final createdAt = event.createdAt;
    final hasCreatedAt = createdAt != null && createdAt.year > 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionCard(
          key: const ValueKey('event-edit-description'),
          label: 'À PROPOS',
          colors: colors,
          textStyles: textStyles,
          onTap: onEditDescription,
          child: event.description.trim().isEmpty
              ? Text(
                  onEditDescription == null
                      ? 'Aucune description pour cet événement.'
                      : 'Ajoutez une description pour vos invités.',
                  style: textStyles.bodyTextStyle.copyWith(
                    color: colors.secondaryTextColor,
                  ),
                )
              : Text(
                  event.description,
                  style: textStyles.bodyTextStyle.copyWith(
                    color: colors.primaryTextColor,
                  ),
                ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          key: const ValueKey('event-edit-location'),
          label: 'LIEU',
          colors: colors,
          textStyles: textStyles,
          onTap: onEditLocation,
          child: Row(
            children: [
              Icon(Icons.place_outlined, size: 18, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  event.location,
                  style: textStyles.bodyTextStyle.copyWith(
                    color: colors.primaryTextColor,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          label: 'DÉTAILS',
          colors: colors,
          textStyles: textStyles,
          child: Column(
            children: [
              _DetailRow(
                key: const ValueKey('event-edit-when'),
                icon: Icons.schedule_outlined,
                label: 'Quand',
                value: formatEventLongDate(event.scheduledAt),
                colors: colors,
                textStyles: textStyles,
                onTap: onEditSchedule,
                trailing: onEditSchedule == null
                    ? null
                    : Icon(
                        Icons.edit_outlined,
                        size: 16,
                        color: colors.secondaryTextColor,
                      ),
              ),
              if (hasCreatedAt) ...[
                const SizedBox(height: 10),
                _DetailRow(
                  icon: Icons.edit_calendar_outlined,
                  label: 'Créé le',
                  value: formatEventShortDate(createdAt),
                  colors: colors,
                  textStyles: textStyles,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Rounded card with a small uppercase label above its content.
///
/// With [onTap] the whole card is tappable and shows a pencil next to its
/// label.
class _SectionCard extends StatelessWidget {
  const _SectionCard({
    super.key,
    required this.label,
    required this.child,
    required this.colors,
    required this.textStyles,
    this.onTap,
  });

  final String label;
  final Widget child;
  final CustomColors colors;
  final CustomTextStyles textStyles;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return Material(
      color: colors.secondarySurfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colors.borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: textStyles.legendStyle.copyWith(
                        color: colors.secondaryTextColor,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: colors.secondaryTextColor,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// One labelled value of the « DÉTAILS » card; tappable when [onTap] is set,
/// with an optional [trailing] control.
class _DetailRow extends StatelessWidget {
  const _DetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.colors,
    required this.textStyles,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final CustomColors colors;
  final CustomTextStyles textStyles;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: colors.secondaryTextColor),
        const SizedBox(width: 8),
        SizedBox(
          width: 74,
          child: Text(
            label,
            style: textStyles.labelStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: textStyles.bodyTextStyle.copyWith(
              color: colors.primaryTextColor,
            ),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: row,
      ),
    );
  }
}

/// Guests tab: real invitation rows grouped by answer.
class _GuestsTab extends StatelessWidget {
  const _GuestsTab({
    required this.controller,
    required this.accent,
    required this.colors,
    required this.textStyles,
    this.onManage,
    this.onRemove,
  });

  final EventGuestController controller;
  final Color accent;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  /// Organiser-only: opens the invite page in edit mode.
  final VoidCallback? onManage;

  /// Organiser-only: removes one guest after confirmation.
  final void Function(EventPerson person)? onRemove;

  @override
  Widget build(BuildContext context) {
    if (controller.isLoading && controller.guests.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 26),
        child: Center(child: LoadingDots(color: accent)),
      );
    }

    if (controller.hasError) {
      return _InlineMessage(
        icon: Icons.error_outline,
        message: controller.error ?? 'Impossible de charger les invités.',
        color: colors.dangerColor,
        colors: colors,
        textStyles: textStyles,
      );
    }

    final organizer = controller.organizer;
    final guests =
        [
          for (final guest in controller.guests)
            if (guest.person.id != organizer?.id) guest,
        ]..sort((a, b) {
          int rank(bool? accepted) => switch (accepted) {
            true => 0,
            null => 1,
            false => 2,
          };
          return rank(a.accepted).compareTo(rank(b.accepted));
        });

    return Column(
      children: [
        if (onManage != null) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey('event-manage-guests'),
              onPressed: controller.isRemoving ? null : onManage,
              style: OutlinedButton.styleFrom(
                foregroundColor: accent,
                side: BorderSide(color: colors.borderColor),
              ),
              icon: const Icon(Icons.group_add_outlined, size: 20),
              label: const Text('Modifier les invités'),
            ),
          ),
          const SizedBox(height: 10),
        ],
        // The organiser is coming, and counted in « présents ».
        if (organizer != null) ...[
          _GuestRow(
            person: organizer,
            label: 'Organisateur',
            color: accent,
            colors: colors,
            textStyles: textStyles,
          ),
          const SizedBox(height: 8),
        ],
        for (final guest in guests) ...[
          _GuestRow(
            person: guest.person,
            label: switch (guest.accepted) {
              true => 'Présent',
              null => 'En attente',
              false => 'Absent',
            },
            color: switch (guest.accepted) {
              true => colors.successColor,
              null => colors.warningColor,
              false => colors.dangerColor,
            },
            colors: colors,
            textStyles: textStyles,
            onRemove: onRemove == null ? null : () => onRemove!(guest.person),
            isRemoving: controller.isRemoving,
          ),
          const SizedBox(height: 8),
        ],
        if (guests.isEmpty)
          _InlineMessage(
            icon: Icons.group_outlined,
            message: 'Les invitations apparaîtront ici.',
            color: colors.secondaryTextColor,
            colors: colors,
            textStyles: textStyles,
          ),
      ],
    );
  }
}

class _GuestRow extends StatelessWidget {
  const _GuestRow({
    required this.person,
    required this.label,
    required this.color,
    required this.colors,
    required this.textStyles,
    this.onRemove,
    this.isRemoving = false,
  });

  final EventPerson person;

  /// Status pill text and colour, e.g. `Présent` in green.
  final String label;
  final Color color;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  /// Organiser-only: removes this guest.
  final VoidCallback? onRemove;
  final bool isRemoving;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.secondarySurfaceColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.borderColor),
      ),
      child: Row(
        children: [
          Avatar(
            name: person.displayName,
            index: person.id.hashCode,
            ringColor: colors.secondarySurfaceColor,
            size: 38,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyles.subTitleStyle.copyWith(
                    color: colors.primaryTextColor,
                    fontSize: 14,
                  ),
                ),
                if (person.username.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    '@${person.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textStyles.labelStyle.copyWith(
                      color: colors.secondaryTextColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: color.withValues(alpha: 0.5)),
            ),
            child: Text(
              label,
              style: textStyles.legendStyle.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (onRemove != null) ...[
            const SizedBox(width: 4),
            IconButton(
              key: ValueKey('guest-remove-${person.id}'),
              tooltip: 'Retirer',
              onPressed: isRemoving ? null : onRemove,
              icon: Icon(
                Icons.person_remove_outlined,
                size: 20,
                color: colors.dangerColor,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Centred empty/error state shared by the guest and placeholder tabs.
class _InlineMessage extends StatelessWidget {
  const _InlineMessage({
    required this.icon,
    required this.message,
    required this.color,
    required this.colors,
    required this.textStyles,
  });

  final IconData icon;
  final String message;
  final Color color;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      decoration: BoxDecoration(
        color: colors.secondarySurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderColor),
      ),
      child: Column(
        children: [
          Icon(icon, size: 28, color: color),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: textStyles.bodyTextStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// Styled placeholder for tabs whose data is not stored yet.
class _EmptyTab extends StatelessWidget {
  const _EmptyTab({
    required this.icon,
    required this.title,
    required this.message,
    required this.colors,
    required this.textStyles,
  });

  final IconData icon;
  final String title;
  final String message;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: colors.secondarySurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderColor),
      ),
      child: Column(
        children: [
          Icon(icon, size: 32, color: colors.accentColor),
          const SizedBox(height: 10),
          Text(
            title,
            style: textStyles.subTitleStyle.copyWith(
              color: colors.primaryTextColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: textStyles.bodyTextStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// Dialog asking the organiser for their event's « À propos » text.
///
/// Pops with the trimmed text (empty clears it), or `null` when cancelled.
class _DescriptionEditor extends StatefulWidget {
  const _DescriptionEditor({required this.initialValue});

  final String initialValue;

  @override
  State<_DescriptionEditor> createState() => _DescriptionEditorState();
}

class _DescriptionEditorState extends State<_DescriptionEditor> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    return AlertDialog(
      backgroundColor: colors.cardColor,
      title: Text(
        'À propos',
        style: textStyles.subTitleStyle.copyWith(
          color: colors.primaryTextColor,
        ),
      ),
      content: SizedBox(
        width: 380,
        child: TextField(
          key: const ValueKey('event-description-field'),
          controller: _text,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          style: textStyles.bodyTextStyle.copyWith(
            color: colors.primaryTextColor,
          ),
          decoration: eventInputDecoration(
            colors,
            'Programme, dress code, ce qu’il faut savoir…',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const ValueKey('event-description-save'),
          onPressed: () => Navigator.pop(context, _text.text.trim()),
          style: FilledButton.styleFrom(backgroundColor: colors.accentColor),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

/// Dialog asking the organiser for their event's new place.
///
/// Pops with the geocoded suggestion picked from the list, so the pin moves
/// with it; free text alone cannot be saved.
class _LocationEditor extends StatefulWidget {
  const _LocationEditor({required this.initialValue});

  final String initialValue;

  @override
  State<_LocationEditor> createState() => _LocationEditorState();
}

class _LocationEditorState extends State<_LocationEditor> {
  AddressSuggestion? _picked;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    return AlertDialog(
      backgroundColor: colors.cardColor,
      title: Text(
        'Modifier le lieu',
        style: textStyles.subTitleStyle.copyWith(
          color: colors.primaryTextColor,
        ),
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AddressField(
              service: context.read<AddressSearch>(),
              initialValue: widget.initialValue,
              colors: colors,
              textStyles: textStyles,
              onChanged: (_) {
                if (_picked != null) setState(() => _picked = null);
              },
              onSuggestionSelected: (suggestion) =>
                  setState(() => _picked = suggestion),
            ),
            const SizedBox(height: 8),
            Text(
              'Choisissez une adresse dans la liste pour déplacer l’épingle.',
              style: textStyles.labelStyle.copyWith(
                color: colors.secondaryTextColor,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const ValueKey('event-location-save'),
          onPressed: _picked == null
              ? null
              : () => Navigator.pop(context, _picked),
          style: FilledButton.styleFrom(backgroundColor: colors.accentColor),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

/// Content scroll controller whose drags move the sheet before the content.
class _SheetScrollController extends ScrollController {
  _SheetScrollController(this._sheet);

  final _EventDetailSheetState _sheet;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _SheetScrollPosition(
    _sheet,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

/// Shares one drag between the sheet and its content.
///
/// Dragging up grows the sheet until it fills the page, then scrolls the
/// content. Dragging down scrolls the content back to its top, then shrinks
/// the sheet. A release after the sheet moved settles the sheet, with the
/// release velocity, instead of flinging the content.
class _SheetScrollPosition extends ScrollPositionWithSingleContext {
  _SheetScrollPosition(
    this._sheet, {
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  final _EventDetailSheetState _sheet;

  /// True once the current drag has moved the sheet.
  bool _movedSheet = false;

  @override
  Drag drag(DragStartDetails details, VoidCallback dragCancelCallback) {
    _sheet._stopSheet();
    _movedSheet = false;
    return super.drag(details, dragCancelCallback);
  }

  @override
  void applyUserOffset(double delta) {
    // [delta] is positive while the finger moves down.
    final grows = delta < 0 && !_sheet._isExpanded;
    final shrinks = delta > 0 && pixels <= minScrollExtent;
    if (!grows && !shrinks) {
      super.applyUserOffset(delta);
      return;
    }
    _movedSheet = true;
    final rest = _sheet._dragSheetBy(delta);
    if (rest != 0) super.applyUserOffset(rest);
  }

  @override
  void goBallistic(double velocity) {
    // Also called after layout changes, e.g. while the sheet animates; only a
    // release that moved the sheet settles it.
    if (!_movedSheet) {
      super.goBallistic(velocity);
      return;
    }
    _movedSheet = false;
    // A scroll velocity is positive while the finger moves up.
    _sheet._settleSheet(-velocity);
    super.goBallistic(0);
  }
}
