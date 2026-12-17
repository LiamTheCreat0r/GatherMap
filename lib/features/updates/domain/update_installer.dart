import 'app_release.dart';

/// A step of [UpdateInstaller.install].
sealed class InstallProgress {
  const InstallProgress();
}

/// The APK is downloading; [percent] is `null` until the size is known.
final class InstallDownloading extends InstallProgress {
  const InstallDownloading([this.percent]);

  final int? percent;

  @override
  bool operator ==(Object other) =>
      other is InstallDownloading && other.percent == percent;

  @override
  int get hashCode => percent.hashCode;

  @override
  String toString() => 'InstallDownloading($percent)';
}

/// The APK was downloaded and checked; Android's installer is on screen.
///
/// Nothing more is reported: a successful install replaces the running app,
/// and a refusal just brings the user back to it.
final class InstallHandedOff extends InstallProgress {
  const InstallHandedOff();

  @override
  bool operator ==(Object other) => other is InstallHandedOff;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'InstallHandedOff()';
}

/// Downloads an APK and hands it to the system installer.
abstract interface class UpdateInstaller {
  /// The device's preferred ABI (`arm64-v8a`, …), or `null` if unknown.
  Future<String?> deviceAbi();

  /// Downloads [apk], checks its SHA-256 when known, then opens the system
  /// installer. Fails with an `UpdateException` carrying a French message.
  Stream<InstallProgress> install(ReleaseApk apk);
}
