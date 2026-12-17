import 'app_release.dart';

/// The pure rules behind the update check.
abstract final class UpdateRules {
  /// How often coming back to the app checks again. Launching the app and
  /// « Rechercher une mise à jour » always check.
  static const Duration checkInterval = Duration(hours: 1);

  static final RegExp _tag = RegExp(r'^build-(\d+)$');
  static final RegExp _digest = RegExp(r'^sha256:([0-9a-fA-F]{64})$');

  /// The CI run number in a `build-<N>` release tag, or `null` for any other
  /// tag (a hand-made release, say), which the app ignores.
  static int? buildFromTag(String tag) {
    final match = _tag.firstMatch(tag.trim());
    if (match == null) return null;
    final value = int.tryParse(match.group(1)!);
    return value != null && value > 0 ? value : null;
  }

  /// True when [latest] must replace [installed].
  static bool isNewer({required int latest, required int installed}) =>
      latest > installed;

  /// The hex SHA-256 in a GitHub asset `digest` (`sha256:<64 hex>`), lower
  /// case, or `null` when there is none or it is in another form.
  static String? sha256FromDigest(Object? digest) {
    if (digest is! String) return null;
    final match = _digest.firstMatch(digest.trim());
    return match?.group(1)!.toLowerCase();
  }

  /// The APK built for [abi] (`arm64-v8a`, `armeabi-v7a`, `x86_64`), as named
  /// by `flutter build apk --split-per-abi`: `…-<abi>.apk`. `null` when the
  /// release has none for this device.
  static ReleaseApk? apkFor(List<ReleaseApk> apks, String? abi) {
    final wanted = abi?.trim();
    if (wanted == null || wanted.isEmpty) return null;
    for (final apk in apks) {
      if (apk.name.endsWith('-$wanted.apk')) return apk;
    }
    return null;
  }

  /// Whether coming back to the app should check again: never checked yet,
  /// or the last successful check is at least [checkInterval] old.
  static bool isDue(DateTime? lastCheck, DateTime now) =>
      lastCheck == null || now.difference(lastCheck) >= checkInterval;
}
