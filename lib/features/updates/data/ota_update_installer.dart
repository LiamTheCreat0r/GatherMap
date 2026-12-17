import 'package:ota_update/ota_update.dart';

import '../domain/app_release.dart';
import '../domain/update_exception.dart';
import '../domain/update_installer.dart';

/// [UpdateInstaller] over the `ota_update` plugin (Android only).
///
/// The plugin downloads into the app's internal storage, checks the SHA-256,
/// then opens Android's installer through the `OtaUpdateFileProvider`
/// declared in `AndroidManifest.xml`. Android itself asks for « Installer des
/// applis inconnues » the first time.
class OtaUpdateInstaller implements UpdateInstaller {
  const OtaUpdateInstaller();

  static const String _fileName = 'gathermap-update.apk';

  @override
  Future<String?> deviceAbi() => OtaUpdate().getAbi();

  @override
  Stream<InstallProgress> install(ReleaseApk apk) async* {
    // A fresh plugin object per attempt: each one keeps its first stream for
    // good, so reusing it would replay a finished download on « Réessayer ».
    final events = OtaUpdate().execute(
      apk.downloadUrl,
      destinationFilename: _fileName,
      sha256checksum: apk.sha256,
    );
    await for (final event in events) {
      final step = progressFor(event.status, event.value);
      if (step == null) return;
      yield step;
    }
  }

  /// Maps a plugin event to a step: `null` once the work is over, an
  /// [UpdateException] thrown for an error status.
  static InstallProgress? progressFor(OtaStatus status, String? value) {
    switch (status) {
      case OtaStatus.DOWNLOADING:
        final percent = int.tryParse(value ?? '');
        return InstallDownloading(percent?.clamp(0, 100));
      case OtaStatus.INSTALLING:
        return const InstallHandedOff();
      case OtaStatus.INSTALLATION_DONE:
        return null;
      case OtaStatus.DOWNLOAD_ERROR:
      case OtaStatus.CANCELED:
        throw const UpdateException(UpdateException.downloadFailed);
      case OtaStatus.CHECKSUM_ERROR:
        throw const UpdateException(UpdateException.checksumFailed);
      case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
        throw const UpdateException(UpdateException.permissionDenied);
      case OtaStatus.INSTALLATION_ERROR:
        throw const UpdateException(UpdateException.installFailed);
      case OtaStatus.ALREADY_RUNNING_ERROR:
      case OtaStatus.INTERNAL_ERROR:
        throw const UpdateException(UpdateException.unknown);
    }
  }
}
