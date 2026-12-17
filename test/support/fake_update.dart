import 'dart:async';

import 'package:gathermap/features/updates/domain/app_release.dart';
import 'package:gathermap/features/updates/domain/update_installer.dart';
import 'package:gathermap/features/updates/domain/update_repository.dart';

/// The APKs of a `build-<build>` release, one per ABI, as CI names them.
List<ReleaseApk> releaseApks(int build) => [
  for (final abi in const ['arm64-v8a', 'armeabi-v7a', 'x86_64'])
    ReleaseApk(
      name: 'gathermap-1.0.0-build-$build-$abi.apk',
      downloadUrl: 'https://example.test/build-$build-$abi.apk',
      sha256: 'a' * 64,
    ),
];

/// An in-memory [UpdateRepository]: [latest] is the answer, [error] (when
/// set) is thrown instead. [calls] counts the requests.
class FakeUpdateRepository implements UpdateRepository {
  FakeUpdateRepository({this.latest, this.error});

  AppRelease? latest;
  Object? error;
  int calls = 0;

  /// Completes each request when set; lets tests hold a check in flight.
  Completer<void>? gate;

  /// Publishes `build-<build>` with an APK per ABI.
  void publish(int build) =>
      latest = AppRelease(buildNumber: build, apks: releaseApks(build));

  @override
  Future<AppRelease?> fetchLatest() async {
    calls++;
    await gate?.future;
    final failure = error;
    if (failure != null) throw failure;
    return latest;
  }
}

/// An [UpdateInstaller] whose steps the test drives through [steps].
class FakeUpdateInstaller implements UpdateInstaller {
  FakeUpdateInstaller({this.abi = 'arm64-v8a'});

  String? abi;

  /// The APKs [install] was called with, in order.
  final List<ReleaseApk> installed = [];

  StreamController<InstallProgress>? _steps;

  /// The running install's steps: `add` a step, `addError` a failure,
  /// `close` to end it.
  StreamController<InstallProgress> get steps => _steps!;

  @override
  Future<String?> deviceAbi() async => abi;

  @override
  Stream<InstallProgress> install(ReleaseApk apk) {
    installed.add(apk);
    final controller = StreamController<InstallProgress>();
    _steps = controller;
    return controller.stream;
  }
}
