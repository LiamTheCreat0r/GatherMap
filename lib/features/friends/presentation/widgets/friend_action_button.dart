import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';
import '../../domain/friendship.dart';

/// The one action next to a search result, chosen by [relation]:
/// "Ajouter", "Demandé" (tap cancels), "Accepter", "Débloquer", or a static
/// "Amis".
class FriendActionButton extends StatelessWidget {
  const FriendActionButton({
    super.key,
    required this.relation,
    required this.onAdd,
    required this.onCancel,
    required this.onAccept,
    required this.onUnblock,
    this.busy = false,
  });

  final FriendRelation relation;
  final VoidCallback onAdd;
  final VoidCallback onCancel;
  final VoidCallback onAccept;
  final VoidCallback onUnblock;

  /// Disables the button while its request is in flight.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return switch (relation) {
      FriendRelation.none => CompactFilledButton(
        label: 'Ajouter',
        icon: Icons.person_add_alt_1,
        onPressed: busy ? null : onAdd,
      ),
      FriendRelation.requestSent => Tooltip(
        message: 'Annuler la demande',
        child: CompactOutlinedButton(
          label: 'Demandé',
          icon: Icons.schedule,
          onPressed: busy ? null : onCancel,
        ),
      ),
      FriendRelation.requestReceived => CompactFilledButton(
        label: 'Accepter',
        icon: Icons.check,
        onPressed: busy ? null : onAccept,
      ),
      FriendRelation.friends => const _FriendsBadge(),
      FriendRelation.blocked => CompactOutlinedButton(
        label: 'Débloquer',
        icon: Icons.block,
        onPressed: busy ? null : onUnblock,
      ),
    };
  }
}

/// Small accent-filled action sized for a list row.
class CompactFilledButton extends StatelessWidget {
  const CompactFilledButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: colors.accentColor,
        foregroundColor: Colors.white,
        disabledBackgroundColor: colors.accentColor.withValues(alpha: 0.5),
        disabledForegroundColor: Colors.white70,
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: context.textStyles.actionStyle,
      ),
    );
  }
}

/// Small outlined action sized for a list row.
class CompactOutlinedButton extends StatelessWidget {
  const CompactOutlinedButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.secondaryTextColor,
        side: BorderSide(color: colors.borderColor),
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: context.textStyles.actionStyle,
      ),
    );
  }
}

class _FriendsBadge extends StatelessWidget {
  const _FriendsBadge();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.check_circle, size: 18, color: colors.successColor),
        const SizedBox(width: 6),
        Text(
          'Amis',
          style: context.textStyles.actionStyle.copyWith(
            color: colors.successColor,
          ),
        ),
      ],
    );
  }
}
