import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_themes.dart';
import '../../domain/friendship.dart';
import '../../domain/person.dart';
import '../friend_controller.dart';

enum _PersonAction { unfriend, block }

/// The "⋮" next to a person: « Retirer des amis » for a friend, and
/// « Bloquer ». Both ask for confirmation first, then go through
/// [FriendController].
class PersonMenuButton extends StatelessWidget {
  const PersonMenuButton({super.key, required this.person});

  final Person person;

  Future<void> _run(BuildContext context, _PersonAction action) async {
    final friends = context.read<FriendController>();
    final name = person.displayName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => switch (action) {
        _PersonAction.unfriend => _ConfirmDialog(
          title: 'Retirer $name de vos amis ?',
          body:
              'Votre conversation privée sera supprimée. Vous pourrez lui '
              'renvoyer une demande plus tard.',
          confirmLabel: 'Retirer',
        ),
        _PersonAction.block => _ConfirmDialog(
          title: 'Bloquer $name ?',
          body:
              'Vous ne serez plus amis, votre conversation privée sera '
              'supprimée et cette personne ne pourra plus vous envoyer de '
              'demande. Vous pourrez la débloquer depuis votre compte.',
          confirmLabel: 'Bloquer',
        ),
      },
    );
    if (confirmed != true) return;

    switch (action) {
      case _PersonAction.unfriend:
        final friendship = friends.friendshipWith(person.id);
        if (friendship != null) await friends.remove(friendship);
      case _PersonAction.block:
        await friends.block(person);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final friends = context.watch<FriendController>();
    final isFriend = friends.relationTo(person.id) == FriendRelation.friends;

    return PopupMenuButton<_PersonAction>(
      key: ValueKey('person-menu-${person.id}'),
      tooltip: 'Plus d’options',
      enabled: !friends.isBusy(person.id),
      icon: Icon(Icons.more_vert, color: colors.secondaryTextColor),
      onSelected: (action) => _run(context, action),
      itemBuilder: (_) => [
        if (isFriend)
          const PopupMenuItem(
            value: _PersonAction.unfriend,
            child: ListTile(
              leading: Icon(Icons.person_remove_outlined),
              title: Text('Retirer des amis'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        PopupMenuItem(
          value: _PersonAction.block,
          child: ListTile(
            leading: Icon(Icons.block, color: colors.dangerColor),
            title: Text('Bloquer', style: TextStyle(color: colors.dangerColor)),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }
}

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    required this.title,
    required this.body,
    required this.confirmLabel,
  });

  final String title;
  final String body;
  final String confirmLabel;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Annuler'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: TextButton.styleFrom(
            foregroundColor: context.colors.dangerColor,
          ),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}
