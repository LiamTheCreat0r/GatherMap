import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/avatar_row.dart';
import '../../../core/widgets/loading_dots.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/section_title.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/circle.dart';
import '../domain/circle_repository.dart';
import 'circle_info_controller.dart';
import 'widgets/selectable_person_tile.dart';

/// A circle's name and members, opened from its conversation's header.
///
/// The owner renames it, adds friends, removes members and deletes it; a
/// member can leave. Pops `true` once the circle is gone for the user (left
/// or deleted), so the conversation under it closes too.
class CircleInfoPage extends StatefulWidget {
  const CircleInfoPage({super.key, required this.circleId});

  final String circleId;

  @override
  State<CircleInfoPage> createState() => _CircleInfoPageState();
}

class _CircleInfoPageState extends State<CircleInfoPage> {
  CircleInfoController? _controller;

  @override
  void initState() {
    super.initState();
    final viewerId = context.read<AuthController>().userId;
    if (viewerId == null) return;
    _controller = CircleInfoController(
      context.read<CircleRepository>(),
      circleId: widget.circleId,
      viewerId: viewerId,
    )..load();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _rename(CircleInfoController controller) async {
    final current = controller.details?.name ?? '';
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initialValue: current),
    );
    if (name == null || name.trim() == current.trim()) return;
    await controller.rename(name);
  }

  Future<void> _addFriends(CircleInfoController controller) async {
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.mainBackgroundColor,
      builder: (_) => _AddFriendsSheet(friends: controller.addableFriends),
    );
    if (picked == null || picked.isEmpty) return;
    await controller.addMembers(picked);
  }

  Future<void> _remove(
    CircleInfoController controller,
    CirclePerson member,
  ) async {
    final confirmed = await _confirm(
      title: 'Retirer ${member.displayName} ?',
      message:
          'Cette personne ne verra plus la conversation ni les événements '
          'partagés avec le cercle.',
      action: 'Retirer',
    );
    if (confirmed) await controller.removeMember(member.id);
  }

  Future<void> _leave(CircleInfoController controller) async {
    final confirmed = await _confirm(
      title: 'Quitter le cercle ?',
      message:
          'Vous ne verrez plus sa conversation ni les événements partagés '
          'avec lui.',
      action: 'Quitter',
    );
    if (!confirmed) return;
    if (await controller.leave() && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _delete(CircleInfoController controller) async {
    final confirmed = await _confirm(
      title: 'Supprimer le cercle ?',
      message:
          'La conversation et ses messages seront supprimés pour tout le '
          'monde. Cette action est définitive.',
      action: 'Supprimer',
    );
    if (!confirmed) return;
    if (await controller.delete() && mounted) Navigator.of(context).pop(true);
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            key: const ValueKey('circle-confirm'),
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: context.colors.dangerColor,
            ),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final controller = _controller;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: controller == null
          ? const SizedBox.shrink()
          : ListenableBuilder(
              listenable: controller,
              builder: (context, _) => Column(
                children: [
                  PageHeader(
                    title:
                        controller.details?.displayNameFor(
                          controller.viewerId,
                        ) ??
                        'Cercle',
                    leading: IconButton(
                      key: const ValueKey('circle-info-back'),
                      tooltip: 'Retour',
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                  Expanded(child: _body(controller)),
                ],
              ),
            ),
    );
  }

  Widget _body(CircleInfoController controller) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final details = controller.details;

    if (details == null) {
      if (!controller.hasLoaded && controller.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppErrorText(message: controller.error),
              TextButton(
                onPressed: controller.load,
                child: const Text('Réessayer'),
              ),
            ],
          ),
        );
      }
      if (controller.hasLoaded) {
        return Center(
          child: Text(
            'Ce cercle n’existe plus.',
            style: textStyles.bodyTextStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
        );
      }
      return Center(child: LoadingDots(color: colors.accentColor));
    }

    final isOwner = controller.isOwner;
    final busy = controller.isBusy;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        if (controller.actionError != null) ...[
          AppErrorText(message: controller.actionError),
          const SizedBox(height: 12),
        ],
        SectionTitle(label: 'NOM', textStyles: textStyles, colors: colors),
        const SizedBox(height: 8),
        Material(
          color: colors.cardColor,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            key: const ValueKey('circle-rename'),
            borderRadius: BorderRadius.circular(14),
            onTap: isOwner && !busy ? () => _rename(controller) : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.borderColor),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      details.name.trim().isEmpty
                          ? 'Sans nom'
                          : details.name.trim(),
                      style: textStyles.subTitleStyle.copyWith(
                        color: colors.primaryTextColor,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  if (isOwner)
                    Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: colors.secondaryTextColor,
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        SectionTitle(
          label: 'MEMBRES (${details.members.length})',
          textStyles: textStyles,
          colors: colors,
        ),
        const SizedBox(height: 8),
        if (isOwner) ...[
          AppSecondaryButton(
            key: const ValueKey('circle-add-friends'),
            label: 'Ajouter des amis',
            leading: Icon(Icons.person_add_alt_1, color: colors.accentColor),
            onPressed: busy || controller.addableFriends.isEmpty
                ? null
                : () => _addFriends(controller),
          ),
          if (controller.addableFriends.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Tous vos amis sont déjà dans ce cercle.',
                style: textStyles.labelStyle.copyWith(
                  color: colors.secondaryTextColor,
                ),
              ),
            ),
          const SizedBox(height: 12),
        ],
        for (final member in details.members)
          _MemberRow(
            key: ValueKey('circle-member-${member.id}'),
            member: member,
            isCircleOwner: member.id == details.ownerId,
            isViewer: member.id == controller.viewerId,
            onRemove: isOwner && member.id != details.ownerId && !busy
                ? () => _remove(controller, member)
                : null,
          ),
        const SizedBox(height: 24),
        if (isOwner)
          _DangerButton(
            key: const ValueKey('circle-delete'),
            label: 'Supprimer le cercle',
            icon: Icons.delete_outline,
            onPressed: busy ? null : () => _delete(controller),
          )
        else
          _DangerButton(
            key: const ValueKey('circle-leave'),
            label: 'Quitter le cercle',
            icon: Icons.logout,
            onPressed: busy ? null : () => _leave(controller),
          ),
      ],
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    super.key,
    required this.member,
    required this.isCircleOwner,
    required this.isViewer,
    this.onRemove,
  });

  final CirclePerson member;
  final bool isCircleOwner;
  final bool isViewer;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final subtitle = [
      if (member.username.isNotEmpty) '@${member.username}',
      if (isCircleOwner) 'Créateur',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Avatar(
            name: member.displayName,
            index: member.id.hashCode.abs(),
            ringColor: colors.cardColor,
            size: 36,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isViewer
                      ? '${member.displayName} (vous)'
                      : member.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyles.bodyTextStyle.copyWith(
                    color: colors.primaryTextColor,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: textStyles.labelStyle.copyWith(
                      color: colors.secondaryTextColor,
                    ),
                  ),
              ],
            ),
          ),
          if (onRemove != null)
            IconButton(
              key: ValueKey('circle-remove-${member.id}'),
              tooltip: 'Retirer du cercle',
              icon: Icon(
                Icons.person_remove_outlined,
                color: colors.dangerColor,
              ),
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}

