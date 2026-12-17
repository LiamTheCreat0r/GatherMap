import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/custom_colors.dart';
import '../../../../core/theme/custom_text_styles.dart';
import '../../domain/event_category.dart';
import '../event_type_filter.dart';

/// White filter icon for a [PageHeader]'s trailing slot, on the map and the
/// Events tab. Opens [EventTypeFilterSheet]; a badge counts the picked types.
///
/// Renders nothing when no [EventTypeFilter] is provided above it.
class EventTypeFilterButton extends StatelessWidget {
  const EventTypeFilterButton({super.key});

  @override
  Widget build(BuildContext context) {
    final filter = context.watch<EventTypeFilter?>();
    if (filter == null) return const SizedBox.shrink();
    final colors = Theme.of(context).extension<CustomColors>()!;
    final count = filter.selected.length;

    return IconButton(
      tooltip: 'Filtrer par type',
      onPressed: () => showEventTypeFilterSheet(context, filter),
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        backgroundColor: Colors.white,
        textColor: colors.accentColor,
        child: Icon(
          filter.isActive ? Icons.filter_alt : Icons.filter_alt_outlined,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// Opens the type picker over [context]. Changes apply at once.
Future<void> showEventTypeFilterSheet(
  BuildContext context,
  EventTypeFilter filter,
) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (_) => EventTypeFilterSheet(filter: filter),
  );
}

/// Rounded bottom sheet listing every [EventCategory] as a toggle chip, plus
/// « Tout afficher » to clear the filter.
class EventTypeFilterSheet extends StatelessWidget {
  const EventTypeFilterSheet({super.key, required this.filter});

  final EventTypeFilter filter;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<CustomColors>()!;
    final textStyles = Theme.of(context).extension<CustomTextStyles>()!;

    return Container(
      decoration: BoxDecoration(
        color: colors.cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: colors.borderColor, width: 1)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: filter,
          builder: (context, _) => Column(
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Filtrer par type',
                      style: textStyles.subTitleStyle.copyWith(
                        color: colors.primaryTextColor,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: filter.isActive ? filter.clear : null,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.accentColor,
                    ),
                    child: const Text('Tout afficher'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final category in EventCategory.values)
                    FilterChip(
                      label: Text('${category.emoji} ${category.label}'),
                      selected: filter.isSelected(category),
                      onSelected: (_) => filter.toggle(category),
                      showCheckmark: false,
                      backgroundColor: colors.secondarySurfaceColor,
                      selectedColor: colors.accentColor,
                      labelStyle: textStyles.labelStyle.copyWith(
                        color: filter.isSelected(category)
                            ? Colors.white
                            : colors.primaryTextColor,
                      ),
                      side: BorderSide(
                        color: filter.isSelected(category)
                            ? colors.accentColor
                            : colors.borderColor,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
