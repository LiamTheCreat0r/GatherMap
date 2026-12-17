import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/event_photo.dart';
import '../domain/event_photo_repository.dart';

/// [PhotoPicker] over `image_picker`: the system gallery (several photos) or
/// the camera (one), resized on the device before upload.
class DevicePhotoPicker implements PhotoPicker {
  DevicePhotoPicker({ImagePicker? picker}) : _picker = picker;

  /// Created on first use, so building the app touches no plugin.
  ImagePicker? _picker;

  @override
  Future<List<PickedPhoto>> pick(PhotoSource source) async {
    final picker = _picker ??= ImagePicker();
    final max = PhotoRules.maxDimension.toDouble();
    try {
      final files = switch (source) {
        PhotoSource.gallery => await picker.pickMultiImage(
          maxWidth: max,
          maxHeight: max,
          imageQuality: PhotoRules.jpegQuality,
        ),
        PhotoSource.camera => [
          ?await picker.pickImage(
            source: ImageSource.camera,
            maxWidth: max,
            maxHeight: max,
            imageQuality: PhotoRules.jpegQuality,
          ),
        ],
      };
      return [
        for (final file in files)
          PickedPhoto(
            bytes: await file.readAsBytes(),
            name: file.name,
            mimeType: file.mimeType ?? mimeTypeOf(file.name),
          ),
      ];
    } on PlatformException catch (error) {
      throw switch (error.code) {
        'photo_access_denied' => const EventPhotoException(
          EventPhotoErrorKind.galleryDenied,
        ),
        'camera_access_denied' => const EventPhotoException(
          EventPhotoErrorKind.cameraDenied,
        ),
        _ => error,
      };
    }
  }

  /// The MIME type of an image file, from its extension (JPEG when unknown).
  static String mimeTypeOf(String fileName) {
    final dot = fileName.lastIndexOf('.');
    final extension = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
    return switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      'gif' => 'image/gif',
      _ => 'image/jpeg',
    };
  }
}
