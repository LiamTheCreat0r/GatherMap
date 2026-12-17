import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/updates/data/github_release_repository.dart';
import 'package:gathermap/features/updates/domain/app_release.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A GitHub `releases/latest` answer.
Map<String, dynamic> _release(String tag, List<Map<String, dynamic>> assets) =>
    {'tag_name': tag, 'name': 'GatherMap 1.0.0', 'assets': assets};

Map<String, dynamic> _asset(String name, {String? digest}) => {
  'name': name,
  'browser_download_url': 'https://github.com/dl/$name',
  'size': 31000000,
  'digest': digest,
};

final _hex = 'ab' * 32;

GitHubReleaseRepository _repository(
  Future<http.Response> Function(http.Request request) handler,
) => GitHubReleaseRepository(client: MockClient(handler));

void main() {
  test('reads the latest release of the public repository', () async {
    late http.Request sent;
    final repository = _repository((request) async {
      sent = request;
      return http.Response(
        jsonEncode(
          _release('build-154', [
            _asset(
              'gathermap-1.0.0-build-154-arm64-v8a.apk',
              digest: 'sha256:$_hex',
            ),
            _asset('gathermap-1.0.0-build-154-x86_64.apk'),
          ]),
        ),
        200,
      );
    });

    final release = await repository.fetchLatest();

    expect(sent.method, 'GET');
    expect(
      sent.url.toString(),
      'https://api.github.com/repos/LiamTheCreat0r/GatherMap/releases/latest',
    );
    expect(sent.headers['Accept'], 'application/vnd.github+json');
    expect(sent.headers.containsKey('Authorization'), isFalse);
    expect(release!.buildNumber, 154);
    expect(release.apks, [
      ReleaseApk(
        name: 'gathermap-1.0.0-build-154-arm64-v8a.apk',
        downloadUrl:
            'https://github.com/dl/gathermap-1.0.0-build-154-arm64-v8a.apk',
        sha256: _hex,
      ),
      const ReleaseApk(
        name: 'gathermap-1.0.0-build-154-x86_64.apk',
        downloadUrl:
            'https://github.com/dl/gathermap-1.0.0-build-154-x86_64.apk',
      ),
    ]);
  });

  test('keeps only the APK assets that have a download link', () {
    final release = GitHubReleaseRepository.releaseFromJson(
      _release('build-3', [
        _asset('notes.txt'),
        {'name': 'gathermap-build-3-arm64-v8a.apk'},
        _asset('gathermap-build-3-arm64-v8a.apk'),
      ]),
    );

    expect(release!.apks.map((apk) => apk.name), [
      'gathermap-build-3-arm64-v8a.apk',
    ]);
  });

  test('a release that is not a CI build is no release', () async {
    final repository = _repository(
      (_) async => http.Response(
        jsonEncode(_release('v2.0.0', [_asset('gathermap.apk')])),
        200,
      ),
    );

    expect(await repository.fetchLatest(), isNull);
  });

  test('a release without assets has no APK', () {
    final release = GitHubReleaseRepository.releaseFromJson({
      'tag_name': 'build-8',
    });

    expect(release!.buildNumber, 8);
    expect(release.apks, isEmpty);
  });

  test('an error status throws (rate limit, no release yet)', () async {
    for (final status in [403, 404, 500]) {
      final repository = _repository(
        (_) async => http.Response('{"message": "nope"}', status),
      );

      await expectLater(
        repository.fetchLatest(),
        throwsA(isA<ReleaseCheckException>()),
        reason: '$status',
      );
    }
  });

  test('an unreadable answer throws', () async {
    for (final body in ['<html>', '[]']) {
      final repository = _repository((_) async => http.Response(body, 200));

      await expectLater(
        repository.fetchLatest(),
        throwsA(isA<ReleaseCheckException>()),
        reason: body,
      );
    }
  });

  test('a request that hangs times out', () async {
    final never = Completer<http.Response>();
    final repository = GitHubReleaseRepository(
      client: MockClient((_) => never.future),
      timeout: const Duration(milliseconds: 10),
    );

    await expectLater(
      repository.fetchLatest(),
      throwsA(isA<TimeoutException>()),
    );
  });
}
