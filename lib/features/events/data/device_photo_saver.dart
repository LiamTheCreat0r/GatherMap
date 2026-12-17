import '../domain/event_photo_repository.dart';
import 'device_photo_saver_gallery.dart'
    if (dart.library.js_interop) 'device_photo_saver_web.dart'
    as platform;

/// The [PhotoSaver] for this platform: the phone's gallery (`gal`), or a
/// browser download on the web.
PhotoSaver devicePhotoSaver() => platform.createPhotoSaver();
