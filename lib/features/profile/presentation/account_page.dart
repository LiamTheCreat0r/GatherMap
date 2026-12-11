import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/page_header.dart';
import '../../../models/profile.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../friends/presentation/widgets/friend_search_section.dart';
import 'profile_controller.dart';

/// The Account tab: who is signed in (with the way to edit the profile), the
/// light/dark switch, and the people search. Everything else lives behind the gear, on the settings page.
class AccountPage extends StatelessWidget {
  const AccountPage({
    super.key,
    this.searchDebounce = const Duration(milliseconds: 300),
  });

  /// How long the people search waits after the last keystroke.
  final Duration searchDebounce;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: Column(
        children: [
          const PageHeader(title: 'Mon Compte', showLogo: true),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                const _ProfileHeader(),
                const SizedBox(height: 16),
                AppSecondaryButton(
                  key: const ValueKey('account-edit-profile'),
                  label: 'Modifier le profil',
                  leading: Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: colors.primaryTextColor,
                  ),
                  onPressed: () =>
                      Navigator.of(context).pushNamed(AppRoutes.editProfile),
                ),
                const SizedBox(height: 24),
                const _DarkModeTile(),
                const SizedBox(height: 28),
                FriendSearchSection(debounce: searchDebounce),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Avatar, name, "@pseudo · Ville", e-mail, and the gear to the settings.
class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;
    final profile = context.watch<ProfileController>().current;
    final email = context.watch<AuthController>().email;
    final subtitle = _subtitleFor(profile);

    return Row(
      children: [
        CircleAvatar(
          radius: 36,
          backgroundColor: colors.accentColor,
          child: Text(
            _initialsFor(profile),
            style: textStyles.mainTitleStyle.copyWith(
              color: Colors.white,
              fontSize: 22,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _displayNameFor(profile),
                style: textStyles.pageTitleStyle.copyWith(
                  color: colors.primaryTextColor,
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: textStyles.bodyTextStyle.copyWith(
                    color: colors.secondaryTextColor,
                  ),
                ),
              ],
              if (email != null) ...[
                const SizedBox(height: 2),
                Text(
                  email,
                  style: textStyles.labelStyle.copyWith(
                    color: colors.secondaryTextColor,
                  ),
                ),
              ],
            ],
          ),
        ),
        IconButton(
          tooltip: 'Paramètres',
          onPressed: () => Navigator.of(context).pushNamed(AppRoutes.settings),
          icon: Icon(Icons.settings_outlined, color: colors.primaryTextColor),
        ),
      ],
    );
  }
}

/// The light/dark switch.
///
/// Reads the brightness actually on screen, so it is right even while the app
/// still follows the device; flipping it picks light or dark for good.
class _DarkModeTile extends StatelessWidget {
  const _DarkModeTile();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.only(left: 16, right: 8, top: 4, bottom: 4),
      decoration: BoxDecoration(
        color: colors.cardColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.borderColor),
      ),
      child: Row(
        children: [
          Icon(Icons.nightlight_round_outlined, color: colors.primaryTextColor),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Mode sombre',
              style: context.textStyles.subTitleStyle.copyWith(
                color: colors.primaryTextColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Switch(
            value: isDark,
            onChanged: (dark) =>
                AppThemes.setThemeMode(dark ? ThemeMode.dark : ThemeMode.light),
            activeThumbColor: Colors.white,
            activeTrackColor: colors.accentColor,
          ),
        ],
      ),
    );
  }
}

/// Avatar text: the initials of the name, or the first letter of the username
/// when the profile has no name yet.
String _initialsFor(Profile? profile) {
  final name = profile?.name.trim() ?? '';
  final surname = profile?.surname.trim() ?? '';
  final initials =
      '${name.isEmpty ? '' : name[0]}${surname.isEmpty ? '' : surname[0]}'
          .toUpperCase();
  if (initials.isNotEmpty) return initials;

  final username = profile?.username ?? '';
  return username.isEmpty ? '?' : username[0].toUpperCase();
}

/// "Prénom Nom", falling back to the username and then to a neutral label.
String _displayNameFor(Profile? profile) {
  final full = [
    profile?.name ?? '',
    profile?.surname ?? '',
  ].where((part) => part.trim().isNotEmpty).join(' ').trim();
  if (full.isNotEmpty) return full;

  final username = profile?.username ?? '';
  return username.isEmpty ? 'Mon profil' : '@$username';
}

/// "@pseudo · Ville", dropping whichever half is missing.
String _subtitleFor(Profile? profile) {
  final username = profile?.username ?? '';
  final city = profile?.city ?? '';
  return [
    if (username.isNotEmpty) '@$username',
    if (city.isNotEmpty) city,
  ].join(' · ');
}
