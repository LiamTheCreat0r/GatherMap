import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/loading_dots.dart';
import '../../domain/chat_list_rules.dart';
import '../../domain/chat_message.dart';
import '../../domain/gif.dart';
import '../chat_formatters.dart';
import '../conversation_controller.dart';
import 'create_poll_sheet.dart';
import 'gif_picker_sheet.dart';
import 'poll_card.dart';

/// The messages of a conversation with the composer under them.
///
/// Full screen (the conversation page) the thread scrolls on its own, newest
/// at the bottom. [embedded] lays the messages out as a plain column for a
/// parent that already scrolls, such as the event sheet's chat tab.
///
/// The composer's « + » posts a poll, and a GIF when a [GifSearch] is
/// provided above (none without a `KLIPY_API_KEY`).
class ConversationView extends StatelessWidget {
  const ConversationView({
    super.key,
    required this.controller,
    this.showSenderNames = true,
    this.embedded = false,
    this.emptyMessage = 'Aucun message pour l’instant. Lancez la discussion !',
  });

  final ConversationController controller;

  /// Shows who wrote each run of messages; off for a direct message.
  final bool showSenderNames;

  final bool embedded;

  /// Shown while the conversation has no message.
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final thread = _thread(context);
        final composer = _Composer(controller: controller);
        if (embedded) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [thread, const SizedBox(height: 12), composer],
          );
        }
        return Column(
          children: [
            Expanded(child: Center(child: thread)),
            SafeArea(top: false, child: composer),
          ],
        );
      },
    );
  }

  Widget _thread(BuildContext context) {
    final colors = context.colors;

    if (!controller.hasLoaded) {
      if (controller.hasError) {
        return _Notice(
          icon: Icons.error_outline,
          message: controller.error ?? 'Impossible de charger les messages.',
        );
      }
      if (controller.isMissing) {
        return const _Notice(
          icon: Icons.chat_bubble_outline,
          message: 'Le chat de cet événement n’est pas disponible.',
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(child: LoadingDots(color: colors.accentColor)),
      );
    }

    final messages = controller.messages;
    if (messages.isEmpty) {
      return _Notice(icon: Icons.chat_bubble_outline, message: emptyMessage);
    }

    final now = DateTime.now();
    Widget bubbleAt(int index) => _Bubble(
      key: ValueKey('chat-message-${messages[index].id}'),
      message: messages[index],
      controller: controller,
      mine: messages[index].isFrom(controller.userId),
      showSender:
          showSenderNames &&
          !messages[index].isFrom(controller.userId) &&
          (index == 0 ||
              messages[index - 1].senderId != messages[index].senderId),
      now: now,
    );

    if (embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (var i = 0; i < messages.length; i++) bubbleAt(i)],
      );
    }
    return ListView.builder(
      key: const ValueKey('chat-thread'),
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      itemCount: messages.length,
      itemBuilder: (context, reversedIndex) =>
          bubbleAt(messages.length - 1 - reversedIndex),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.message,
    required this.controller,
    required this.mine,
    required this.showSender,
    required this.now,
  });

  final ChatMessage message;
  final ConversationController controller;
  final bool mine;
  final bool showSender;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final foreground = mine ? Colors.white : colors.primaryTextColor;
    final width = MediaQuery.sizeOf(context).width;

    return Padding(
      padding: EdgeInsets.only(top: showSender ? 10 : 4),
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (showSender)
            Padding(
              padding: const EdgeInsets.only(left: 12, bottom: 2),
              child: Text(
                message.senderName.isEmpty ? 'Quelqu’un' : message.senderName,
                style: textStyles.labelStyle.copyWith(
                  color: colors.secondaryTextColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          switch (message.kind) {
            MessageKind.poll => ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width * 0.85),
              child: _PollBubble(message: message, controller: controller),
            ),
            MessageKind.gif => _GifBubble(
              url: message.gifUrl ?? '',
              time: formatMessageTime(message.sentAt, now),
              maxWidth: width * 0.6,
            ),
            MessageKind.text => ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width * 0.75),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                decoration: BoxDecoration(
                  color: mine ? colors.accentColor : colors.cardColor,
                  border: mine ? null : Border.all(color: colors.borderColor),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(mine ? 16 : 4),
                    bottomRight: Radius.circular(mine ? 4 : 16),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      message.content,
                      style: textStyles.bodyTextStyle.copyWith(
                        color: foreground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatMessageTime(message.sentAt, now),
                      style: textStyles.labelStyle.copyWith(
                        color: foreground.withValues(alpha: 0.7),
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          },
        ],
      ),
    );
  }
}

/// A poll message: the card, answered and closed through [controller].
class _PollBubble extends StatelessWidget {
  const _PollBubble({required this.message, required this.controller});

  final ChatMessage message;
  final ConversationController controller;

  Future<void> _vote(
    BuildContext context,
    String pollId,
    String optionId,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failure = await controller.vote(pollId, optionId);
    if (failure != null) {
      messenger?.showSnackBar(SnackBar(content: Text(failure)));
    }
  }

