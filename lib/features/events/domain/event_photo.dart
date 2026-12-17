import 'dart:typed_data';

import 'event_guest.dart';

/// One photo shared on an event.
class EventPhoto {
  const EventPhoto({
    required this.id,
    required this.eventId,
    required this.uploader,
    required this.path,
    required this.createdAt,
  });

  final String id;
  final String eventId;

  /// Who posted it. A profile the viewer cannot read still gets a generic
  /// label.
  final EventPerson uploader;

  /// The file's path in the photo storage, `{eventId}/{name}.{ext}`.
  final String path;

  final DateTime createdAt;

  /// The file name the photo is saved under on the device.
  String get fileName => path.split('/').last;
}

/// Where a new photo comes from.
enum PhotoSource { gallery, camera }

/// A photo picked on the device, already resized, waiting to be uploaded.
class PickedPhoto {
  const PickedPhoto({
    required this.bytes,
    required this.name,
    required this.mimeType,
  });

  final Uint8List bytes;

  /// The picked file's name, used for its extension.
  final String name;

  /// `image/jpeg`, `image/png`, …
  final String mimeType;

  /// The file extension the stored copy gets.
  String get extension => switch (mimeType) {
    'image/png' => 'png',
    'image/webp' => 'webp',
    'image/heic' => 'heic',
    'image/heif' => 'heif',
    'image/gif' => 'gif',
    _ => 'jpg',
  };
}

/// Who may do what with an event's photos. Mirrors the database policies so
/// the UI only offers allowed actions; the server stays authoritative.
abstract final class PhotoRules {
  /// Longest side, in pixels, a photo is resized to before upload.
  static const int maxDimension = 2048;

  /// JPEG quality used when resizing.
  static const int jpegQuality = 85;

  /// The storage bucket's size limit.
  static const int maxBytes = 10 * 1024 * 1024;

  /// Photos uploaded at the same time.
  static const int parallelUploads = 3;

  /// Whether a viewer may post: the organiser or a guest who answered « Je
  /// viens », once the event has started (exactly at [scheduledAt] counts).
  static bool canUpload({
    required bool isAttendee,
    required DateTime scheduledAt,
    required DateTime now,
  }) => isAttendee && !scheduledAt.isAfter(now);

  /// Whether [viewerId] may delete [photo]: they posted it, or they organise
  /// the event.
  static bool canDelete({
    required String? viewerId,
    required EventPhoto photo,
    required String ownerId,
  }) =>
      viewerId != null &&
      (photo.uploader.id == viewerId || viewerId == ownerId);

  /// Newest first; ties by id so the order is stable.
  static List<EventPhoto> sortForDisplay(Iterable<EventPhoto> photos) =>
      photos.toList()..sort((a, b) {
        final byDate = b.createdAt.compareTo(a.createdAt);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      });

  /// [photos] split into the ones [viewerId] posted and everyone else's,
  /// each keeping its order. Nobody signed in has no photos of their own.
  static ({List<EventPhoto> mine, List<EventPhoto> others}) splitForViewer(
    Iterable<EventPhoto> photos,
    String? viewerId,
  ) {
    final mine = <EventPhoto>[];
    final others = <EventPhoto>[];
    for (final photo in photos) {
      (viewerId != null && photo.uploader.id == viewerId ? mine : others).add(
        photo,
      );
    }
    return (mine: mine, others: others);
  }

  /// The order photos are shown and swiped in: the viewer's own first, as in
  /// the tab's sections.
  static List<EventPhoto> displayOrder(
    Iterable<EventPhoto> photos,
    String? viewerId,
  ) {
    final split = splitForViewer(photos, viewerId);
    return [...split.mine, ...split.others];
  }

  /// The gallery album photos of [eventName] are saved to: the name without
  /// the characters file systems refuse, or « GatherMap » when nothing is
  /// left.
  static String albumName(String eventName) {
    final cleaned = eventName
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? 'GatherMap' : cleaned;
  }
}

/// Why a photo action failed.
enum EventPhotoErrorKind {
  /// RLS refused: not an attendee, event not started, or not the author.
  forbidden,

  /// Bigger than [PhotoRules.maxBytes].
  tooLarge,

  /// A format the storage does not accept.
  unsupportedFormat,

  /// The device refused access to the gallery.
  galleryDenied,

  /// The device refused access to the camera.
  cameraDenied,

  /// The device has no room left.
  noSpace,
}

/// A refusal with a French message for the UI.
class EventPhotoException implements Exception {
  const EventPhotoException(this.kind);

  final EventPhotoErrorKind kind;

  String get message => switch (kind) {
    EventPhotoErrorKind.forbidden =>
      'Seuls les participants peuvent ajouter des photos, une fois '
          'l’événement commencé.',
    EventPhotoErrorKind.tooLarge => 'Cette photo dépasse 10 Mo.',
    EventPhotoErrorKind.unsupportedFormat =>
      'Ce format d’image n’est pas accepté.',
    EventPhotoErrorKind.galleryDenied =>
      'L’accès à la galerie a été refusé. Autorisez-le dans les réglages.',
    EventPhotoErrorKind.cameraDenied =>
      'L’accès à l’appareil photo a été refusé. Autorisez-le dans les '
          'réglages.',
    EventPhotoErrorKind.noSpace => 'Plus assez d’espace sur l’appareil.',
  };

  @override
  String toString() => message;
}
