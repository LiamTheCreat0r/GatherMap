import 'dart:typed_data';

import 'package:gal/gal.dart';

import '../domain/event_photo.dart';
import '../domain/event_photo_repository.dart';

PhotoSaver createPhotoSaver() => GalleryPhotoSaver();

/// Saves into the phone's Photos/Gallery app, in an album per event.
class GalleryPhotoSaver implements PhotoSaver {
  @override
  Future<bool> requestAccess() async {
    if (await Gal.hasPermission(toAlbum: true)) return true;
    return Gal.requestPermission(toAlbum: true);
  }

  @override
  Future<void> save(
    Uint8List bytes, {
    required String fileName,
    required String album,
  }) async {
    final dot = fileName.lastIndexOf('.');
    try {
      await Gal.putImageBytes(
        bytes,
        album: album,
        // gal detects the extension from the bytes.
        name: dot < 0 ? fileName : fileName.substring(0, dot),
      );
    } on GalException catch (error) {
      throw switch (error.type) {
        GalExceptionType.permissionDenied => const EventPhotoException(
          EventPhotoErrorKind.galleryDenied,
        ),
        GalExceptionType.notEnoughSpace => const EventPhotoException(
          EventPhotoErrorKind.noSpace,
        ),
        GalExceptionType.notSupportedFormat => const EventPhotoException(
          EventPhotoErrorKind.unsupportedFormat,
        ),
        GalExceptionType.unexpected => error,
      };
    }
  }
}
