import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/page_header.dart';
import '../../onboarding/presentation/widgets/onboarding_progress.dart';
import 'auth_controller.dart';
import 'auth_validators.dart';

/// Account creation: step 1 of the [OnboardingProgress] flow.
///
/// Only the credentials are asked here. The names, username and the rest of
/// the profile are collected by `OnboardingFlow`, which the gate shows as soon
/// as the new session lands — so the user is signed in straight away and the
/// bar simply carries on to step 2.
class SignUpPage extends StatefulWidget {
  const SignUpPage({super.key});

  @override
  State<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends State<SignUpPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  Future<void> _signUp() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    final auth = context.read<AuthController>();
    final created = await auth.signUp(
      email: _emailController.text.trim(),
      password: _passwordController.text,
    );
    if (!mounted || !created) return;

    // Back to the gate. With email confirmation off (the project's setting)
    // Supabase returned a session, so the gate already shows onboarding at
    // step 2; with it on, the login screen shows its "confirm your email"
    // notice instead.
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final colors = context.colors;
    final textStyles = context.textStyles;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: Column(
        children: [
          PageHeader(
            title: 'Créer un compte',
            leading: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              tooltip: 'Retour',
              icon: const Icon(Icons.arrow_back, color: Colors.white),
            ),
          ),
          const OnboardingProgress(step: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Bienvenue !',
                        style: textStyles.mainTitleStyle.copyWith(
                          color: colors.primaryTextColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Une adresse e-mail et un mot de passe pour commencer. '
                        'Votre profil vient juste après.',
                        style: textStyles.bodyTextStyle.copyWith(
                          color: colors.secondaryTextColor,
                        ),
                      ),
                      const SizedBox(height: 24),
                      AppTextField(
                        controller: _emailController,
                        label: 'Adresse e-mail',
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        validator: validateEmail,
                        enabled: !auth.isLoading,
                      ),
                      const SizedBox(height: 16),
                      AppTextField(
                        controller: _passwordController,
                        label: 'Mot de passe',
                        hint: 'Au moins $kMinPasswordLength caractères',
                        obscureText: true,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.newPassword],
                        validator: validatePassword,
                        enabled: !auth.isLoading,
                      ),
                      const SizedBox(height: 16),
                      AppTextField(
                        controller: _confirmationController,
                        label: 'Confirmer le mot de passe',
                        obscureText: true,
                        textInputAction: TextInputAction.done,
                        validator: validatePasswordConfirmation(
                          _passwordController,
                        ),
                        enabled: !auth.isLoading,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppErrorText(
                    message: auth.hasError
                        ? authErrorMessage(auth.error)
                        : null,
                  ),
                  const SizedBox(height: 16),
                  AppPrimaryButton(
                    label: 'Créer mon compte',
                    isLoading: auth.isLoading,
                    onPressed: _signUp,
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: auth.isLoading
                        ? null
                        : () => Navigator.of(context).maybePop(),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.secondaryTextColor,
                    ),
                    child: const Text('J\'ai déjà un compte'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
