import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/custom_colors.dart';
import '../../../core/theme/custom_text_styles.dart';
import '../../../core/widgets/avatar_row.dart';
import '../../../core/widgets/loading_dots.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/section_title.dart';
import '../domain/chat_list_rules.dart';
import '../domain/chat_summary.dart';
import 'chat_formatters.dart';
import 'chat_list_controller.dart';

/// Messages tab: the user's event, circle and friend conversations, in that
/// order, with a « + » that creates a circle.
///
/// Event chats leave this list 12 hours after their event starts
/// ([ChatRules.eventChatWindow]); they stay reachable from the event's sheet.
/// All colours and text styles come from the [CustomColors] and
/// [CustomTextStyles] theme extensions.
class ChatPage extends StatelessWidget {
  const ChatPage({super.key});

  /// Opens the create-circle form, then the new circle's conversation.
  static Future<void> _createCircle(BuildContext context) async {
    final navigator = Navigator.of(context);
    final list = context.read<ChatListController>();
    final circleId = await navigator.pushNamed<String>(AppRoutes.createCircle);
    if (circleId == null) return;

    await list.load();
    final chat = list.forCircle(circleId);
    if (chat == null) return;
    unawaited(
      navigator.pushNamed(AppRoutes.conversationPath(chat.id), arguments: chat),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<CustomColors>()!;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      floatingActionButton: FloatingActionButton(
        key: const ValueKey('chat-create-circle'),
        tooltip: 'Nouveau cercle',
        backgroundColor: colors.accentColor,
        foregroundColor: Colors.white,
        onPressed: () => _createCircle(context),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          const PageHeader(title: 'Messages', showLogo: true),
          Expanded(
            child: Consumer<ChatListController>(
              builder: (context, controller, _) => _body(context, controller),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, ChatListController controller) {
    final colors = Theme.of(context).extension<CustomColors>()!;
    final textStyles = Theme.of(context).extension<CustomTextStyles>()!;

    if (!controller.hasLoaded) {
      if (controller.hasError) {
        return _Notice(
          icon: Icons.error_outline,
          message: controller.error ?? 'Impossible de charger vos messages.',
          action: TextButton(
            onPressed: controller.load,
            child: const Text('Réessayer'),
          ),
        );
      }
      return Center(child: LoadingDots(color: colors.accentColor));
    }

    final sections = controller.sections;
    if (sections.isEmpty) {
      return RefreshIndicator(
        onRefresh: controller.load,
        child: ListView(
          children: const [
            _Notice(
              icon: Icons.forum_outlined,
              message:
                  'Aucune conversation pour l’instant.\n'
                  'Ajoutez des amis depuis votre profil, ou créez un cercle '
                  'avec « + ».',
            ),
          ],
        ),
      );
    }

    final me = controller.userId;
    final groups = [
      ('ÉVÉNEMENTS', sections.events),
      ('CERCLES', sections.circles),
      ('AMIS', sections.friends),
    ].where((group) => group.$2.isNotEmpty).toList();

    return RefreshIndicator(
      onRefresh: controller.load,
      child: ListView(
        key: const ValueKey('chat-list'),
        // Room under the last row for the « + » button.
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          for (var g = 0; g < groups.length; g++) ...[
            if (g > 0) const SizedBox(height: 30),
            SectionTitle(
              label: groups[g].$1,
              textStyles: textStyles,
              colors: colors,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < groups[g].$2.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _ChatRow(
                chat: groups[g].$2[i],
                viewerId: me,
                colors: colors,
                textStyles: textStyles,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// One full-width clickable conversation: icon plus title, preview and
/// members.
class _ChatRow extends StatelessWidget {
  const _ChatRow({
    required this.chat,
    required this.viewerId,
    required this.colors,
    required this.textStyles,
  });

  final ChatSummary chat;
  final String? viewerId;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: ValueKey('chat-row-${chat.id}'),
      onTap: () => Navigator.pushNamed(
        context,
        AppRoutes.conversationPath(chat.id),
        arguments: chat,
      ),
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 70,
        child: Row(
          children: [
            _ChatIcon(chat: chat, colors: colors, textStyles: textStyles),
            const SizedBox(width: 12),
            Expanded(
              child: _InfoCard(
                chat: chat,
                viewerId: viewerId,
                colors: colors,
                textStyles: textStyles,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatIcon extends StatelessWidget {
  const _ChatIcon({
    required this.chat,
    required this.colors,
    required this.textStyles,
  });

  final ChatSummary chat;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  @override
  Widget build(BuildContext context) {
    final Widget content = switch (chat.kind) {
      ChatKind.event => Text(
        chat.emoji.isEmpty ? '📅' : chat.emoji,
        textAlign: TextAlign.center,
        style: textStyles.subTitleStyle.copyWith(
          color: colors.primaryTextColor,
        ),
      ),
      ChatKind.circle => Icon(
        Icons.groups_2_outlined,
        color: colors.accentColor,
        size: 26,
      ),
      ChatKind.friend => _SquareInitial(
        name: chat.displayTitle,
        index: (chat.friendId ?? chat.id).hashCode,
      ),
    };

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 50,
          height: 50,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.translucentSurfaceColor,
            border: Border.all(color: colors.borderColor, width: 1),
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: content,
        ),
        if (chat.unreadCount > 0)
          Positioned(
            top: -5,
            right: -5,
            child: Container(
              key: ValueKey('chat-unread-${chat.id}'),
              constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.dangerColor,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: colors.mainBackgroundColor, width: 2),
              ),
              child: Text(
                chat.unreadCount > 99 ? '99+' : chat.unreadCount.toString(),
                style: textStyles.labelStyle.copyWith(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Title, time, last message and, for a circle, its members.
class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.chat,
    required this.viewerId,
    required this.colors,
    required this.textStyles,
  });

  final ChatSummary chat;
  final String? viewerId;
  final CustomColors colors;
  final CustomTextStyles textStyles;

  String get _preview {
    final last = chat.lastMessage;
    if (last == null) {
      return switch (chat.kind) {
        ChatKind.friend => 'Dites bonjour 👋',
        ChatKind.circle => 'Aucun message pour l’instant',
        ChatKind.event => 'Lancez la discussion',
      };
    }
    final body = last.isPhoto ? '📷 Photo' : last.content;
    if (last.senderId == viewerId) return 'Vous : $body';
    if (chat.kind == ChatKind.friend || last.senderName.isEmpty) {
      return body;
    }
    return '${last.senderName} : $body';
  }

  @override
  Widget build(BuildContext context) {
    final last = chat.lastMessage;
    final unread = chat.unreadCount > 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  chat.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyles.bodyTextStyle.copyWith(
                    color: colors.primaryTextColor,
                    fontWeight: unread ? FontWeight.w700 : null,
                  ),
                ),
              ),
              if (last != null) ...[
                const SizedBox(width: 8),
                Text(
                  formatChatListTime(last.sentAt, DateTime.now()),
                  style: textStyles.labelStyle.copyWith(
                    color: colors.secondaryTextColor,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 1),
          Text(
            _preview,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textStyles.labelStyle.copyWith(
              color: unread
                  ? colors.primaryTextColor
                  : colors.secondaryTextColor,
              fontWeight: unread ? FontWeight.w600 : null,
            ),
          ),
          if (chat.memberNames.isNotEmpty) ...[
            const SizedBox(height: 3),
            AvatarRow(
              names: chat.memberNames,
              ringColor: colors.cardColor,
              size: 16,
            ),
          ],
        ],
      ),
    );
  }
}

/// Rounded-square initial for a friend, distinct from the circular [Avatar].
class _SquareInitial extends StatelessWidget {
  const _SquareInitial({required this.name, required this.index});

  final String name;
  final int index;

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : '?';
    return Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: avatarPalette[index.abs() % avatarPalette.length],
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          height: 1,
        ),
      ),
    );
  }
}

/// Centred icon and message, with an optional action under it.
class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<CustomColors>()!;
    final textStyles = Theme.of(context).extension<CustomTextStyles>()!;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 36, color: colors.secondaryTextColor),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: textStyles.bodyTextStyle.copyWith(
              color: colors.secondaryTextColor,
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}
