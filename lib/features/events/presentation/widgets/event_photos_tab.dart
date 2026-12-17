import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/loading_dots.dart';
import '../../../../core/widgets/section_title.dart';
import '../../domain/event.dart';
import '../../domain/event_photo.dart';
import '../event_photo_controller.dart';
import 'event_photo_viewer.dart';

/// The « PHOTOS » tab of the event detail sheet (issues #20 and #21).
///
/// Reads the shared [EventPhotoController], which the sheet loads when it
/// opens. Attendees ([viewerAccepted], or the organiser) add photos once the
/// event has started; everyone who sees the event views and saves them.
///
/// Photos come in two sections, « MES PHOTOS » (with the uploads in
/// progress) and « PHOTOS DES AUTRES », whose « Tout télécharger » saves only
/// that section: the viewer already has their own.
class EventPhotosTab extends StatelessWidget {
  const EventPhotosTab({
    super.key,
    required this.event,
    required this.viewerId,
    required this.viewerAccepted,
    this.now,
  });

  final Event event;
  final String? viewerId;

  /// Whether the viewer answered « Je viens ».
  final bool viewerAccepted;

  /// Clock override for tests.
  final DateTime? now;

  bool get _isAttendee =>
      viewerId != null && (viewerId == event.ownerId || viewerAccepted);

  bool get _hasStarted => !event.scheduledAt.isAfter(now ?? DateTime.now());

  String get _album => PhotoRules.albumName(event.name);

  Future<void> _add(BuildContext context, EventPhotoController photos) async {
    final uploaderId = viewerId;
    if (uploaderId == null) return;
    final source = await showModalBottomSheet<PhotoSource>(
      context: context,
      backgroundColor: context.colors.cardColor,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('event-photos-from-gallery'),
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choisir dans la galerie'),
              onTap: () => Navigator.pop(sheetContext, PhotoSource.gallery),
            ),
            ListTile(
              key: const ValueKey('event-photos-from-camera'),
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Prendre une photo'),
              onTap: () => Navigator.pop(sheetContext, PhotoSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failure = await photos.addFrom(source, uploaderId: uploaderId);
    if (failure != null) {
      messenger?.showSnackBar(SnackBar(content: Text(failure)));
    }
  }

  Future<void> _retry(
    BuildContext context,
    EventPhotoController photos,
    PendingUpload upload,
  ) async {
    final uploaderId = viewerId;
    if (uploaderId == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failure = await photos.retry(upload, uploaderId: uploaderId);
    if (failure != null) {
      messenger?.showSnackBar(SnackBar(content: Text(failure)));
    }
  }

  Future<void> _saveOthers(
    BuildContext context,
    EventPhotoController photos,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await photos.saveOthers(viewerId: viewerId, album: _album);
    messenger?.showSnackBar(
      SnackBar(content: Text(describePhotoSave(result, album: _album))),
    );
  }

  void _open(
    BuildContext context,
    EventPhotoController photos,
    EventPhoto photo,
  ) {
    showEventPhotoViewer(
      context,
      controller: photos,
      initial: photo,
      viewerId: viewerId,
      ownerId: event.ownerId,
      album: _album,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final photos = context.watch<EventPhotoController>();
    final isCurrent = photos.eventId == event.id;
    final loaded = isCurrent ? photos.photos : const <EventPhoto>[];
    final uploads = isCurrent ? photos.uploads : const <PendingUpload>[];
    final split = PhotoRules.splitForViewer(loaded, viewerId);
    final canUpload = PhotoRules.canUpload(
      isAttendee: _isAttendee,
      scheduledAt: event.scheduledAt,
      now: now ?? DateTime.now(),
    );
    final error = photos.hasError ? photos.error : null;
    final progress = photos.saveProgress;

    Widget grid(String key, List<Widget> tiles) => GridView.count(
      key: ValueKey(key),
      crossAxisCount: 3,
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: tiles,
    );

    Widget tile(EventPhoto photo) => _PhotoTile(
      key: ValueKey('event-photo-${photo.id}'),
      url: photos.urlFor(photo),
      label: 'Photo de ${photo.uploader.displayName}',
      isDeleting: photos.isDeleting(photo),
      onTap: () => _open(context, photos, photo),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canUpload)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _PillButton(
              key: const ValueKey('event-photos-add'),
              icon: Icons.add_a_photo_outlined,
              label: 'Ajouter des photos',
              onPressed: () => _add(context, photos),
            ),
          ),
        if (error != null && !(isCurrent && photos.hasLoaded))
          _EmptyState(
            key: const ValueKey('event-photos-error'),
            icon: Icons.error_outline,
            title: 'Impossible de charger les photos',
            message: error,
            action: TextButton(
              onPressed: () => photos.loadFor(event.id),
              child: const Text('Réessayer'),
            ),
          )
        else if (!(isCurrent && photos.hasLoaded) && uploads.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 26),
            child: Center(child: LoadingDots(color: colors.accentColor)),
          )
        else if (loaded.isEmpty && uploads.isEmpty)
          _EmptyState(
            key: const ValueKey('event-photos-empty'),
            icon: Icons.photo_camera_outlined,
            title: 'Aucune photo',
            message: !_hasStarted
                ? 'Les photos pourront être ajoutées dès le début de '
                      'l’événement.'
                : canUpload
                ? 'Ajoutez les premières photos de l’événement.'
                : 'Les photos des participants apparaîtront ici.',
          )
        else ...[
          if (split.mine.isNotEmpty || uploads.isNotEmpty) ...[
            _SectionHeader(
              key: const ValueKey('event-photos-mine-title'),
              label: 'MES PHOTOS',
              count: split.mine.length,
            ),
            grid('event-photos-mine', [
              for (final upload in uploads)
                _UploadTile(
                  key: ValueKey('event-photo-upload-${upload.id}'),
                  upload: upload,
                  onRetry: () => _retry(context, photos, upload),
                  onDismiss: () => photos.dismiss(upload),
                ),
              for (final photo in split.mine) tile(photo),
            ]),
          ],
          if (split.others.isNotEmpty) ...[
            if (split.mine.isNotEmpty || uploads.isNotEmpty)
              const SizedBox(height: 18),
            _SectionHeader(
              key: const ValueKey('event-photos-others-title'),
              label: 'PHOTOS DES AUTRES',
              count: split.others.length,
              // Only the others': the viewer already has their own.
              action: TextButton.icon(
                key: const ValueKey('event-photos-save-all'),
                onPressed: progress == null
                    ? () => _saveOthers(context, photos)
                    : null,
                style: TextButton.styleFrom(
                  foregroundColor: colors.accentColor,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.download_outlined, size: 18),
                label: Text(
                  progress == null
                      ? 'Tout télécharger'
                      : '${progress.$1}/${progress.$2}',
                ),
              ),
            ),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    key: const ValueKey('event-photos-save-progress'),
                    value: progress.$2 == 0 ? null : progress.$1 / progress.$2,
                    color: colors.accentColor,
                    backgroundColor: colors.secondarySurfaceColor,
                  ),
                ),
              ),
            grid('event-photos-others', [
              for (final photo in split.others) tile(photo),
            ]),
          ],
        ],
      ],
    );
  }
}

