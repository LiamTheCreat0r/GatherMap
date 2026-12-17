import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/custom_colors.dart';
import '../../../../core/theme/custom_text_styles.dart';
import '../../../events/domain/event.dart';
import '../../../events/presentation/event_formatters.dart';

/// Lists the events of a map group that never splits — events at the same
/// place, or a few metres apart — and resolves with the one picked, or
/// `null` when the sheet is dismissed.
Future<Event?> showEventClusterSheet(BuildContext context, List<Event> events) {
  return showModalBottomSheet<Event>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => EventClusterSheet(events: events),
  );
}

/// Rounded sheet titled « N événements ici », one row per event (emoji, name,
/// day and time), soonest first. Tapping a row pops it.
class EventClusterSheet extends StatelessWidget {
  EventClusterSheet({super.key, required List<Event> events})
    : events = [...events]
        ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

  /// The group's events, sorted by start.
  final List<Event> events;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<CustomColors>()!;
    final textStyles = Theme.of(context).extension<CustomTextStyles>()!;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.6;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: colors.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: colors.borderColor, width: 1)),
      ),
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 12),
      // The rows' ink splashes paint on the nearest Material, which must sit
      // above the coloured container to show.
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.borderColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  '${events.length} événements ici',
                  style: textStyles.subTitleStyle.copyWith(
                    color: colors.primaryTextColor,
                  ),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: events.length,
                  itemBuilder: (context, index) => _EventRow(
                    event: events[index],
                    colors: colors,
                    textStyles: textStyles,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({
    required this.event,
    required this.colors,
    required this.textStyles,
  });

  final Event event;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: () => Navigator.of(context).pop(event),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.secondarySurfaceColor,
          shape: BoxShape.circle,
          border: Border.all(color: colors.accentColor, width: 2),
        ),
        child: Text(event.emojiIcon, style: const TextStyle(fontSize: 18)),
      ),
      title: Text(
        event.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textStyles.bodyTextStyle.copyWith(
          color: colors.primaryTextColor,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        formatEventShortDate(event.scheduledAt),
        style: textStyles.labelStyle.copyWith(color: colors.secondaryTextColor),
      ),
      trailing: Icon(Icons.chevron_right, color: colors.secondaryTextColor),
    );
  }
}
