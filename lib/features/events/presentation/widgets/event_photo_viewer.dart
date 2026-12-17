import 'package:material_ui/material_ui.dart';

import '../../domain/event_photo.dart';
import '../event_formatters.dart';
import '../event_photo_controller.dart';
import 'event_photos_tab.dart';

/// Opens [controller]'s photos full screen, on [initial].
Future<void> showEventPhotoViewer(
  BuildContext context, {
  required EventPhotoController controller,
  required EventPhoto initial,
  required String? viewerId,
  required String ownerId,
  required String album,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => EventPhotoViewer(
      controller: controller,
      initialPhotoId: initial.id,
      viewerId: viewerId,
      ownerId: ownerId,
      album: album,
    ),
  ),
);

/// Full-screen, swipeable, zoomable view of an event's photos, with who
/// posted each one and when. Follows [controller], so a photo deleted
/// meanwhile disappears; the viewer closes when none are left.
class EventPhotoViewer extends StatefulWidget {
  const EventPhotoViewer({
    super.key,
    required this.controller,
    required this.initialPhotoId,
    required this.viewerId,
    required this.ownerId,
    required this.album,
  });

  final EventPhotoController controller;
  final String initialPhotoId;
  final String? viewerId;
  final String ownerId;
  final String album;

  @override
  State<EventPhotoViewer> createState() => _EventPhotoViewerState();
}

class _EventPhotoViewerState extends State<EventPhotoViewer> {
  late final PageController _pages;

  /// The photo on screen, followed by id so deletions do not shift it.
  late String _currentId = widget.initialPhotoId;

  /// Whether the photo on screen is zoomed in: swiping then pans it instead
  /// of turning the page.
  bool _zoomed = false;

  bool _closing = false;

  @override
  void initState() {
    super.initState();
    final index = _photos.indexWhere(
      (photo) => photo.id == widget.initialPhotoId,
    );
    _pages = PageController(initialPage: index < 0 ? 0 : index);
    widget.controller.addListener(_onPhotosChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onPhotosChanged);
    _pages.dispose();
    super.dispose();
  }

  /// In the tab's order: the viewer's own photos first.
  List<EventPhoto> get _photos =>
      PhotoRules.displayOrder(widget.controller.photos, widget.viewerId);

  void _onPhotosChanged() {
    if (!mounted || _closing) return;
    final photos = _photos;
    if (photos.isEmpty) {
      _closing = true;
      Navigator.of(context).pop();
      return;
    }
    final index = photos.indexWhere((photo) => photo.id == _currentId);
    if (index < 0) {
      // The photo on screen went: stay at the same place in the list.
      final page = (_pages.hasClients ? _pages.page?.round() ?? 0 : 0).clamp(
        0,
        photos.length - 1,
      );
      _currentId = photos[page].id;
      if (_pages.hasClients) _pages.jumpToPage(page);
    } else if (_pages.hasClients && _pages.page?.round() != index) {
      _pages.jumpToPage(index);
    }
    setState(() {});
  }

  Future<void> _save(EventPhoto photo) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await widget.controller.saveOne(photo, album: widget.album);
    messenger?.showSnackBar(
      SnackBar(content: Text(describePhotoSave(result, album: widget.album))),
    );
  }

  Future<void> _delete(EventPhoto photo) async {
    if (!await confirmPhotoDeletion(context) || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failure = await widget.controller.delete(photo);
    if (failure != null) {
      messenger?.showSnackBar(SnackBar(content: Text(failure)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos = _photos;
    final current =
        photos.where((photo) => photo.id == _currentId).firstOrNull ??
        photos.firstOrNull;
    final canDelete =
        current != null &&
        PhotoRules.canDelete(
          viewerId: widget.viewerId,
          photo: current,
          ownerId: widget.ownerId,
        );

    return Scaffold(
      key: const ValueKey('event-photo-viewer'),
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(
          tooltip: 'Fermer',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        titleSpacing: 0,
        title: current == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    current.uploader.displayName,
                    key: const ValueKey('event-photo-viewer-author'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${formatEventShortDate(current.createdAt)} · '
                    '${formatEventTime(current.createdAt)}',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),
        actions: [
          if (current != null)
            IconButton(
              key: const ValueKey('event-photo-viewer-save'),
              tooltip: 'Enregistrer',
              icon: const Icon(Icons.download_outlined),
              onPressed: widget.controller.isSaving
                  ? null
                  : () => _save(current),
            ),
          if (canDelete)
            IconButton(
              key: const ValueKey('event-photo-viewer-delete'),
              tooltip: 'Supprimer',
              icon: const Icon(Icons.delete_outline),
              onPressed: widget.controller.isDeleting(current)
                  ? null
                  : () => _delete(current),
            ),
        ],
      ),
      body: PageView.builder(
        key: const ValueKey('event-photo-viewer-pages'),
        controller: _pages,
        physics: _zoomed
            ? const NeverScrollableScrollPhysics()
            : const PageScrollPhysics(),
        itemCount: photos.length,
        onPageChanged: (index) => setState(() {
          _currentId = photos[index].id;
          _zoomed = false;
        }),
        itemBuilder: (context, index) {
          final photo = photos[index];
          return _ZoomablePhoto(
            key: ValueKey('event-photo-page-${photo.id}'),
            url: widget.controller.urlFor(photo),
            onZoomChanged: (zoomed) {
              if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
            },
          );
        },
      ),
    );
  }
}

class _ZoomablePhoto extends StatefulWidget {
  const _ZoomablePhoto({
    super.key,
    required this.url,
    required this.onZoomChanged,
  });

  final String? url;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomablePhoto> createState() => _ZoomablePhotoState();
}

class _ZoomablePhotoState extends State<_ZoomablePhoto> {
  final TransformationController _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _resetZoom() {
    _transform.value = Matrix4.identity();
    widget.onZoomChanged(false);
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    if (url == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    return GestureDetector(
      onDoubleTap: _resetZoom,
      child: InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 5,
        onInteractionEnd: (_) =>
            widget.onZoomChanged(_transform.value.getMaxScaleOnAxis() > 1.01),
        child: Center(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            loadingBuilder: (context, child, progress) => progress == null
                ? child
                : const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
            errorBuilder: (context, _, _) => const Icon(
              Icons.broken_image_outlined,
              color: Colors.white54,
              size: 48,
            ),
          ),
        ),
      ),
    );
  }
}
