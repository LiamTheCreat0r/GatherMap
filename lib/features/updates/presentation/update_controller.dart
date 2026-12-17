import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/logging/logs.dart';
import '../../../core/state/base_controller.dart';
import '../domain/app_release.dart';
import '../domain/update_exception.dart';
import '../domain/update_installer.dart';
import '../domain/update_repository.dart';
import '../domain/update_rules.dart';

/// What [UpdateController.check] found.
enum UpdateCheckResult {
  /// The installed build is the latest one.
  upToDate,

  /// A newer build exists: the app is blocked until it is installed.
  updateRequired,

  /// The check could not finish (offline, rate limit, no APK for this
  /// device…). Nothing is blocked.
  failed,

  /// This build never checks (debug, iOS, web, local release builds).
  disabled,
}

/// Where the mandatory update stands once one is required.
enum UpdatePhase {
  /// Waiting for « Mettre à jour ».
  idle,

  /// The APK is downloading.
  downloading,

  /// Android's installer is on screen.
  installing,

  /// The last attempt failed; [UpdateController.installError] says why.
  failed,
}

/// Checks GitHub for a newer CI build and installs it.
///
/// An update is mandatory: once [isRequired], `UpdateGate` shows the
/// « Mise à jour requise » screen over the whole app and nothing dismisses it.
/// A failed check never blocks. Constructing it performs no I/O.
class UpdateController extends BaseController {
  /// [installedBuild] is the CI run number of the running build, `null` to
  /// disable every check (see `BuildInfo.updatableBuildNumber`).
  UpdateController(
    this._repository,
    this._installer, {
    required int? installedBuild,
    DateTime Function()? now,
  }) : _installedBuild = installedBuild,
       _now = now ?? DateTime.now;

  static final _log = Logs.forClass('UpdateController');

  final UpdateRepository _repository;
  final UpdateInstaller _installer;
  final int? _installedBuild;
  final DateTime Function() _now;

  AppUpdate? _available;
  UpdatePhase _phase = UpdatePhase.idle;
  int? _percent;
  String? _installError;
  DateTime? _lastCheck;
  Future<UpdateCheckResult>? _inFlight;

  /// False for builds that never check; the settings row is hidden then.
  bool get isEnabled => _installedBuild != null;

  /// The running build's CI run number, when [isEnabled].
  int? get installedBuild => _installedBuild;

  /// The newer build to install, once a check found one.
  AppUpdate? get available => _available;

  /// True once a newer build exists: the app stays blocked until it is
  /// installed (which restarts the app).
  bool get isRequired => _available != null;

  UpdatePhase get phase => _phase;

  /// Download progress, 0–100, or `null` while unknown.
  int? get downloadPercent => _percent;

  /// Why the last install attempt failed, in French.
  String? get installError => _installError;

  /// Looks for a newer build.
  ///
  /// Without [force], does nothing when the last successful check is less
  /// than [UpdateRules.checkInterval] old (coming back to the app); launching
  /// and « Rechercher une mise à jour » force it. Never throws.
  Future<UpdateCheckResult> check({bool force = false}) {
    if (!isEnabled) return Future.value(UpdateCheckResult.disabled);
    if (_phase == UpdatePhase.downloading || _phase == UpdatePhase.installing) {
      return Future.value(UpdateCheckResult.updateRequired);
    }
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;
    if (!force && !UpdateRules.isDue(_lastCheck, _now())) {
      return Future.value(
        isRequired
            ? UpdateCheckResult.updateRequired
            : UpdateCheckResult.upToDate,
      );
    }
    return _inFlight = _check().whenComplete(() => _inFlight = null);
  }

  Future<UpdateCheckResult> _check() async {
    final installed = _installedBuild!;
    final outcome = await runQuery(() async {
      try {
        return (update: await _findUpdate(installed));
      } on Object catch (error, stack) {
        _log.warning('Update check failed', error, stack);
        rethrow;
      }
    });
    if (outcome == null) return UpdateCheckResult.failed;

    _lastCheck = _now();
    final update = outcome.update;
    if (update == null) {
      // Only reachable if the latest release went backwards (one deleted).
      if (_available != null) {
        _available = null;
        _phase = UpdatePhase.idle;
        _installError = null;
        notifySafely();
      }
      return UpdateCheckResult.upToDate;
    }
    if (_available?.buildNumber != update.buildNumber) {
      _available = update;
      _phase = UpdatePhase.idle;
      _percent = null;
      _installError = null;
      notifySafely();
    }
    return UpdateCheckResult.updateRequired;
  }

  /// The update to install, `null` when [installed] is the latest build.
  Future<AppUpdate?> _findUpdate(int installed) async {
    final release = await _repository.fetchLatest();
    if (release == null) {
      throw const UpdateCheckFailure('The latest release is not a CI build');
    }
    if (!UpdateRules.isNewer(
      latest: release.buildNumber,
      installed: installed,
    )) {
      return null;
    }
    final abi = await _installer.deviceAbi();
    final apk = UpdateRules.apkFor(release.apks, abi);
    if (apk == null) {
      throw UpdateCheckFailure(
        'build-${release.buildNumber} has no APK for ${abi ?? 'this device'}',
      );
    }
    return AppUpdate(buildNumber: release.buildNumber, apk: apk);
  }

  /// Downloads the required build and opens Android's installer. Failures
  /// land in [installError] with [phase] [UpdatePhase.failed]; never throws.
  Future<void> install() async {
    final update = _available;
    if (update == null) return;
    if (_phase == UpdatePhase.downloading || _phase == UpdatePhase.installing) {
      return;
    }

    _phase = UpdatePhase.downloading;
    _percent = null;
    _installError = null;
    notifySafely();

    try {
      await for (final step in _installer.install(update.apk)) {
        switch (step) {
          case InstallDownloading(:final percent):
            _percent = percent;
          case InstallHandedOff():
            _phase = UpdatePhase.installing;
        }
        notifySafely();
      }
      if (_phase == UpdatePhase.downloading) {
        _failInstall(UpdateException.unknown);
      }
    } on UpdateException catch (error) {
      _log.warning('Update install failed: ${error.message}');
      _failInstall(error.message);
    } on Object catch (error, stack) {
      _log.warning('Update install failed', error, stack);
      _failInstall(UpdateException.unknown);
    }
  }

  /// Called when the user comes back to the app. A successful install
  /// replaces the app, so coming back while [UpdatePhase.installing] means
  /// Android's installer was dismissed (or the permission refused).
  void returnedToApp() {
    if (_phase != UpdatePhase.installing) return;
    _failInstall(UpdateException.installNotFinished);
  }

  void _failInstall(String message) {
    _phase = UpdatePhase.failed;
    _installError = message;
    notifySafely();
  }

  /// Puts a required update in place without a check, for widget tests.
  @visibleForTesting
  void setAvailableForTest(AppUpdate? update) {
    _available = update;
    _phase = UpdatePhase.idle;
    _installError = null;
    notifySafely();
  }
}
