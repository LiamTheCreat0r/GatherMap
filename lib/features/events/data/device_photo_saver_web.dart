import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../domain/event_photo_repository.dart';
import 'device_photo_picker.dart';

PhotoSaver createPhotoSaver() => BrowserPhotoSaver();

/// The browser has no gallery: each photo becomes a download, named after
/// the album so an event's photos sort together.
class BrowserPhotoSaver implements PhotoSaver {
  @override
  Future<bool> requestAccess() async => true;

  @override
  Future<void> save(
    Uint8List bytes, {
    required String fileName,
    required String album,
  }) async {
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: DevicePhotoPicker.mimeTypeOf(fileName)),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = '$album - $fileName';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    // Revoked a little later: some browsers start the download after the
    // click returns.
    Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
  }
}
