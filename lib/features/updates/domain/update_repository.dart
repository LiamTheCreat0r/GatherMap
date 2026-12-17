import 'app_release.dart';

/// Where the latest published build is read from.
abstract interface class UpdateRepository {
  /// The latest CI release, or `null` when the latest release is not a CI
  /// build (`build-<N>` tag).
  ///
  /// Throws when it cannot be read (offline, rate limit, unexpected answer).
  Future<AppRelease?> fetchLatest();
}
