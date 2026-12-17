import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/app_button.dart';
import '../auth_controller.dart';

/// Size of the logo drawn before each sign-in button's label.
const double _logoSize = 20;

/// « Continuer avec Google », with Google's multicolour "G".
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({super.key, this.isLoading = false});

  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return AppSecondaryButton(
      label: 'Continuer avec Google',
      isLoading: isLoading,
      leading: SvgPicture.asset(
        'assets/icons/google_g.svg',
        width: _logoSize,
        height: _logoSize,
      ),
      onPressed: () => startSocialSignIn(context, SocialProvider.google),
    );
  }
}

/// « Continuer avec Apple », with the Apple logo in the label's colour.
class AppleSignInButton extends StatelessWidget {
  const AppleSignInButton({super.key, this.isLoading = false});

  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return AppSecondaryButton(
      label: 'Continuer avec Apple',
      isLoading: isLoading,
      leading: const Icon(Icons.apple, size: _logoSize + 4),
      onPressed: () => startSocialSignIn(context, SocialProvider.apple),
    );
  }
}

/// Signs in with [provider], natively when the device offers it and through
/// the browser otherwise, reporting a failure in a snack bar.
///
/// Either way the session shows up on `AuthController.session` (straight from
/// the native sheet, or later through the deep link), and `AuthGate` takes it
/// from there. Closing the native sheet shows nothing.
Future<void> startSocialSignIn(
  BuildContext context,
  SocialProvider provider,
) async {
  final auth = context.read<AuthController>();
  final messenger = ScaffoldMessenger.of(context);
  final ok = await auth.signInWithProvider(provider);
  if (ok) return;

  messenger.showSnackBar(SnackBar(content: Text(authErrorMessage(auth.error))));
}

/// Notice shown while an address waits for its emailed confirmation link, so
/// the user is not left wondering why signing in fails.
///
/// The link can be requested again from here: confirmation tokens are rotated
/// on every send and single-use, so a lost or prefetched email is routine and
/// the dashboard should not be the only way out. A failed resend is left to the
/// page's inline error text, which reports the rate limit in French.
class ConfirmationNotice extends StatelessWidget {
  const ConfirmationNotice({super.key});

  Future<void> _resend(BuildContext context) async {
    final auth = context.read<AuthController>();
    final messenger = ScaffoldMessenger.of(context);
    final sent = await auth.resendConfirmationEmail();
    if (!sent) return;

    messenger.showSnackBar(
      const SnackBar(content: Text('Nouvel e-mail de confirmation envoyé.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final color = context.colors.successColor;
    final address = auth.pendingConfirmationEmail;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.mark_email_unread_outlined, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  address == null
                      ? 'Ce compte attend d\'être activé. Ouvrez le lien de '
                            'confirmation reçu par e-mail.'
                      : 'Ce compte attend d\'être activé. Ouvrez le lien de '
                            'confirmation envoyé à $address.',
                  style: context.textStyles.bodyTextStyle.copyWith(
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: auth.isLoading ? null : () => _resend(context),
              style: TextButton.styleFrom(foregroundColor: color),
              child: const Text('Renvoyer l\'e-mail'),
            ),
          ),
        ],
      ),
    );
  }
}

/// The address the email step settled on, with « Modifier » to go back and
/// type another one.
class EmailSummary extends StatelessWidget {
  const EmailSummary({super.key, required this.email, this.onChange});

  final String email;

  /// Called by « Modifier »; the link is hidden when null.
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(
        color: colors.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.borderColor),
      ),
      child: Row(
        children: [
          Icon(Icons.mail_outline, size: 20, color: colors.secondaryTextColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              email,
              overflow: TextOverflow.ellipsis,
              style: context.textStyles.bodyTextStyle.copyWith(
                color: colors.primaryTextColor,
              ),
            ),
          ),
          if (onChange != null)
            TextButton(
              onPressed: onChange,
              style: TextButton.styleFrom(foregroundColor: colors.accentColor),
              child: const Text('Modifier'),
            ),
        ],
      ),
    );
  }
}
