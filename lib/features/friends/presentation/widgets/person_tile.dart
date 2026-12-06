import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/avatar_row.dart';
import '../../domain/person.dart';

/// A person in a list: initials avatar, name, "@pseudo · Ville", and an
/// action on the right.
class PersonTile extends StatelessWidget {
  const PersonTile({super.key, required this.person, required this.trailing});

  final Person person;

  /// The action offered for this person, e.g. the friend button.
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final subtitle = person.subtitle;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            // Stable per person (unlike String.hashCode, which Dart does not
            // promise across runs), from the same palette as event avatars.
            backgroundColor:
                avatarPalette[person.id.codeUnits.fold(0, (a, b) => a + b) %
                    avatarPalette.length],
            child: Text(
              person.initials,
              style: textStyles.actionStyle.copyWith(color: Colors.white),
            ),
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
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textStyles.bodyTextStyle.copyWith(
                      color: colors.secondaryTextColor,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          trailing,
        ],
      ),
    );
  }
}
