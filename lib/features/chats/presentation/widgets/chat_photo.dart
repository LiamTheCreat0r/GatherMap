import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_themes.dart';
import '../../domain/chat_message.dart';

/// The photo of a message inside its bubble. Tapping it opens
/// [ChatPhotoViewer]; while the photo has no URL yet, or fails to load, a
/// placeholder takes its place.
class ChatPhoto extends StatelessWidget {
  const ChatPhoto({super.key, required this.message});

  final ChatMessage message;

  /// Tallest a photo is shown in the thread.
  static const double maxHeight = 260;

  @override
  Widget build(BuildContext context) {
    final url = message.imageUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: 120,
          minHeight: 80,
          maxHeight: maxHeight,
        ),
        child: url == null
            ? const _PhotoPlaceholder()
            : Semantics(
                button: true,
                label: 'Photo, ouvrir en plein écran',
                child: GestureDetector(
                  onTap: () => Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute<void>(
                      fullscreenDialog: true,
                      builder: (_) => ChatPhotoViewer(url: url),
                    ),
                  ),
                  child: Image.network(
                    url,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, progress) =>
                        progress == null
                        ? child
                        : const _PhotoPlaceholder(loading: true),
                    errorBuilder: (_, _, _) =>
                        const _PhotoPlaceholder(broken: true),
                  ),
                ),
              ),
      ),
    );
  }
}

class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder({this.loading = false, this.broken = false});

  final bool loading;
  final bool broken;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: 200,
      height: 160,
      color: colors.borderColor.withValues(alpha: 0.4),
      alignment: Alignment.center,
      child: loading
          ? SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.accentColor,
              ),
            )
          : Icon(
              broken ? Icons.broken_image_outlined : Icons.image_outlined,
              size: 32,
              color: colors.secondaryTextColor,
            ),
    );
  }
}

/// A conversation photo full screen, with pinch to zoom.
class ChatPhotoViewer extends StatelessWidget {
  const ChatPhotoViewer({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(
          key: const ValueKey('chat-photo-close'),
          tooltip: 'Fermer',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: InteractiveViewer(
        maxScale: 5,
        child: Center(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(
              Icons.broken_image_outlined,
              size: 48,
              color: Colors.white54,
            ),
          ),
        ),
      ),
    );
  }
}
