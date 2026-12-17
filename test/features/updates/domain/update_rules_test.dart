import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/updates/domain/app_release.dart';
import 'package:gathermap/features/updates/domain/update_rules.dart';

void main() {
  group('buildFromTag', () {
    test('reads the run number of a CI tag', () {
      expect(UpdateRules.buildFromTag('build-154'), 154);
      expect(UpdateRules.buildFromTag(' build-7 '), 7);
    });

    test('ignores any other tag', () {
      for (final tag in [
        'v1.0.0',
        'build-',
        'build-abc',
        'build-12-beta',
        'xbuild-12',
        'build-0',
        '',
      ]) {
        expect(UpdateRules.buildFromTag(tag), isNull, reason: tag);
      }
    });
  });

  test('only a higher build number is newer', () {
    expect(UpdateRules.isNewer(latest: 155, installed: 154), isTrue);
    expect(UpdateRules.isNewer(latest: 154, installed: 154), isFalse);
    expect(UpdateRules.isNewer(latest: 153, installed: 154), isFalse);
  });

  group('sha256FromDigest', () {
    final hex = '0123456789abcdef' * 4;

    test('strips the algorithm and lower-cases the hex', () {
      expect(UpdateRules.sha256FromDigest('sha256:$hex'), hex);
      expect(UpdateRules.sha256FromDigest('sha256:${hex.toUpperCase()}'), hex);
    });

    test('gives nothing for a missing or unexpected digest', () {
      for (final digest in <Object?>[
        null,
        42,
        '',
        hex,
        'sha512:$hex',
        'sha256:${hex.substring(1)}',
        'sha256:${'z' * 64}',
      ]) {
        expect(UpdateRules.sha256FromDigest(digest), isNull, reason: '$digest');
      }
    });
  });

  group('apkFor', () {
    ReleaseApk apk(String name) =>
        ReleaseApk(name: name, downloadUrl: 'https://example.test/$name');

    final apks = [
      apk('gathermap-1.0.0-build-9-arm64-v8a.apk'),
      apk('gathermap-1.0.0-build-9-armeabi-v7a.apk'),
      apk('gathermap-1.0.0-build-9-x86_64.apk'),
    ];

    test("picks the APK named after the device's ABI", () {
      expect(UpdateRules.apkFor(apks, 'arm64-v8a'), apks[0]);
      expect(UpdateRules.apkFor(apks, 'armeabi-v7a'), apks[1]);
      expect(UpdateRules.apkFor(apks, 'x86_64'), apks[2]);
    });

    test('gives nothing when the release has no APK for the ABI', () {
      expect(UpdateRules.apkFor(apks, 'x86'), isNull);
      expect(UpdateRules.apkFor(apks, null), isNull);
      expect(UpdateRules.apkFor(apks, ''), isNull);
      expect(
        UpdateRules.apkFor([apk('gathermap-1.0.0-build-9.apk')], 'arm64-v8a'),
        isNull,
      );
    });
  });

  group('isDue', () {
    final now = DateTime(2026, 12, 17, 12);

    test('is due when never checked', () {
      expect(UpdateRules.isDue(null, now), isTrue);
    });

    test('waits an hour after a check', () {
      expect(
        UpdateRules.isDue(now.subtract(const Duration(minutes: 59)), now),
        isFalse,
      );
      expect(
        UpdateRules.isDue(now.subtract(const Duration(hours: 1)), now),
        isTrue,
      );
    });
  });
}
