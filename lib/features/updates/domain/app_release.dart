/// One APK attached to a GitHub release.
class ReleaseApk {
  const ReleaseApk({
    required this.name,
    required this.downloadUrl,
    this.sha256,
  });

  /// File name, e.g. `gathermap-1.0.0-build-154-arm64-v8a.apk`.
  final String name;

  /// Direct download link (`browser_download_url`).
  final String downloadUrl;

  /// Lower-case hex SHA-256 of the file, or `null` when GitHub gave none.
  final String? sha256;

  @override
  bool operator ==(Object other) =>
      other is ReleaseApk &&
      other.name == name &&
      other.downloadUrl == downloadUrl &&
      other.sha256 == sha256;

  @override
  int get hashCode => Object.hash(name, downloadUrl, sha256);

  @override
  String toString() => 'ReleaseApk($name)';
}

/// The latest build published by CI: release `build-<buildNumber>`.
class AppRelease {
  const AppRelease({required this.buildNumber, required this.apks});

  /// The CI run number, read from the `build-<N>` tag.
  final int buildNumber;

  /// Every `.apk` asset of the release, one per ABI.
  final List<ReleaseApk> apks;
}

/// A release newer than the installed build, with the APK for this device.
class AppUpdate {
  const AppUpdate({required this.buildNumber, required this.apk});

  final int buildNumber;
  final ReleaseApk apk;
}
