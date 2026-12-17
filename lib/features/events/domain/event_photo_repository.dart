import 'dart:typed_data';

import 'event_photo.dart';

/// How the event sheet's Photos tab reads and writes photos.
abstract interface class EventPhotoRepository {
  /// [eventId]'s photos with their uploaders, newest first.
  Future<List<EventPhoto>> fetchForEvent(String eventId);

  /// Temporary URLs for the files at [paths], keyed by path. A path that
  /// cannot be signed (file missing) is left out.
  Future<Map<String, String>> signedUrls(List<String> paths);

  /// Stores [photo] in [eventId] as posted by [uploaderId]: the file first,
  /// then its row.
  ///
  /// Throws [EventPhotoException] when the database or the storage refuses.
  Future<void> upload(
    String eventId, {
    required String uploaderId,
    required PickedPhoto photo,
  });

  /// Removes [photo]'s file, then its row.
  Future<void> delete(EventPhoto photo);

  /// The original bytes of the file at [path].
  Future<Uint8List> download(String path);

  /// A bare signal whenever [eventId]'s photos may have changed. Listeners
  /// reload; the channel closes when the subscription is cancelled.
  Stream<void> watchChanges(String eventId);
}

/// The device's photo picker.
abstract interface class PhotoPicker {
  /// Photos chosen from [source], resized to [PhotoRules.maxDimension]; the
  /// gallery allows several, the camera one. Empty when cancelled.
  Future<List<PickedPhoto>> pick(PhotoSource source);
}

/// Saves photos on the device.
abstract interface class PhotoSaver {
  /// Asks for access to the gallery if needed; `false` when refused.
  Future<bool> requestAccess();

  /// Saves [bytes] as [fileName] into the [album] album (a browser download
  /// on the web).
  ///
  /// Throws [EventPhotoException] for refusals the user can act on.
  Future<void> save(
    Uint8List bytes, {
    required String fileName,
    required String album,
  });
}