/// « MES PHOTOS · 3 », with an optional action on the right.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    super.key,
    required this.label,
    required this.count,
    this.action,
  });

  final String label;
  final int count;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        children: [
          Expanded(
            child: SectionTitle(
              label: count == 0 ? label : '$label · $count',
              textStyles: context.textStyles,
              colors: context.colors,
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// The snack bar text after saving photos to the device.
String describePhotoSave(PhotoSaveResult result, {required String album}) {
  final saved = result.saved;
  final where = kIsWeb ? 'téléchargée' : 'enregistrée';
  final done = saved == 1 ? '1 photo $where' : '$saved photos ${where}s';
  if (result.failed == 0) {
    return kIsWeb ? '$done.' : '$done dans « $album ».';
  }
  if (saved == 0) return result.error ?? 'L’enregistrement a échoué.';
  final reason = result.error == null ? '' : ' ${result.error}';
  return '$done, ${result.failed} en échec.$reason';
}

/// Asks before deleting a photo.
Future<bool> confirmPhotoDeletion(BuildContext context) async {
  final colors = context.colors;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: colors.cardColor,
      title: const Text('Supprimer cette photo ?'),
      content: const Text('Elle disparaîtra pour tous les invités.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Annuler'),
        ),
        TextButton(
          key: const ValueKey('event-photo-delete-confirm'),
          onPressed: () => Navigator.pop(dialogContext, true),
          style: TextButton.styleFrom(foregroundColor: colors.dangerColor),
          child: const Text('Supprimer'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.textStyles.actionStyle.copyWith(
          color: onPressed == null
              ? colors.secondaryTextColor
              : colors.accentColor,
        ),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.accentColor,
        side: BorderSide(
          color: onPressed == null ? colors.borderColor : colors.accentColor,
        ),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    super.key,
    required this.url,
    required this.label,
    required this.isDeleting,
    required this.onTap,
  });

  final String? url;
  final String label;
  final bool isDeleting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final url = this.url;
    // Decoded at about the tile's size: the files are up to 2048 px.
    final cacheWidth =
        (MediaQuery.sizeOf(context).width /
                3 *
                MediaQuery.devicePixelRatioOf(context))
            .round();
    final placeholder = ColoredBox(color: colors.secondarySurfaceColor);

    return Semantics(
      button: true,
      label: label,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (url == null)
              placeholder
            else
              Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: cacheWidth > 0 ? cacheWidth : null,
                frameBuilder: (context, child, frame, wasSync) =>
                    frame == null && !wasSync ? placeholder : child,
                errorBuilder: (context, _, _) => ColoredBox(
                  color: colors.secondarySurfaceColor,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: colors.secondaryTextColor,
                  ),
                ),
              ),
            if (isDeleting)
              const ColoredBox(
                color: Color(0x88000000),
                child: Center(
                  child: SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: isDeleting ? null : onTap),
            ),
          ],
        ),
      ),
    );
  }
}

class _UploadTile extends StatelessWidget {
  const _UploadTile({
    super.key,
    required this.upload,
    required this.onRetry,
    required this.onDismiss,
  });

  final PendingUpload upload;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final failure = upload.failure;

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(
            upload.photo.bytes,
            fit: BoxFit.cover,
            cacheWidth: 300,
            errorBuilder: (context, _, _) =>
                ColoredBox(color: colors.secondarySurfaceColor),
          ),
          ColoredBox(
            color: const Color(0x99000000),
            child: Center(
              child: failure == null
                  ? const SizedBox.square(
                      key: ValueKey('event-photo-uploading'),
                      dimension: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Tooltip(
                      message: failure,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            key: const ValueKey('event-photo-upload-retry'),
                            tooltip: 'Réessayer',
                            onPressed: onRetry,
                            icon: const Icon(
                              Icons.refresh,
                              color: Colors.white,
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('event-photo-upload-dismiss'),
                            tooltip: 'Retirer',
                            onPressed: onDismiss,
                            icon: const Icon(Icons.close, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: colors.secondarySurfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderColor),
      ),
      child: Column(
        children: [
          Icon(icon, size: 32, color: colors.accentColor),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: textStyles.subTitleStyle.copyWith(
              color: colors.primaryTextColor,
            ),
          ),
          const SizedBox(height: 4),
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
