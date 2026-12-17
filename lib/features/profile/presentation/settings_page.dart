import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/page_header.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../notifications/domain/push_messaging.dart';
import '../../notifications/presentation/push_controller.dart';
import '../../updates/presentation/update_controller.dart';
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
  bool _deleting = false;
  String? _deleteError;

  /// Not built yet: says so rather than doing nothing on tap.
  void _comingSoon() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Bientôt disponible')));
  }

  /// « Notifications »: asks for the permission when it is not granted. Once
  /// refused for good, only the system settings can turn them back on.
  Future<void> _notifications(PushController? push) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String message) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

    if (push == null || !push.isAvailable) {
      say('Les notifications ne sont pas disponibles sur cet appareil.');
      return;
    }
    if (push.isEnabled) {
      say(
        'Les notifications sont activées. Vous pouvez les couper dans les '
        'réglages Android.',
      );
      return;
    }
    final permission = await push.enable();
    if (!mounted) return;
    say(
      permission == PushPermission.granted
          ? 'Notifications activées.'
          : 'Autorisez les notifications de Gathermap dans les réglages '
                'Android.',
    );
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

  /// « Rechercher une mise à jour »: a newer build takes over the whole app
  /// through `UpdateGate`, so only the other outcomes need saying here.
  Future<void> _checkForUpdate(UpdateController updates) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await updates.check(force: true);
    final message = switch (result) {
      UpdateCheckResult.upToDate => 'Gathermap est à jour.',
      UpdateCheckResult.failed =>
        'Impossible de vérifier les mises à jour. Réessayez plus tard.',
      UpdateCheckResult.updateRequired || UpdateCheckResult.disabled => null,
    };
    if (message == null || !mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Asks for confirmation, then deletes the account for good. On success the
  /// gate under the shell shows the login page, so the way back is cleared.
  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const DeleteAccountDialog(),
    );
    if (confirmed != true || !mounted) return;

    final auth = context.read<AuthController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() {
      _deleting = true;
      _deleteError = null;
    });
    final deleted = await auth.deleteAccount();
    if (!mounted) return;

    if (!deleted) {
      setState(() {
        _deleting = false;
        _deleteError = auth.error ?? 'La suppression a échoué.';
      });
      return;
    }
    navigator.popUntil((route) => route.isFirst);
    messenger?.showSnackBar(
      const SnackBar(content: Text('Votre compte a été supprimé.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Absent from scopes that do not provide it (some tests); hidden for
    // builds that never check (debug, iOS, web, local release builds).
    final updates = context.watch<UpdateController?>();
    final push = context.watch<PushController?>();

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
                  key: const ValueKey('settings-notifications'),
                  icon: Icons.notifications_none,
                  title: 'Notifications',
                  value: push != null && push.isAvailable
                      ? (push.isEnabled ? 'Activées' : 'Désactivées')
                      : null,
                  onTap: () => _notifications(push),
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
                if (updates != null && updates.isEnabled)
                  _SettingsItem(
                    key: const ValueKey('settings-check-update'),
                    icon: Icons.system_update_outlined,
                    title: updates.isLoading
                        ? 'Recherche en cours…'
                        : 'Rechercher une mise à jour',
                    showChevron: false,
                    onTap: updates.isLoading
                        ? null
                        : () => _checkForUpdate(updates),
                  ),
                const SizedBox(height: 12),
                _SettingsItem(
                  icon: Icons.logout,
                  title: 'Se déconnecter',
                  color: colors.dangerColor,
                  showChevron: false,
                  onTap: _signingOut || _deleting ? null : _signOut,
                ),
                AppErrorText(message: _signOutError),
                _SettingsItem(
                  key: const ValueKey('settings-delete-account'),
                  icon: Icons.delete_forever_outlined,
                  title: _deleting
                      ? 'Suppression en cours…'
                      : 'Supprimer mon compte',
                  color: colors.dangerColor,
                  showChevron: false,
                  onTap: _signingOut || _deleting ? null : _deleteAccount,
                ),
                AppErrorText(message: _deleteError),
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
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.color,
    this.showChevron = true,
    this.value,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onTap;

  /// Current state, shown on the right (« Activées »).
  final String? value;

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
            if (value case final value?)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  value,
                  style: context.textStyles.subTitleStyle.copyWith(
                    color: colors.secondaryTextColor,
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

/// Confirms the deletion of the account: the user types [confirmationWord]
/// before the red button unlocks. Pops `true` to go ahead.
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key});

  /// What the user types to confirm, case and surrounding spaces ignored.
  static const String confirmationWord = 'SUPPRIMER';

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _controller = TextEditingController();

  bool get _confirmed =>
      _controller.text.trim().toUpperCase() ==
      DeleteAccountDialog.confirmationWord;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AlertDialog(
      title: const Text('Supprimer mon compte ?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Votre profil, vos événements, vos cercles, vos amis et vos '
            'messages seront effacés définitivement. Cette action est '
            'irréversible.',
          ),
          const SizedBox(height: 16),
          const Text(
            'Tapez ${DeleteAccountDialog.confirmationWord} pour confirmer.',
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('delete-account-confirmation'),
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              hintText: DeleteAccountDialog.confirmationWord,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Annuler'),
        ),
        TextButton(
          key: const ValueKey('delete-account-confirm'),
          onPressed: _confirmed ? () => Navigator.of(context).pop(true) : null,
          style: TextButton.styleFrom(foregroundColor: colors.dangerColor),
          child: const Text('Supprimer'),
        ),
      ],
    );
  }
}
