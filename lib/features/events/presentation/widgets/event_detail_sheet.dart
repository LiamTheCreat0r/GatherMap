import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/theme/custom_colors.dart';
import '../../../../core/theme/custom_text_styles.dart';
import '../../../../core/widgets/avatar_row.dart';
import '../../../../core/widgets/loading_dots.dart';
import '../../domain/event.dart';
import '../../domain/event_guest.dart';
import '../event_formatters.dart';
import '../event_guest_controller.dart';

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
/// compact (title, date and the RSVP buttons, which show the answer counts);
/// dragging its handle expands it to fill the page body, while the detail
/// content scrolls on its own without resizing the sheet.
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

  /// Scrolls only the panel content; it never resizes the sheet.
  final ScrollController _contentController = ScrollController();

  _DetailTab _activeTab = _DetailTab.overview;

  /// Guards against closing more than once after a downward drag.
  bool _isDismissing = false;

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
    // Deferred so the controller's loading notification lands after this build
    // rather than during it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<EventGuestController>().loadFor(widget.event);
    });
  }

  @override
  void dispose() {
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

  /// Resizes the sheet while the drag handle is being dragged.
  ///
  /// Content scrolling does not touch the sheet: only this handle calls into
  /// the animation controller.
  void _onHandleDragUpdate(DragUpdateDetails details, double availableHeight) {
    if (availableHeight <= 0) return;
    final next = _sheetAnimation.value - details.delta.dy / availableHeight;
    _sheetAnimation.value = next.clamp(_minSize, _expandedSize);
  }

  /// Settles the sheet once the handle or header is released.
  ///
  /// A flick moves to the next snap size in its direction, like the Google
  /// Maps place sheet, so the sheet can be thrown open without dragging it
  /// past halfway. A slow release snaps to the nearest size instead.
  ///
  /// The sheet then springs to that size starting at the finger's release
  /// speed, so a throw keeps its momentum instead of restarting from rest.
  void _onHandleDragEnd(DragEndDetails details, double availableHeight) {
    if (_isDismissing) return;

    final velocity = details.velocity.pixelsPerSecond.dy;
    final target = _releaseTarget(_sheetAnimation.value, velocity);
    if (target == null) {
      _dismiss();
      return;
    }

    // Downward pixels per second → sheet-size fractions per second, growing
    // upward like the size does.
    final sizeVelocity = availableHeight > 0
        ? -velocity / availableHeight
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
    final event = widget.event;
    final accent = eventColorFromHex(event.color, colors.accentColor);
    final isUpcoming = eventIsUpcoming(event.scheduledAt);
    final isOrganizer =
        widget.currentUserId != null && widget.currentUserId == event.ownerId;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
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
                      // Only this handle resizes the sheet. The list below
                      // scrolls independently, so reading the details never
                      // drags the whole window up or down.
                      GestureDetector(
                        key: const ValueKey('event-detail-handle'),
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragStart: (_) => _sheetAnimation.stop(),
                        onVerticalDragUpdate: (details) =>
                            _onHandleDragUpdate(details, availableHeight),
                        onVerticalDragEnd: (details) =>
                            _onHandleDragEnd(details, availableHeight),
                        child: const SizedBox(
                          width: double.infinity,
                          child: _DragHandle(),
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          key: const ValueKey('event-detail-scroll'),
                          controller: _contentController,
                          padding: EdgeInsets.zero,
                          children: [
                            // The whole header area above the tab menu is a
                            // drag surface: title, date, organiser and RSVP
                            // counts all move the sheet rather than scrolling.
                            GestureDetector(
                              key: const ValueKey('event-detail-header'),
                              behavior: HitTestBehavior.opaque,
                              onVerticalDragStart: (_) =>
                                  _sheetAnimation.stop(),
                              onVerticalDragUpdate: (details) =>
                                  _onHandleDragUpdate(details, availableHeight),
                              onVerticalDragEnd: (details) =>
                                  _onHandleDragEnd(details, availableHeight),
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
                                    // The organiser is always coming, so
                                    // they have nothing to answer.
                                    onAttend: isOrganizer ? null : () {},
                                    onDecline: isOrganizer ? null : () {},
                                  ),
                                ],
                              ),
                            ),
                            _TabStrip(
                              active: _activeTab,
                              accent: accent,
                              onSelected: _selectTab,
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                              child: _buildTab(
                                guestController,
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

  Widget _buildTab(
    EventGuestController controller, {
    required Color accent,
    required CustomColors colors,
    required CustomTextStyles textStyles,
  }) {
    return switch (_activeTab) {
      _DetailTab.overview => _OverviewTab(
        event: widget.event,
        accent: accent,
        colors: colors,
        textStyles: textStyles,
      ),
      _DetailTab.guests => _GuestsTab(
        controller: controller,
        accent: accent,
        colors: colors,
        textStyles: textStyles,
      ),
      _DetailTab.chat => _EmptyTab(
        icon: Icons.chat_bubble_outline,
        title: 'Aucun message',
        message: 'Le chat de l’événement sera disponible ici.',
        colors: colors,
        textStyles: textStyles,
      ),
      _DetailTab.bring => _EmptyTab(
        icon: Icons.shopping_bag_outlined,
        title: 'Aucune liste',
        message: 'Les objets à apporter ne sont pas encore disponibles.',
        colors: colors,
        textStyles: textStyles,
      ),
      _DetailTab.photos => _EmptyTab(
        icon: Icons.photo_camera_outlined,
        title: 'Aucune photo',
        message: 'Les photos partagées apparaîtront ici.',
        colors: colors,
        textStyles: textStyles,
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
/// Tapping one is how the signed-in user answers; a `null` callback (the
/// organiser's view) leaves the counts showing but not tappable. The
/// callbacks are no-ops for now: the RSVP write is not wired yet.
class _RsvpButtons extends StatelessWidget {
  const _RsvpButtons({
    required this.attending,
    required this.declined,
    required this.onAttend,
    required this.onDecline,
  });

  final int attending;
  final int declined;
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
    required this.onTap,
  });

  final IconData icon;
  final int count;
  final String label;
  final Color color;

  /// `null` shows the count without the button look.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textStyles = context.textStyles;
    final enabled = onTap != null;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(999),
      side: BorderSide(
        color: enabled ? color : color.withValues(alpha: 0.45),
        width: enabled ? 1.5 : 1,
      ),
    );

    return Semantics(
      button: enabled,
      child: Material(
        color: color.withValues(alpha: enabled ? 0.16 : 0.08),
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
  });

  final _DetailTab active;
  final Color accent;
  final ValueChanged<_DetailTab> onSelected;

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
                            tab.label,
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
  });

  final Event event;
  final Color accent;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    final createdAt = event.createdAt;
    final hasCreatedAt = createdAt != null && createdAt.year > 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _HeroCard(event: event, accent: accent, colors: colors),
        const SizedBox(height: 14),
        _SectionCard(
          label: 'À PROPOS',
          colors: colors,
          textStyles: textStyles,
          child: Text(
            'Aucune description pour cet événement.',
            style: textStyles.bodyTextStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          label: 'LIEU',
          colors: colors,
          textStyles: textStyles,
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
                icon: Icons.schedule_outlined,
                label: 'Quand',
                value: formatEventLongDate(event.scheduledAt),
                colors: colors,
                textStyles: textStyles,
              ),
              const SizedBox(height: 10),
              _DetailRow(
                icon: event.isPublic ? Icons.public : Icons.lock_outline,
                label: 'Visibilité',
                value: event.isPublic ? 'Public' : 'Privé',
                colors: colors,
                textStyles: textStyles,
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

/// Colour-tinted banner that stands in for a hero photo until events carry one.
class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.event,
    required this.accent,
    required this.colors,
  });

  final Event event;
  final Color accent;
  final CustomColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 148,
      width: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.borderColor),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.55),
            colors.secondarySurfaceColor,
          ],
        ),
      ),
      child: Text(
        event.emojiIcon.isEmpty ? '📅' : event.emojiIcon,
        style: const TextStyle(fontSize: 56, height: 1.2),
      ),
    );
  }
}

/// Rounded card with a small uppercase label above its content.
class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.label,
    required this.child,
    required this.colors,
    required this.textStyles,
  });

  final String label;
  final Widget child;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.secondarySurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textStyles.legendStyle.copyWith(
              color: colors.secondaryTextColor,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.colors,
    required this.textStyles,
  });

  final IconData icon;
  final String label;
  final String value;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    return Row(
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
      ],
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
  });

  final EventGuestController controller;
  final Color accent;
  final CustomColors colors;
  final CustomTextStyles textStyles;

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
  });

  final EventPerson person;

  /// Status pill text and colour, e.g. `Présent` in green.
  final String label;
  final Color color;
  final CustomColors colors;
  final CustomTextStyles textStyles;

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
