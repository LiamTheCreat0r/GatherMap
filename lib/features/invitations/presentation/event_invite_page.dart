import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_themes.dart';
import '../../../core/theme/custom_colors.dart';
import '../../../core/theme/custom_text_styles.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/avatar_row.dart';
import '../../../core/widgets/loading_dots.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/section_title.dart';
import '../../events/domain/event.dart';
import '../domain/event_invite_repository.dart';
import 'event_invite_controller.dart';

/// Shows the invite page for [event], full screen.
///
/// With [editing] true it starts from the event's stored guests and circle
/// shares and saves the changes; otherwise it is the post-creation invite
/// step. Resolves once the organiser has sent, saved or skipped.
Future<void> showEventInvitePage(
  BuildContext context,
  Event event, {
  bool editing = false,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => EventInvitePage(event: event, editing: editing),
    ),
  );
}

/// Lets the organiser of [event] invite friends and circles.
///
/// Friends each get an invitation. A circle is shared as a whole: all of its
/// members see the event, including people who join the circle later.
/// Skipping is always possible, from the header or by sending nothing.
/// With [editing] true the existing selection is pre-ticked and saving applies
/// the additions and removals.
class EventInvitePage extends StatefulWidget {
  const EventInvitePage({super.key, required this.event, this.editing = false});

  /// The event being shared; its owner is the signed-in organiser.
  final Event event;

  /// Whether this page edits the guests of an existing event.
  final bool editing;

  @override
  State<EventInvitePage> createState() => _EventInvitePageState();
}

class _EventInvitePageState extends State<EventInvitePage> {
  late final EventInviteController _controller;

  /// True while the invitations are being stored.
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _controller = EventInviteController(context.read<EventInviteRepository>());
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _load() => widget.editing
      ? _controller.loadForEdit(
          userId: widget.event.ownerId,
          eventId: widget.event.id,
        )
      : _controller.load(widget.event.ownerId);

  Future<void> _send() async {
    if (widget.editing && _controller.removalCount > 0) {
      if (!await _confirmRemovals(_controller.removalCount)) return;
      if (!mounted) return;
    }
    setState(() => _sending = true);
    final saved = widget.editing
        ? await _controller.save(widget.event.id)
        : await _controller.send(widget.event.id);
    if (!mounted) return;
    setState(() => _sending = false);
    if (saved) Navigator.pop(context);
  }

