import 'package:flutter/foundation.dart';

/// What the build itself knows about where it came from.
///
/// CI passes the run number twice: `--build-number=N` (the Android
/// `versionCode`) and `--dart-define=BUILD_NUMBER=N` (read here). The
/// `versionCode` cannot be trusted to give `N` back: `--split-per-abi` turns it
/// into `abi × 1000 + N` (2154 for build 154 on arm64), and `package_info_plus`
/// reports that. The define is the one the app compares with the
/// `build-<N>` release tags.
abstract final class BuildInfo {
  /// The CI run number this build was made from, or `null` for a local build
  /// (`flutter run`, a local `flutter build`), which has no `BUILD_NUMBER`.
  static int? get ciBuildNumber => parseBuildNumber(_buildNumberDefine);

  static const String _buildNumberDefine = String.fromEnvironment(
    'BUILD_NUMBER',
  );

  /// Parses a `BUILD_NUMBER` define: a positive integer, anything else is
  /// `null`.
  @visibleForTesting
  static int? parseBuildNumber(String raw) {
    final value = int.tryParse(raw.trim());
    return value != null && value > 0 ? value : null;
  }

  /// True for a release build running on Android: the only kind that can
  /// install an APK over itself.
  static bool get isAndroidRelease =>
      kReleaseMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;

  /// The build number the update check compares with the latest release, or
  /// `null` when this build must never check: debug and profile builds, iOS,
  /// web, and local release builds (signed differently, so the CI APK could
  /// not be installed over them anyway).
  static int? get updatableBuildNumber =>
      isAndroidRelease ? ciBuildNumber : null;
}
