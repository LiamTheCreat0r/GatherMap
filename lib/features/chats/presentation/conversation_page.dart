import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/page_header.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/chat_repository.dart';
import '../domain/chat_summary.dart';
import 'chat_list_controller.dart';
import 'conversation_controller.dart';
import 'widgets/conversation_view.dart';

/// A conversation opened from the Messages list.
///
/// The header follows the list's live summary, so a renamed circle shows its
/// new name. For a circle, the header opens the circle's info page.
class ConversationPage extends StatefulWidget {
  const ConversationPage({super.key, required this.summary});

  /// The conversation as the list knew it when it was opened.
  final ChatSummary summary;

  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends State<ConversationPage> {
  ConversationController? _controller;

  @override
  void initState() {
    super.initState();
    final userId = context.read<AuthController>().userId;
    if (userId == null) return;
    final list = context.read<ChatListController>();
    _controller = ConversationController(
      context.read<ChatRepository>(),
      userId: userId,
      onRead: list.markReadLocally,
    )..open(widget.summary.id);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _openCircleInfo(String circleId) async {
    // The info page pops `true` once the circle is gone for the user (they
    // left it or deleted it), and its conversation with it.
    final gone = await Navigator.of(
      context,
    ).pushNamed<bool>(AppRoutes.circleInfoPath(circleId));
    if (!mounted) return;
    if (gone != true) return;
    unawaited(context.read<ChatListController>().load());
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final summary =
        context.watch<ChatListController>().find(widget.summary.id) ??
        widget.summary;
    final circleId = summary.circleId;
    final controller = _controller;

    Widget header = PageHeader(
      title: summary.displayTitle,
      leading: IconButton(
        key: const ValueKey('conversation-back'),
        tooltip: 'Retour',
        icon: const Icon(Icons.arrow_back, color: Colors.white),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      trailing: circleId == null
          ? null
          : IconButton(
              key: const ValueKey('conversation-circle-info'),
              tooltip: 'Infos du cercle',
              icon: const Icon(Icons.info_outline, color: Colors.white),
              onPressed: () => _openCircleInfo(circleId),
            ),
    );
    if (circleId != null) {
      header = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openCircleInfo(circleId),
        child: header,
      );
    }

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: Column(
        children: [
          header,
          Expanded(
            child: controller == null
                ? const SizedBox.shrink()
                : ConversationView(
                    controller: controller,
                    showSenderNames: summary.kind != ChatKind.friend,
                    emptyMessage: summary.kind == ChatKind.friend
                        ? 'Dites bonjour 👋'
                        : 'Aucun message pour l’instant. Lancez la discussion !',
                  ),
          ),
        ],
      ),
    );
  }
}
