import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_date_field.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/page_header.dart';
import '../../auth/presentation/auth_validators.dart';
import 'profile_controller.dart';

/// Edits what onboarding collected: names, username, city and birth date.
///
/// Pushed as `AppRoutes.editProfile` from the account page, which hides the
/// bottom navigation. Writes through [ProfileController.update]; the account
/// header follows [ProfileController.current], so it shows the new values as
/// soon as this page pops with `true`.
class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _surnameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _cityController = TextEditingController();

  DateTime? _birthdate;

  /// The username the profile had when the page opened; only a change is
  /// checked for availability.
  String _initialUsername = '';

  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final profile = context.read<ProfileController>().current;
    _nameController.text = profile?.name ?? '';
    _surnameController.text = profile?.surname ?? '';
    _initialUsername = profile?.username ?? '';
    _usernameController.text = _initialUsername;
    _cityController.text = profile?.city ?? '';
    _birthdate = profile?.birthdate;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _surnameController.dispose();
    _usernameController.dispose();
    _cityController.dispose();
    super.dispose();
  }

  Future<void> _pickBirthdate() async {
    final picked = await pickBirthdate(context, initial: _birthdate);
    if (!mounted || picked == null) return;
    setState(() {
      _birthdate = picked;
      _error = null;
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final birthdate = _birthdate;
    if (birthdate == null) {
      setState(() => _error = 'Indiquez votre date de naissance.');
      return;
    }
    FocusScope.of(context).unfocus();

    final profiles = context.read<ProfileController>();
    final id = profiles.current?.id;
    if (id == null) {
      setState(() => _error = 'Profil introuvable. Reconnectez-vous.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final username = _usernameController.text.trim();
    if (username != _initialUsername) {
      final available = await profiles.isUsernameAvailable(username);
      if (!mounted) return;
      if (!available) {
        setState(() {
          _busy = false;
          _error = profiles.hasError
              ? profiles.error
              : 'Ce pseudo est déjà pris.';
        });
        return;
      }
    }

    final updated = await profiles.update(
      id,
      username: username,
      name: _nameController.text.trim(),
      surname: _surnameController.text.trim(),
      city: _cityController.text.trim(),
      birthdate: birthdate,
    );
    if (!mounted) return;

    if (updated != null) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(true);
      messenger?.showSnackBar(
        const SnackBar(content: Text('Profil mis à jour')),
      );
      return;
    }

    final error = profiles.error ?? '';
    setState(() {
      _busy = false;
      _error = error.contains('23505')
          ? 'Ce pseudo vient d\'être pris.'
          : (error.isEmpty ? 'Enregistrement impossible.' : error);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: Column(
        children: [
          PageHeader(
            title: 'Modifier le profil',
            leading: IconButton(
              tooltip: 'Retour',
              onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back, color: Colors.white),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppTextField(
                      controller: _nameController,
                      label: 'Prénom',
                      textInputAction: TextInputAction.next,
                      validator: validateRequired,
                      enabled: !_busy,
                    ),
                    const SizedBox(height: 16),
                    AppTextField(
                      controller: _surnameController,
                      label: 'Nom',
                      textInputAction: TextInputAction.next,
                      validator: validateRequired,
                      enabled: !_busy,
                    ),
                    const SizedBox(height: 16),
                    AppTextField(
                      controller: _usernameController,
                      label: 'Pseudo',
                      textInputAction: TextInputAction.next,
                      validator: validateUsername,
                      enabled: !_busy,
                    ),
                    const SizedBox(height: 16),
                    AppTextField(
                      controller: _cityController,
                      label: 'Ville',
                      textInputAction: TextInputAction.done,
                      validator: validateRequired,
                      enabled: !_busy,
                    ),
                    const SizedBox(height: 16),
                    AppDateField(
                      label: 'Date de naissance',
                      value: _birthdate,
                      enabled: !_busy,
                      onTap: _pickBirthdate,
                    ),
                  ],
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
                  AppErrorText(message: _error),
                  const SizedBox(height: 16),
                  AppPrimaryButton(
                    key: const ValueKey('edit-profile-save'),
                    label: 'Enregistrer',
                    isLoading: _busy,
                    onPressed: _save,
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