class _DangerButton extends StatelessWidget {
  const _DangerButton({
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
    final danger = context.colors.dangerColor;
    return SizedBox(
      height: 52,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: danger,
          side: BorderSide(color: danger),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: context.textStyles.actionStyle.copyWith(fontSize: 16),
        ),
      ),
    );
  }
}

/// Asks for the circle's new name; pops with it, or `null` when cancelled.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initialValue});

  final String initialValue;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _text = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = CircleRules.nameError(_text.text);
    return AlertDialog(
      title: const Text('Renommer le cercle'),
      content: TextField(
        key: const ValueKey('circle-rename-field'),
        controller: _text,
        autofocus: true,
        maxLength: CircleRules.maxNameLength,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: 'Nom du cercle',
          errorText: _text.text.isEmpty ? null : error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        TextButton(
          key: const ValueKey('circle-rename-save'),
          onPressed: error == null
              ? () => Navigator.pop(context, _text.text.trim())
              : null,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

/// Picks friends to add; pops with their ids.
class _AddFriendsSheet extends StatefulWidget {
  const _AddFriendsSheet({required this.friends});

  final List<CirclePerson> friends;

  @override
  State<_AddFriendsSheet> createState() => _AddFriendsSheetState();
}

class _AddFriendsSheetState extends State<_AddFriendsSheet> {
  final Set<String> _selected = {};

  @override
  Widget build(BuildContext context) {
    final textStyles = context.textStyles;
    final colors = context.colors;
    final count = _selected.length;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ajouter des amis',
                style: textStyles.mainTitleStyle.copyWith(
                  color: colors.primaryTextColor,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final friend in widget.friends)
                      SelectablePersonTile(
                        key: ValueKey('circle-add-${friend.id}'),
                        person: friend,
                        selected: _selected.contains(friend.id),
                        onTap: () => setState(() {
                          if (!_selected.remove(friend.id)) {
                            _selected.add(friend.id);
                          }
                        }),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppPrimaryButton(
                key: const ValueKey('circle-add-confirm'),
                label: 'Ajouter ($count)',
                onPressed: count == 0
                    ? null
                    : () => Navigator.pop(context, {..._selected}),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
