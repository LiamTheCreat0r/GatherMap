import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_logo.dart';
import 'auth_controller.dart';
import 'email_sign_in_page.dart';
import 'widgets/sign_in_buttons.dart';

/// The welcome screen: Google and Apple first, then « Continuer avec
/// l'e-mail ».
///
/// This is the screen the gate shows whenever there is no session, so it is the
/// root of the auth flow: [EmailSignInPage] (and, from it, sign-up and password
/// recovery) is pushed on top of it, and the app itself replaces it once
/// [AuthController] reports a session.
class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  /// Opens the email step, without the failure of an earlier attempt following
  /// the user there or back.
  Future<void> _openEmail(BuildContext context) async {
    final auth = context.read<AuthController>()..clearError();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: AppRoutes.emailSignIn),
        builder: (_) => const EmailSignInPage(),
      ),
    );
    if (!auth.isSignedIn) auth.clearError();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final colors = context.colors;
    final textStyles = context.textStyles;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: AppLogo(size: 96)),
                const SizedBox(height: 12),
                Text(
                  'Gathermap',
                  textAlign: TextAlign.center,
                  style: textStyles.pageTitleStyle.copyWith(
                    color: colors.accentColor,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Retrouvez vos amis, organisez vos sorties.',
                  textAlign: TextAlign.center,
                  style: textStyles.bodyTextStyle.copyWith(
                    color: colors.secondaryTextColor,
                  ),
                ),
                const SizedBox(height: 40),
                GoogleSignInButton(isLoading: auth.isLoading),
                const SizedBox(height: 12),
                AppleSignInButton(isLoading: auth.isLoading),
                const SizedBox(height: 20),
                _OrDivider(color: colors.borderColor),
                const SizedBox(height: 20),
                AppSecondaryButton(
                  label: 'Continuer avec l\'e-mail',
                  leading: const Icon(Icons.mail_outline, size: 22),
                  onPressed: auth.isLoading ? null : () => _openEmail(context),
                ),
                // Only failures raised here: an OAuth launch (also in a snack
                // bar) or a re-sent confirmation link.
                AppErrorText(
                  message: auth.hasError ? authErrorMessage(auth.error) : null,
                ),
                if (auth.awaitingEmailConfirmation) ...[
                  const SizedBox(height: 16),
                  const ConfirmationNotice(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal rule with a centred "ou", separating the providers from the
/// email.
class _OrDivider extends StatelessWidget {
  const _OrDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Divider(color: color)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'ou',
            style: context.textStyles.labelStyle.copyWith(color: color),
          ),
        ),
        Expanded(child: Divider(color: color)),
      ],
    );
  }
}
