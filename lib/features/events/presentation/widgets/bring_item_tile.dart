import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/avatar_row.dart';
import '../../domain/bring_item.dart';

/// One bring-list item: "committed / target note", covered or still-needed
/// badge, and who brings how much.
///
/// [onCommit] and [onEdit] are only offered when the viewer may use them; a
/// null callback hides the control.
class BringItemTile extends StatelessWidget {
  const BringItemTile({
    super.key,
    required this.item,
    this.viewerId,
    this.onCommit,
    this.onEdit,
  });

  final BringItem item;
  final String? viewerId;
  final VoidCallback? onCommit;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final covered = item.isCovered;
    final badgeColor = covered ? colors.successColor : colors.warningColor;
    final mine = item.commitmentOf(viewerId);
    final note = item.note;

    return Material(
      color: colors.secondarySurfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('bring-item-${item.id}'),
        onTap: onCommit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textStyles.subTitleStyle.copyWith(
                            color: colors.primaryTextColor,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${item.committed} / ${item.quantity}'
                          '${note == null ? '' : ' $note'}',
                          style: textStyles.labelStyle.copyWith(
                            color: colors.secondaryTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _Badge(
                    label: covered ? 'Couvert' : 'Manque ${item.remaining}',
                    color: badgeColor,
                  ),
                  if (onEdit != null)
                    IconButton(
                      key: ValueKey('bring-edit-${item.id}'),
                      tooltip: 'Modifier',
                      onPressed: onEdit,
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 20,
                        color: colors.secondaryTextColor,
                      ),
                    )
                  else
                    const SizedBox(width: 6),
                ],
              ),
              if (item.commitments.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final commitment in item.commitments)
                      _Contributor(
                        commitment: commitment,
                        isViewer: commitment.userId == viewerId,
                      ),
                  ],
                ),
              ],
              if (onCommit != null) ...[
                const SizedBox(height: 6),
                Text(
                  mine == null
                      ? 'Toucher pour en ramener'
                      : 'Toucher pour modifier',
                  style: textStyles.legendStyle.copyWith(
                    color: colors.accentColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: context.textStyles.legendStyle.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _Contributor extends StatelessWidget {
  const _Contributor({required this.commitment, required this.isViewer});

  final BringCommitment commitment;
  final bool isViewer;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final name = isViewer ? 'Toi' : commitment.person.displayName;

    return Container(
      padding: const EdgeInsets.fromLTRB(3, 3, 10, 3),
      decoration: BoxDecoration(
        color: colors.cardColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isViewer ? colors.accentColor : colors.borderColor,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Avatar(
            name: commitment.person.displayName,
            index: commitment.userId.hashCode,
            ringColor: colors.cardColor,
            size: 22,
          ),
          const SizedBox(width: 6),
          Text(
            '$name ×${commitment.quantity}',
            style: context.textStyles.labelStyle.copyWith(
              color: colors.primaryTextColor,
            ),
          ),
        ],
      ),
    );
  }
}
