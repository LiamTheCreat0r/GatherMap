import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/app_release.dart';
import '../domain/update_repository.dart';
import '../domain/update_rules.dart';

/// Thrown when GitHub does not answer with a readable release.
class ReleaseCheckException implements Exception {
  const ReleaseCheckException(this.message);

  final String message;

  @override
  String toString() => 'ReleaseCheckException: $message';
}

/// Reads the latest CI release from the public GitHub repository, without a
/// token (60 requests an hour per IP, plenty at one check an hour).
///
/// `releases/latest` skips drafts and prereleases; the `apk` job of
/// `.github/workflows/dart.yml` marks each `build-<N>` release as latest.
class GitHubReleaseRepository implements UpdateRepository {
  GitHubReleaseRepository({http.Client? client, Duration? timeout})
    : _client = client ?? http.Client(),
      _timeout = timeout ?? const Duration(seconds: 15);

  static final Uri latestReleaseUri = Uri.https(
    'api.github.com',
    '/repos/LiamTheCreat0r/GatherMap/releases/latest',
  );

  final http.Client _client;
  final Duration _timeout;

  @override
  Future<AppRelease?> fetchLatest() async {
    final response = await _client
        .get(
          latestReleaseUri,
          headers: const {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
          },
        )
        .timeout(_timeout);
    if (response.statusCode != 200) {
      throw ReleaseCheckException('GitHub answered ${response.statusCode}');
    }
    final Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException catch (error) {
      throw ReleaseCheckException('Unreadable release: ${error.message}');
    }
    if (body is! Map<String, dynamic>) {
      throw const ReleaseCheckException('Unexpected release payload');
    }
    return releaseFromJson(body);
  }

  /// Maps a GitHub release to an [AppRelease]; `null` when its tag is not
  /// `build-<N>`. Only `.apk` assets with a download link are kept.
  static AppRelease? releaseFromJson(Map<String, dynamic> json) {
    final tag = json['tag_name'];
    if (tag is! String) return null;
    final build = UpdateRules.buildFromTag(tag);
    if (build == null) return null;

    final assets = json['assets'];
    final apks = <ReleaseApk>[
      if (assets is List)
        for (final asset in assets.whereType<Map<String, dynamic>>())
          ?_apkFromJson(asset),
    ];
    return AppRelease(buildNumber: build, apks: apks);
  }

  static ReleaseApk? _apkFromJson(Map<String, dynamic> asset) {
    final name = asset['name'];
    final url = asset['browser_download_url'];
    if (name is! String || !name.endsWith('.apk')) return null;
    if (url is! String || url.isEmpty) return null;
    return ReleaseApk(
      name: name,
      downloadUrl: url,
      sha256: UpdateRules.sha256FromDigest(asset['digest']),
    );
  }
}