  Future<void> _close(BuildContext context, String pollId) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clore le sondage ?'),
        content: const Text('Plus personne ne pourra voter ni changer d’avis.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Annuler'),
          ),
          TextButton(
            key: const ValueKey('poll-close-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clore'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final failure = await controller.closePoll(pollId);
    if (failure != null) {
      messenger?.showSnackBar(SnackBar(content: Text(failure)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final poll = controller.pollFor(message.id);
    return PollCard(
      key: ValueKey('poll-${message.id}'),
      question: message.content,
      poll: poll,
      viewerId: controller.userId,
      busy: poll != null && controller.isPollBusy(poll.id),
      onVote: poll == null
          ? null
          : (optionId) => _vote(context, poll.id, optionId),
      onClose: poll == null ? null : () => _close(context, poll.id),
    );
  }
}

/// A GIF message, with its time over the corner. Until it loads, the grey
/// box (at least 80 px high) stands in for it.
class _GifBubble extends StatelessWidget {
  const _GifBubble({
    required this.url,
    required this.time,
    required this.maxWidth,
  });

  final String url;
  final String time;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth, minHeight: 80),
        color: colors.discreetBackgroundColor,
        child: Stack(
          children: [
            Semantics(
              label: 'GIF',
              image: true,
              child: Image.network(
                url,
                width: maxWidth,
                fit: BoxFit.fitWidth,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => SizedBox(
                  width: maxWidth,
                  height: 80,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: colors.secondaryTextColor,
                  ),
                ),
              ),
            ),
            Positioned(
              right: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  time,
                  style: context.textStyles.labelStyle.copyWith(
                    color: Colors.white,
                    fontSize: 10,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Text field and send button. Keeps the text when a send fails.
class _Composer extends StatefulWidget {
  const _Composer({required this.controller});

  final ConversationController controller;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    _text.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _text
      ..removeListener(_onTextChanged)
      ..dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  Future<void> _send() async {
    final sent = await widget.controller.send(_text.text);
    if (sent && mounted) _text.clear();
  }

  Future<void> _createPoll() async {
    final draft = await showCreatePollSheet(context);
    if (draft == null || !mounted) return;
    await widget.controller.createPoll(draft);
  }

  Future<void> _pickGif(GifSearch search) async {
    final gif = await showGifPicker(context, search: search);
    if (gif == null || !mounted) return;
    await widget.controller.sendGif(gif);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final controller = widget.controller;
    final canPost = controller.chatId != null && !controller.isSending;
    final canSend = canPost && ChatRules.sendable(_text.text) != null;
    // Absent without a KLIPY key, and in tests that provide none.
    final gifSearch = Provider.of<GifSearch?>(context, listen: false);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.sendError != null) ...[
            AppErrorText(message: controller.sendError),
            const SizedBox(height: 6),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              PopupMenuButton<_Attachment>(
                key: const ValueKey('chat-composer-attach'),
                tooltip: 'Sondage ou GIF',
                enabled: canPost,
                icon: Icon(
                  Icons.add_circle_outline,
                  color: canPost
                      ? colors.accentColor
                      : colors.secondaryTextColor,
                ),
                onSelected: (choice) => switch (choice) {
                  _Attachment.poll => _createPoll(),
                  _Attachment.gif => _pickGif(gifSearch!),
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    key: ValueKey('chat-attach-poll'),
                    value: _Attachment.poll,
                    child: ListTile(
                      leading: Icon(Icons.poll_outlined),
                      title: Text('Sondage'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  if (gifSearch != null)
                    const PopupMenuItem(
                      key: ValueKey('chat-attach-gif'),
                      value: _Attachment.gif,
                      child: ListTile(
                        leading: Icon(Icons.gif_box_outlined),
                        title: Text('GIF'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                ],
              ),
              Expanded(
                child: TextField(
                  key: const ValueKey('chat-composer-field'),
                  controller: _text,
                  enabled: controller.chatId != null,
                  minLines: 1,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(
                      ChatRules.maxMessageLength,
                    ),
                  ],
                  style: textStyles.bodyTextStyle.copyWith(
                    color: colors.primaryTextColor,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Écrire un message…',
                    hintStyle: textStyles.bodyTextStyle.copyWith(
                      color: colors.secondaryTextColor,
                    ),
                    filled: true,
                    fillColor: colors.cardColor,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide(color: colors.borderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide(color: colors.borderColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide(color: colors.accentColor),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                key: const ValueKey('chat-composer-send'),
                tooltip: 'Envoyer',
                onPressed: canSend ? _send : null,
                style: IconButton.styleFrom(
                  backgroundColor: colors.accentColor,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: colors.accentColor.withValues(
                    alpha: 0.4,
                  ),
                  disabledForegroundColor: Colors.white70,
                ),
                icon: controller.isSending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _Attachment { poll, gif }

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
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
        ],
      ),
    );
  }
}
