import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/custom_colors.dart';
import '../../../../core/theme/custom_text_styles.dart';
import '../../../events/domain/event.dart';
import '../../../events/presentation/event_formatters.dart';

/// Lists [events], a group of pins that zooming cannot split (they share a
/// place), and resolves with the one picked, or `null` when the sheet is
/// dismissed.
Future<Event?> showEventClusterSheet(BuildContext context, List<Event> events) {
  return showModalBottomSheet<Event>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => EventClusterSheet(events: events),
  );
}

/// Rounded bottom sheet titled « N événements ici », one row per event
/// (emoji, name, date). Tapping a row pops the sheet with that event.
class EventClusterSheet extends StatelessWidget {
  const EventClusterSheet({super.key, required this.events});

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
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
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
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                '${events.length} événements ici',
                style: textStyles.subTitleStyle.copyWith(
                  color: colors.primaryTextColor,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              // The rows' ink needs a Material above them; the decorated
              // container would hide it.
              child: Material(
                type: MaterialType.transparency,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final event in events)
                      _EventRow(
                        event: event,
                        colors: colors,
                        textStyles: textStyles,
                      ),
                  ],
                ),
              ),
            ),
          ],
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
        style: textStyles.legendStyle.copyWith(
          color: colors.secondaryTextColor,
        ),
      ),
      trailing: Icon(Icons.chevron_right, color: colors.secondaryTextColor),
    );
  }
}
