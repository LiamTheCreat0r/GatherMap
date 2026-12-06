import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/page_header.dart';
import '../../auth/presentation/auth_controller.dart';
import 'widgets/about_footer.dart';

/// The account's secondary options, opened from the gear on the account page.
///
/// Pushed as `AppRoutes.settings`, which hides the bottom navigation.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.loadVersion});

  /// Passed through to [AboutFooter]; tests have no package_info channel.
  final VersionLoader? loadVersion;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _signingOut = false;
  String? _signOutError;

  /// Not built yet: says so rather than doing nothing on tap.
  void _comingSoon() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Bientôt disponible')));
  }

  Future<void> _signOut() async {
    final auth = context.read<AuthController>();
    setState(() {
      _signingOut = true;
      _signOutError = null;
    });
    await auth.signOut();
    if (!mounted) return;

    if (auth.isSignedIn) {
      setState(() {
        _signingOut = false;
        _signOutError = auth.error;
      });
      return;
    }
    // The gate under the shell now shows the login page; this route sits on
    // top of it, so clear the way back down.
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: Column(
        children: [
          PageHeader(
            title: 'Paramètres',
            leading: IconButton(
              tooltip: 'Retour',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back, color: Colors.white),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                _SettingsItem(
                  icon: Icons.notifications_none,
                  title: 'Notifications',
                  onTap: _comingSoon,
                ),
                _SettingsItem(
                  icon: Icons.lock_outline,
                  title: 'Confidentialité',
                  onTap: _comingSoon,
                ),
                _SettingsItem(
                  icon: Icons.help_outline,
                  title: 'Aide',
                  onTap: _comingSoon,
                ),
                const SizedBox(height: 12),
                _SettingsItem(
                  icon: Icons.logout,
                  title: 'Se déconnecter',
                  color: colors.dangerColor,
                  showChevron: false,
                  onTap: _signingOut ? null : _signOut,
                ),
                AppErrorText(message: _signOutError),
                const SizedBox(height: 32),
                AboutFooter(loadVersion: widget.loadVersion),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One row of the settings list.
class _SettingsItem extends StatelessWidget {
  const _SettingsItem({
    required this.icon,
    required this.title,
    required this.onTap,
    this.color,
    this.showChevron = true,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onTap;

  /// Defaults to the primary text colour.
  final Color? color;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = color ?? colors.primaryTextColor;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(
          children: [
            Icon(icon, color: foreground, size: 22),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                title,
                style: context.textStyles.subTitleStyle.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (showChevron)
              Icon(Icons.chevron_right, color: colors.secondaryTextColor),
          ],
        ),
      ),
    );
  }
}
