import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/page_header.dart';
import 'auth_controller.dart';
import 'auth_validators.dart';
import 'forgot_password_page.dart';
import 'sign_up_page.dart';
import 'widgets/sign_in_buttons.dart';

/// « Continuer avec l'e-mail »: the address first, then whatever it calls for.
///
/// [AuthController.lookupEmail] decides the next step:
///
///  * an account with a password — the password field appears here;
///  * no account — [SignUpPage] opens with the address, as step 1 of the
///    account creation;
///  * a Google or Apple account without a password — a pointer to that
///    provider, since there is no password to type.
///
/// A successful sign-in needs nothing from this page: `AuthGate` closes the
/// auth screens as soon as the session lands.
class EmailSignInPage extends StatefulWidget {
  const EmailSignInPage({super.key});

  @override
  State<EmailSignInPage> createState() => _EmailSignInPageState();
}

class _EmailSignInPageState extends State<EmailSignInPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  /// What the lookup found for [_email]; `null` while the address is still
  /// being typed.
  EmailAccountStatus? _account;

  /// The address [_account] was looked up for.
  String _email = '';

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    final auth = context.read<AuthController>();
    final email = _emailController.text.trim();
    final account = await auth.lookupEmail(email);
    if (!mounted || account == null) return;

    if (account == EmailAccountStatus.none) {
      // This page stays underneath, on the address, so « Modifier » and the
      // back arrow on sign-up both lead back here.
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: AppRoutes.signUp),
          builder: (_) => SignUpPage(email: email),
        ),
      );
      if (mounted && !auth.isSignedIn) auth.clearError();
      return;
    }

    setState(() {
      _email = email;
      _account = account;
    });
  }

  /// Back to the address field, keeping what was typed in it.
  void _changeEmail() {
    context.read<AuthController>().clearError();
    _passwordController.clear();
    setState(() => _account = null);
  }

  Future<void> _signIn() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    await context.read<AuthController>().signIn(
      email: _email,
      password: _passwordController.text,
    );
  }

  Future<void> _forgotPassword() async {
    final auth = context.read<AuthController>()..clearError();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: AppRoutes.forgotPassword),
        builder: (_) => ForgotPasswordPage(initialEmail: _email),
      ),
    );
    if (mounted && !auth.isSignedIn) auth.clearError();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final colors = context.colors;
    final account = _account;
    final onEmailStep = account == null || account == EmailAccountStatus.none;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: Column(
        children: [
          PageHeader(
            title: onEmailStep ? 'Continuer avec l\'e-mail' : 'Connexion',
            leading: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              tooltip: 'Retour',
              icon: const Icon(Icons.arrow_back, color: Colors.white),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  child: switch (account) {
                    // `none` never stays here: sign-up is pushed instead.
                    null || EmailAccountStatus.none => _emailStep(auth),
                    EmailAccountStatus.password => _passwordStep(auth),
                    EmailAccountStatus.google ||
                    EmailAccountStatus.apple => _providerStep(auth, account),
                  },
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
                  if (onEmailStep) ...[
                    const SizedBox(height: 16),
                    AppPrimaryButton(
                      label: 'Continuer',
                      isLoading: auth.isLoading,
                      onPressed: _continue,
                    ),
                  ] else if (account == EmailAccountStatus.password) ...[
                    const SizedBox(height: 16),
                    AppPrimaryButton(
                      label: 'Se connecter',
                      isLoading: auth.isLoading,
                      onPressed: _signIn,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emailStep(AuthController auth) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading(
          title: 'Votre adresse e-mail',
          subtitle:
              'Connectez-vous si vous avez déjà un compte, sinon nous '
              'le créons ensemble.',
        ),
        const SizedBox(height: 24),
        AppTextField(
          controller: _emailController,
          label: 'Adresse e-mail',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.email],
          validator: validateEmail,
          enabled: !auth.isLoading,
        ),
      ],
    );
  }

  Widget _passwordStep(AuthController auth) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading(
          title: 'Bon retour !',
          subtitle: 'Entrez votre mot de passe pour vous connecter.',
        ),
        const SizedBox(height: 24),
        EmailSummary(
          email: _email,
          onChange: auth.isLoading ? null : _changeEmail,
        ),
        const SizedBox(height: 16),
        AppTextField(
          controller: _passwordController,
          label: 'Mot de passe',
          obscureText: true,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.password],
          validator: validateRequired,
          enabled: !auth.isLoading,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: auth.isLoading ? null : _forgotPassword,
            style: TextButton.styleFrom(
              foregroundColor: colors.secondaryTextColor,
            ),
            child: const Text('Mot de passe oublié ?'),
          ),
        ),
        if (auth.awaitingEmailConfirmation) ...[
          const SizedBox(height: 8),
          const ConfirmationNotice(),
        ],
      ],
    );
  }

  Widget _providerStep(AuthController auth, EmailAccountStatus account) {
    final provider = account == EmailAccountStatus.google ? 'Google' : 'Apple';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(
          title: 'Bon retour !',
          subtitle:
              'Cette adresse est liée à un compte $provider. Continuez '
              'avec $provider pour vous connecter.',
        ),
        const SizedBox(height: 24),
        EmailSummary(
          email: _email,
          onChange: auth.isLoading ? null : _changeEmail,
        ),
        const SizedBox(height: 24),
        if (account == EmailAccountStatus.google)
          GoogleSignInButton(isLoading: auth.isLoading)
        else
          AppleSignInButton(isLoading: auth.isLoading),
      ],
    );
  }
}

/// Title and explanation at the top of each step.
class _Heading extends StatelessWidget {
  const _Heading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: textStyles.mainTitleStyle.copyWith(
            color: colors.primaryTextColor,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: textStyles.bodyTextStyle.copyWith(
            color: colors.secondaryTextColor,
          ),
        ),
      ],
    );
  }
}
