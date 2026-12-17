import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../../core/config/build_info.dart';
import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/app_logo.dart';

/// Reads the app version, e.g. "1.0.0 (1)".
typedef VersionLoader = Future<String> Function();

/// CI builds show their run number: the platform's build number is the
/// `versionCode`, which `--split-per-abi` turns into `abi × 1000 + N`.
Future<String> _platformVersion() async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version} (${BuildInfo.ciBuildNumber ?? info.buildNumber})';
}

/// Small sign-off at the bottom of the settings page: the mascot, the app name
/// and its version.
///
/// The version is read once; if the platform cannot report it, the line is
/// simply left out.
class AboutFooter extends StatefulWidget {
  const AboutFooter({super.key, VersionLoader? loadVersion})
    : loadVersion = loadVersion ?? _platformVersion;

  /// Seam for tests, which have no package_info platform channel.
  final VersionLoader loadVersion;

  @override
  State<AboutFooter> createState() => _AboutFooterState();
}

class _AboutFooterState extends State<AboutFooter> {
  late final Future<String> _version = widget.loadVersion();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final legend = context.textStyles.legendStyle.copyWith(
      color: colors.secondaryTextColor,
    );

    return SizedBox(
      width: double.infinity,
      child: Column(
        children: [
          const AppLogo(size: 48),
          const SizedBox(height: 8),
          Text('Gathermap', style: legend),
          FutureBuilder<String>(
            future: _version,
            builder: (context, snapshot) {
              final version = snapshot.data;
              if (version == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('Version $version', style: legend),
              );
            },
          ),
        ],
      ),
    );
  }
}
