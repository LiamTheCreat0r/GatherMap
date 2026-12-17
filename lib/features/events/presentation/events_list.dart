import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/state/base_controller.dart';
import '../../../core/theme/custom_colors.dart';
import '../../../core/theme/custom_text_styles.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/avatar_row.dart';
import '../../../core/widgets/loading_dots.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/section_title.dart';
import '../domain/event.dart';
import 'event_controller.dart';
import 'event_formatters.dart';
import 'event_type_filter.dart';
import 'widgets/event_type_filter_button.dart';

/// French month abbreviations, indexed by `DateTime.month - 1`.
///
/// Hard-coded so the page does not depend on `intl` locale initialisation.
const List<String> _monthsFr = [
  'JANV.',
  'FÉVR.',
  'MARS',
  'AVR.',
  'MAI',
  'JUIN',
  'JUIL.',
  'AOÛT',
  'SEPT.',
  'OCT.',
  'NOV.',
  'DÉC.',
];

/// Names drawn by [_attendeesFor] until the list loads real guests.
const List<String> _placeholderNames = ['Léa', 'Tom', 'Inès', 'Marc', 'Sofia'];

/// Attendee names for an event's avatar row.
///
/// TODO: replace with the event's accepted guests once the list loads them
/// (one batched `event_invitation` + `profiles` query for every loaded event).
/// Until then this returns placeholder names, two to five per event, derived
/// from the id so a row keeps the same avatars across rebuilds.
List<String> _attendeesFor(Event event) {
  final seed = event.id.codeUnits.fold<int>(0, (sum, unit) => sum + unit);
  return _placeholderNames.take(2 + seed % 4).toList();
}

/// Events tab: an orange header over a scrollable, sectioned list of the
/// upcoming and past events the user can see.
///
/// The list comes from the shared [EventController], loaded once when the tab
/// is first built and again on pull-to-refresh. All colours and text styles
/// come from the [CustomColors] and [CustomTextStyles] theme extensions, so
/// light and dark mode are handled by the active theme with no branching here.
class EventsList extends StatefulWidget {
  const EventsList({super.key, this.onEventTap});

  /// Called with the event whose row was tapped. The navigation shell uses it
  /// to open the event on the Map tab; rows are inert when it is `null`.
  final ValueChanged<Event>? onEventTap;

  @override
  State<EventsList> createState() => _EventsListState();
}

class _EventsListState extends State<EventsList> {
  @override
  void initState() {
    super.initState();
    // Deferred a frame: the controller notifies synchronously when the query
    // starts, which must not happen during this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
    });
  }

  Future<void> _load() => context.read<EventController>().fetch();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<CustomColors>()!;
    final textStyles = Theme.of(context).extension<CustomTextStyles>()!;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: Column(
        children: [
          const PageHeader(
            title: 'Événements',
            showLogo: true,
            trailing: EventTypeFilterButton(),
          ),
          Expanded(
            child: _EventsBody(
              onRefresh: _load,
              onEventTap: widget.onEventTap,
              colors: colors,
              textStyles: textStyles,
            ),
          ),
        ],
      ),
    );
  }
}

/// Everything under the header: loader, error, empty state or the sections.
class _EventsBody extends StatelessWidget {
  const _EventsBody({
    required this.onRefresh,
    required this.onEventTap,
    required this.colors,
    required this.textStyles,
  });

  final Future<void> Function() onRefresh;
  final ValueChanged<Event>? onEventTap;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<EventController>();
    final filter = context.watch<EventTypeFilter?>();
    final split = controller.upcomingAndPast();
    final upcoming = filter?.apply(split.upcoming) ?? split.upcoming;
    final past = filter?.apply(split.past) ?? split.past;
    final hasEvents = upcoming.isNotEmpty || past.isNotEmpty;
    // Events exist, but none of the picked types.
    final allFilteredOut =
        !hasEvents && (split.upcoming.isNotEmpty || split.past.isNotEmpty);

    if (!hasEvents && !allFilteredOut) {
      switch (controller.status) {
        case ControllerStatus.idle:
        case ControllerStatus.loading:
          return Center(child: LoadingDots(color: colors.accentColor));
        case ControllerStatus.error:
          return _ErrorState(
            message: controller.error,
            onRetry: onRefresh,
            colors: colors,
            textStyles: textStyles,
          );
        case ControllerStatus.ready:
          break;
      }
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: colors.accentColor,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          // A failed refresh keeps the rows already on screen; say so above
          // them instead of swapping the list for the error state.
          if (hasEvents && controller.hasError) ...[
            AppErrorText(message: controller.error),
            const SizedBox(height: 12),
          ],
          if (allFilteredOut)
            _FilteredOutState(
              onClear: filter!.clear,
              colors: colors,
              textStyles: textStyles,
            )
          else if (!hasEvents)
            _EmptyState(colors: colors, textStyles: textStyles),
          if (upcoming.isNotEmpty) ...[
            SectionTitle(
              label: 'À VENIR',
              textStyles: textStyles,
              colors: colors,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < upcoming.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _EventRow(
                event: upcoming[i],
                upcoming: true,
                onTap: onEventTap,
                colors: colors,
                textStyles: textStyles,
              ),
            ],
          ],
          if (upcoming.isNotEmpty && past.isNotEmpty)
            const SizedBox(height: 20),
          if (past.isNotEmpty) ...[
            SectionTitle(
              label: 'PASSÉS',
              textStyles: textStyles,
              colors: colors,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < past.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _EventRow(
                event: past[i],
                upcoming: false,
                onTap: onEventTap,
                colors: colors,
                textStyles: textStyles,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Shown when the first load failed and there is nothing to display.
class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.message,
    required this.onRetry,
    required this.colors,
    required this.textStyles,
  });

  final String? message;
  final Future<void> Function() onRetry;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Impossible de charger les événements',
              textAlign: TextAlign.center,
              style: textStyles.subTitleStyle.copyWith(
                color: colors.primaryTextColor,
              ),
            ),
            AppErrorText(message: message),
            const SizedBox(height: 20),
            AppSecondaryButton(label: 'Réessayer', onPressed: onRetry),
          ],
        ),
      ),
    );
  }
}