  /// Asks before saving an edit that unticks [count] stored invitations or
  /// circle shares, as removing one guest from the sheet does.
  Future<bool> _confirmRemovals(int count) async {
    final colors = context.colors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.cardColor,
        title: Text(
          count == 1
              ? 'Retirer 1 invitation ?'
              : 'Retirer $count invitations ?',
        ),
        content: const Text(
          'Les amis retirés perdront leur invitation et leur réponse. Les '
          'cercles retirés ne verront plus l’événement, sauf les membres qui '
          'y ont déjà répondu.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            key: const ValueKey('invite-remove-confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: colors.dangerColor),
            child: const Text('Retirer'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: Column(
        children: [
          PageHeader(
            title: widget.editing ? 'Modifier les invités' : 'Inviter',
            trailing: TextButton(
              key: const ValueKey('invite-skip'),
              onPressed: _sending ? null : () => Navigator.pop(context),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              child: Text(
                widget.editing ? 'Annuler' : 'Passer',
                style: textStyles.actionStyle.copyWith(color: Colors.white),
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _controller,
              builder: (context, _) => _buildBody(colors, textStyles),
            ),
          ),
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => _buildFooter(colors),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(CustomColors colors, CustomTextStyles textStyles) {
    final options = _controller.options;

    if (options.isEmpty && !_sending) {
      if (_controller.isLoading) {
        return Center(child: LoadingDots(color: colors.accentColor));
      }
      if (_controller.hasError) {
        return _Message(
          icon: Icons.error_outline,
          message: _controller.error ?? 'Impossible de charger vos contacts.',
          action: TextButton(onPressed: _load, child: const Text('Réessayer')),
        );
      }
    }

    final event = widget.event;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.secondarySurfaceColor,
                shape: BoxShape.circle,
                border: Border.all(color: colors.accentColor),
              ),
              child: Text(
                event.emojiIcon.isEmpty ? '📅' : event.emojiIcon,
                style: const TextStyle(fontSize: 20, height: 1.2),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                widget.editing
                    ? 'Invités de ${event.name}'
                    : 'Qui inviter à ${event.name} ?',
                style: textStyles.mainTitleStyle.copyWith(
                  color: colors.primaryTextColor,
                ),
              ),
            ),
          ],
        ),
        if (options.isEmpty)
          const _Message(
            icon: Icons.group_outlined,
            message: 'Aucun ami ni cercle à inviter pour l’instant.',
          ),
        if (options.circles.isNotEmpty) ...[
          const SizedBox(height: 24),
          SectionTitle(
            label: 'CERCLES',
            textStyles: textStyles,
            colors: colors,
          ),
          const SizedBox(height: 4),
          Text(
            'Tous les membres du cercle verront l’événement, y compris ceux '
            'qui le rejoindront plus tard.',
            style: textStyles.labelStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
          const SizedBox(height: 10),
          for (final circle in options.circles)
            _InviteTile(
              key: ValueKey('invite-circle-${circle.id}'),
              leading: circle.memberNames.isEmpty
                  ? Icon(Icons.group_outlined, color: colors.secondaryTextColor)
                  : AvatarRow(
                      names: circle.memberNames,
                      ringColor: colors.cardColor,
                      size: 26,
                    ),
              title: circle.displayName,
              subtitle: circle.memberCount == 1
                  ? '1 membre'
                  : '${circle.memberCount} membres',
              selected: _controller.isCircleSelected(circle.id),
              onTap: _sending
                  ? null
                  : () => _controller.toggleCircle(circle.id),
            ),
        ],
        if (options.friends.isNotEmpty) ...[
          const SizedBox(height: 24),
          SectionTitle(label: 'AMIS', textStyles: textStyles, colors: colors),
          const SizedBox(height: 10),
          for (final friend in options.friends)
            _InviteTile(
              key: ValueKey('invite-friend-${friend.id}'),
              leading: Avatar(
                name: friend.displayName,
                index: friend.id.hashCode,
                ringColor: colors.cardColor,
                size: 36,
              ),
              title: friend.displayName,
              subtitle: friend.username.isEmpty ? null : '@${friend.username}',
              selected: _controller.isFriendSelected(friend.id),
              onTap: _sending
                  ? null
                  : () => _controller.toggleFriend(friend.id),
            ),
        ],
      ],
    );
  }

  Widget _buildFooter(CustomColors colors) {
    final editing = widget.editing;
    final count = editing
        ? _controller.changeCount
        : _controller.selectionCount;
    final label = editing
        ? (count == 0 ? 'Enregistrer' : 'Enregistrer ($count)')
        : (count == 0 ? 'Terminer' : 'Inviter ($count)');
    // A load failure is shown in the body; only a failed save lands here.
    final sendError = !_controller.options.isEmpty && _controller.hasError
        ? _controller.error
        : null;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.cardColor,
        border: Border(top: BorderSide(color: colors.borderColor)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sendError != null) ...[
                AppErrorText(message: sendError),
                const SizedBox(height: 8),
              ],
              AppPrimaryButton(
                key: const ValueKey('invite-send'),
                label: label,
                isLoading: _sending,
                onPressed: _send,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One friend or circle with its tick box; the whole row toggles it.
class _InviteTile extends StatelessWidget {
  const _InviteTile({
    super.key,
    required this.leading,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final bool selected;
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
                SizedBox(width: 52, child: Center(child: leading)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textStyles.subTitleStyle.copyWith(
                          color: colors.primaryTextColor,
                          fontSize: 15,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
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

/// Centred icon and message, with an optional action under it.
class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: colors.secondaryTextColor),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: context.textStyles.bodyTextStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}
