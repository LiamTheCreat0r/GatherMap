import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/avatar_row.dart';
import '../../domain/circle.dart';

/// A friend with a tick box; the whole row toggles it.
class SelectablePersonTile extends StatelessWidget {
  const SelectablePersonTile({
    super.key,
    required this.person,
    required this.selected,
    required this.onTap,
  });

  final CirclePerson person;
  final bool selected;

  /// `null` disables the row.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.cardColor,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? colors.accentColor : colors.borderColor,
              ),
            ),
            child: Row(
              children: [
                Avatar(
                  name: person.displayName,
                  index: person.id.hashCode.abs(),
                  ringColor: colors.cardColor,
                  size: 36,
                ),
                const SizedBox(width: 12),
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
                          fontSize: 15,
                        ),
                      ),
                      if (person.username.isNotEmpty)
                        Text(
                          '@${person.username}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textStyles.labelStyle.copyWith(
                            color: colors.secondaryTextColor,
                          ),
                        ),
                    ],
                  ),
                ),
                Checkbox(
                  value: selected,
                  onChanged: onTap == null ? null : (_) => onTap!(),
                  activeColor: colors.accentColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
