import 'package:material_ui/material_ui.dart';

import '../core/di/providers.dart';
import '../core/routing/app_routes.dart';
import '../core/theme/app_themes.dart';
import '../features/auth/presentation/auth_gate.dart';
import '../features/chats/domain/chat_summary.dart';
import '../features/chats/presentation/conversation_page.dart';
import '../features/circles/presentation/circle_info_page.dart';
import '../features/circles/presentation/create_circle_page.dart';
import '../features/profile/presentation/edit_profile_page.dart';
import '../features/profile/presentation/settings_page.dart';
import '../features/updates/presentation/update_gate.dart';

/// Root widget: wires the controller layer, theme and navigation.
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return buildProviderScope(
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: AppThemes.themeModeValue,
        builder: (context, mode, _) {
          return MaterialApp(
            title: 'Gathermap',
            debugShowCheckedModeBanner: false,
            theme: AppThemes.lightTheme,
            darkTheme: AppThemes.darkTheme,
            themeMode: mode,
            navigatorObservers: [currentRouteObserver],
            onGenerateRoute: onGenerateAppRoute,
            // Above the navigator, so a required update covers every route.
            builder: (context, child) =>
                UpdateGate(child: child ?? const SizedBox.shrink()),
            home: const AuthGate(),
          );
        },
      ),
    );
  }
}

/// Handles the named routes declared in [AppRoutes].
///
/// Lives in the app layer because it is the one place allowed to reach into
/// every feature; the core routes (the event detail placeholder) come from
/// [AppRoutes.onGenerateRoute]. The four tab pages are hosted directly by
/// `NavBarShell` and are not pushed as routes. The create-event window is not
/// a route — it is shown over the map rather than pushed onto the navigator.
Route<dynamic>? onGenerateAppRoute(RouteSettings settings) {
  final name = settings.name;
  if (name == AppRoutes.settings) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => const SettingsPage(),
    );
  }
  if (name == AppRoutes.editProfile) {
    return MaterialPageRoute<bool>(
      settings: settings,
      builder: (_) => const EditProfilePage(),
    );
  }
  // Before circleInfo: `/circles/new` matches `/circles/:id` too.
  if (name == AppRoutes.createCircle) {
    return MaterialPageRoute<String>(
      settings: settings,
      fullscreenDialog: true,
      builder: (_) => const CreateCirclePage(),
    );
  }
  if (AppRoutes.parameterOf(AppRoutes.circleInfo, name) case final id?) {
    return MaterialPageRoute<bool>(
      settings: settings,
      builder: (_) => CircleInfoPage(circleId: id),
    );
  }
  if (AppRoutes.parameterOf(AppRoutes.conversation, name) != null &&
      settings.arguments is ChatSummary) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) =>
          ConversationPage(summary: settings.arguments! as ChatSummary),
    );
  }
  return AppRoutes.onGenerateRoute(settings);
}
