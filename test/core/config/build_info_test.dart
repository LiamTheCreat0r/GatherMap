import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/config/build_info.dart';

void main() {
  test('reads a positive BUILD_NUMBER define', () {
    expect(BuildInfo.parseBuildNumber('154'), 154);
    expect(BuildInfo.parseBuildNumber(' 7 '), 7);
  });

  test('anything else is no CI build', () {
    for (final raw in ['', 'abc', '0', '-3', '1.5']) {
      expect(BuildInfo.parseBuildNumber(raw), isNull, reason: raw);
    }
  });

  test('tests run as a debug build, which never checks for updates', () {
    expect(BuildInfo.isAndroidRelease, isFalse);
    expect(BuildInfo.updatableBuildNumber, isNull);
  });
}