/// Shown when the load succeeded but returned no events.
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.colors, required this.textStyles});

  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: [
          Icon(
            Icons.event_outlined,
            size: 40,
            color: colors.secondaryTextColor,
          ),
          const SizedBox(height: 12),
          Text(
            'Aucun événement',
            textAlign: TextAlign.center,
            style: textStyles.subTitleStyle.copyWith(
              color: colors.primaryTextColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Les événements de tes cercles apparaîtront ici.',
            textAlign: TextAlign.center,
            style: textStyles.labelStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown when events exist but the type filter hides them all.
class _FilteredOutState extends StatelessWidget {
  const _FilteredOutState({
    required this.onClear,
    required this.colors,
    required this.textStyles,
  });

  final VoidCallback onClear;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: [
          Icon(
            Icons.filter_alt_off_outlined,
            size: 40,
            color: colors.secondaryTextColor,
          ),
          const SizedBox(height: 12),
          Text(
            'Aucun événement de ce type',
            textAlign: TextAlign.center,
            style: textStyles.subTitleStyle.copyWith(
              color: colors.primaryTextColor,
            ),
          ),
          const SizedBox(height: 16),
          AppSecondaryButton(label: 'Tout afficher', onPressed: onClear),
        ],
      ),
    );
  }
}

/// One full-width clickable event row: a fixed-width date block plus a flexible
/// information card.
class _EventRow extends StatelessWidget {
  const _EventRow({
    required this.event,
    required this.upcoming,
    required this.onTap,
    required this.colors,
    required this.textStyles,
  });

  final Event event;

  /// Which section the row sits in; decided once by the split so the row's
  /// styling always matches its section.
  final bool upcoming;
  final ValueChanged<Event>? onTap;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    final onTap = this.onTap;
    return InkWell(
      onTap: onTap == null ? null : () => onTap(event),
      borderRadius: BorderRadius.circular(12),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DateBlock(
              date: event.scheduledAt.toLocal(),
              upcoming: upcoming,
              colors: colors,
              textStyles: textStyles,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _InfoCard(
                event: event,
                upcoming: upcoming,
                colors: colors,
                textStyles: textStyles,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fixed 48px-wide rounded date block. Upcoming events are solid orange with
/// white text; past events use the muted secondary surface.
class _DateBlock extends StatelessWidget {
  const _DateBlock({
    required this.date,
    required this.upcoming,
    required this.colors,
    required this.textStyles,
  });

  /// Local date of the event; only its month and day are shown.
  final DateTime date;
  final bool upcoming;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    final background = upcoming
        ? colors.accentColor
        : colors.secondarySurfaceColor;
    final foreground = upcoming ? Colors.white : colors.secondaryTextColor;

    return Container(
      width: 48,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            _monthsFr[date.month - 1],
            textAlign: TextAlign.center,
            style: textStyles.legendStyle.copyWith(color: foreground),
          ),
          const SizedBox(height: 2),
          Text(
            '${date.day}',
            textAlign: TextAlign.center,
            style: textStyles.mainTitleStyle.copyWith(color: foreground),
          ),
        ],
      ),
    );
  }
}

/// Flexible rounded information card: emoji and title, meta line and attendee
/// avatars, with a trailing chevron (upcoming) or photo indicator (past).
class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.event,
    required this.upcoming,
    required this.colors,
    required this.textStyles,
  });

  final Event event;
  final bool upcoming;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    final attendees = _attendeesFor(event);
    final title = event.emojiIcon.isEmpty
        ? event.name
        : '${event.emojiIcon} ${event.name}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.borderColor, width: 1),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyles.subTitleStyle.copyWith(
                    color: colors.primaryTextColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${formatEventTime(event.scheduledAt)} · ${event.location}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyles.labelStyle.copyWith(
                    color: colors.secondaryTextColor,
                  ),
                ),
                if (attendees.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  AvatarRow(names: attendees, ringColor: colors.cardColor),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          upcoming
              ? Icon(Icons.chevron_right, size: 22, color: colors.accentColor)
              // No photo data yet, so past events show the bare indicator.
              : Icon(
                  Icons.photo_outlined,
                  size: 16,
                  color: colors.secondaryTextColor,
                ),
        ],
      ),
    );
  }
}
