import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/updates/domain/update_exception.dart';
import 'package:gathermap/features/updates/domain/update_installer.dart';
import 'package:gathermap/features/updates/presentation/update_controller.dart';

import '../../../support/fake_update.dart';

void main() {
  late FakeUpdateRepository repository;
  late FakeUpdateInstaller installer;
  late DateTime now;

  setUp(() {
    repository = FakeUpdateRepository();
    installer = FakeUpdateInstaller();
    now = DateTime(2026, 12, 17, 12);
  });

  UpdateController controller({int? installedBuild = 154}) => UpdateController(
    repository,
    installer,
    installedBuild: installedBuild,
    now: () => now,
  );

  group('check', () {
    test('a build without a CI number never checks', () async {
      final updates = controller(installedBuild: null);
      repository.publish(200);

      expect(updates.isEnabled, isFalse);
      expect(await updates.check(force: true), UpdateCheckResult.disabled);
      expect(repository.calls, 0);
      expect(updates.isRequired, isFalse);
    });

    test('the latest build installed is up to date', () async {
      final updates = controller();
      repository.publish(154);

      expect(await updates.check(), UpdateCheckResult.upToDate);
      expect(updates.isRequired, isFalse);
      expect(updates.hasError, isFalse);
    });

    test("a newer build is required, with this device's APK", () async {
      final updates = controller();
      installer.abi = 'armeabi-v7a';
      repository.publish(155);
      var notified = 0;
      updates.addListener(() => notified++);

      expect(await updates.check(), UpdateCheckResult.updateRequired);
      expect(updates.isRequired, isTrue);
      expect(updates.available!.buildNumber, 155);
      expect(
        updates.available!.apk.name,
        'gathermap-1.0.0-build-155-armeabi-v7a.apk',
      );
      expect(updates.phase, UpdatePhase.idle);
      expect(notified, greaterThan(0));
    });

    test('a failed check blocks nothing', () async {
      final updates = controller();
      repository.error = Exception('offline');

      expect(await updates.check(), UpdateCheckResult.failed);
      expect(updates.isRequired, isFalse);
    });

    test('a latest release that is not a CI build blocks nothing', () async {
      final updates = controller();
      repository.latest = null;

      expect(await updates.check(), UpdateCheckResult.failed);
      expect(updates.isRequired, isFalse);
    });

    test('a release without an APK for this device blocks nothing', () async {
      final updates = controller();
      installer.abi = 'x86';
      repository.publish(155);

      expect(await updates.check(), UpdateCheckResult.failed);
      expect(updates.isRequired, isFalse);
    });

    test('an unknown ABI blocks nothing', () async {
      final updates = controller();
      installer.abi = null;
      repository.publish(155);

      expect(await updates.check(), UpdateCheckResult.failed);
      expect(updates.isRequired, isFalse);
    });

    test('checks again at most once an hour unless forced', () async {
      final updates = controller();
      repository.publish(154);
      await updates.check();

      now = now.add(const Duration(minutes: 59));
      expect(await updates.check(), UpdateCheckResult.upToDate);
      expect(repository.calls, 1);

      expect(await updates.check(force: true), UpdateCheckResult.upToDate);
      expect(repository.calls, 2);

      now = now.add(const Duration(hours: 1));
      await updates.check();
      expect(repository.calls, 3);
    });

    test('a failed check does not start the hour', () async {
      final updates = controller();
      repository.error = Exception('offline');
      await updates.check();

      repository
        ..error = null
        ..publish(155);
      expect(await updates.check(), UpdateCheckResult.updateRequired);
      expect(repository.calls, 2);
    });

    test('checks asked while one runs share it', () async {
      final updates = controller();
      repository
        ..publish(155)
        ..gate = Completer<void>();

      final first = updates.check(force: true);
      final second = updates.check(force: true);
      repository.gate!.complete();

      expect(await first, UpdateCheckResult.updateRequired);
      expect(await second, UpdateCheckResult.updateRequired);
      expect(repository.calls, 1);
    });

    test('an even newer build replaces the one shown', () async {
      final updates = controller();
      repository.publish(155);
      await updates.check();

      repository.publish(156);
      await updates.check(force: true);

      expect(updates.available!.buildNumber, 156);
    });
  });

  group('install', () {
    Future<UpdateController> required() async {
      final updates = controller();
      repository.publish(155);
      await updates.check();
      return updates;
    }

    test('downloads the APK, then hands it to Android', () async {
      final updates = await required();

      final done = updates.install();
      await pumpEventQueue();
      expect(updates.phase, UpdatePhase.downloading);
      expect(updates.downloadPercent, isNull);
      expect(installer.installed.single, updates.available!.apk);

      installer.steps.add(const InstallDownloading(40));
      await pumpEventQueue();
      expect(updates.downloadPercent, 40);

      installer.steps.add(const InstallHandedOff());
      await installer.steps.close();
      await done;
      expect(updates.phase, UpdatePhase.installing);
      expect(updates.installError, isNull);
      expect(updates.isRequired, isTrue);
    });

    test('a failure shows its message and allows a retry', () async {
      final updates = await required();

      final done = updates.install();
      await pumpEventQueue();
      installer.steps.addError(
        const UpdateException(UpdateException.checksumFailed),
      );
      await done;

      expect(updates.phase, UpdatePhase.failed);
      expect(updates.installError, UpdateException.checksumFailed);

      final retry = updates.install();
      await pumpEventQueue();
      expect(updates.phase, UpdatePhase.downloading);
      expect(updates.installError, isNull);
      expect(installer.installed, hasLength(2));
      installer.steps.add(const InstallHandedOff());
      await installer.steps.close();
      await retry;
      expect(updates.phase, UpdatePhase.installing);
    });

    test('an unexpected failure gets the generic message', () async {
      final updates = await required();

      final done = updates.install();
      await pumpEventQueue();
      installer.steps.addError(StateError('plugin'));
      await done;

      expect(updates.phase, UpdatePhase.failed);
      expect(updates.installError, UpdateException.unknown);
    });

    test('a download that stops without the installer failed', () async {
      final updates = await required();

      final done = updates.install();
      await pumpEventQueue();
      await installer.steps.close();
      await done;

      expect(updates.phase, UpdatePhase.failed);
      expect(updates.installError, UpdateException.unknown);
    });

    test('tapping again while it runs starts nothing', () async {
      final updates = await required();

      unawaited(updates.install());
      await pumpEventQueue();
      await updates.install();

      expect(installer.installed, hasLength(1));
    });

    test('no checks while the update is under way', () async {
      final updates = await required();

      unawaited(updates.install());
      await pumpEventQueue();

      expect(
        await updates.check(force: true),
        UpdateCheckResult.updateRequired,
      );
      expect(repository.calls, 1);
    });

    test('does nothing without a required update', () async {
      final updates = controller();

      await updates.install();

      expect(installer.installed, isEmpty);
      expect(updates.phase, UpdatePhase.idle);
    });

    test('coming back from the installer means it was not installed', () async {
      final updates = await required();
      final done = updates.install();
      await pumpEventQueue();
      installer.steps.add(const InstallHandedOff());
      await installer.steps.close();
      await done;

      updates.returnedToApp();

      expect(updates.phase, UpdatePhase.failed);
      expect(updates.installError, UpdateException.installNotFinished);
    });

    test('coming back during the download changes nothing', () async {
      final updates = await required();
      unawaited(updates.install());
      await pumpEventQueue();

      updates.returnedToApp();

      expect(updates.phase, UpdatePhase.downloading);
      expect(updates.installError, isNull);
    });
  });
}
