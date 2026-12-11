import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_themes.dart';
import '../../domain/chat_repository.dart';
import '../conversation_controller.dart';
import 'conversation_view.dart';

/// The event detail sheet's « CHAT » tab: the event's conversation, inline.
///
/// This is how a past event's chat stays reachable once it has left the
/// Messages list. Owns its controller, so the sheet needs no chat provider
/// unless this tab is opened.
class EventChatTab extends StatefulWidget {
  const EventChatTab({super.key, required this.eventId, this.viewerId});

  final String eventId;

  /// The signed-in user; `null` shows a sign-in hint instead.
  final String? viewerId;

  @override
  State<EventChatTab> createState() => _EventChatTabState();
}

class _EventChatTabState extends State<EventChatTab> {
  ConversationController? _controller;

  @override
  void initState() {
    super.initState();
    _openFor(widget.eventId);
  }

  @override
  void didUpdateWidget(EventChatTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.eventId != widget.eventId ||
        oldWidget.viewerId != widget.viewerId) {
      _controller?.dispose();
      _openFor(widget.eventId);
    }
  }

  void _openFor(String eventId) {
    final viewerId = widget.viewerId;
    _controller = viewerId == null
        ? null
        : (ConversationController(
            context.read<ChatRepository>(),
            userId: viewerId,
          )..openEvent(eventId));
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      final colors = context.colors;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'Connectez-vous pour discuter avec les invités.',
          textAlign: TextAlign.center,
          style: context.textStyles.bodyTextStyle.copyWith(
            color: colors.secondaryTextColor,
          ),
        ),
      );
    }
    return ConversationView(
      key: ValueKey('event-chat-${widget.eventId}'),
      controller: controller,
      embedded: true,
    );
  }
}
