import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_themes.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_logo.dart';
import 'update_controller.dart';

/// « Mise à jour requise »: shown by `UpdateGate` instead of the app until
/// the newer build is installed. No « Plus tard », no way back.
///
/// Lives above the navigator, so it uses no route, dialog or tooltip.
class UpdateRequiredPage extends StatelessWidget {
  const UpdateRequiredPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final styles = context.textStyles;

    return Scaffold(
      backgroundColor: colors.mainBackgroundColor,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: AppLogo(size: 96)),
                  const SizedBox(height: 24),
                  Text(
                    'Mise à jour requise',
                    textAlign: TextAlign.center,
                    style: styles.mainTitleStyle.copyWith(
                      color: colors.primaryTextColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Une nouvelle version de Gathermap est disponible. '
                    'Installez-la pour continuer.',
                    textAlign: TextAlign.center,
                    style: styles.bodyTextStyle.copyWith(
                      color: colors.secondaryTextColor,
                    ),
                  ),
                  const SizedBox(height: 32),
                  const _UpdateAction(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The button, or the progress of the download and installation.
class _UpdateAction extends StatelessWidget {
  const _UpdateAction();

  @override
  Widget build(BuildContext context) {
    final updates = context.watch<UpdateController>();
    final colors = context.colors;
    final legend = context.textStyles.bodyTextStyle.copyWith(
      color: colors.secondaryTextColor,
    );

    switch (updates.phase) {
      case UpdatePhase.idle:
      case UpdatePhase.failed:
        final failed = updates.phase == UpdatePhase.failed;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppPrimaryButton(
              key: const ValueKey('update-install'),
              label: failed ? 'Réessayer' : 'Mettre à jour',
              onPressed: updates.install,
            ),
            AppErrorText(message: updates.installError),
          ],
        );
      case UpdatePhase.downloading:
        final percent = updates.downloadPercent;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                key: const ValueKey('update-progress'),
                value: percent == null ? null : percent / 100,
                minHeight: 8,
                color: colors.accentColor,
                backgroundColor: colors.borderColor,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              percent == null
                  ? 'Téléchargement…'
                  : 'Téléchargement… $percent %',
              textAlign: TextAlign.center,
              style: legend,
            ),
          ],
        );
      case UpdatePhase.installing:
        return Column(
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: colors.accentColor,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              "Installation en cours… Confirmez-la dans la fenêtre d'Android.",
              textAlign: TextAlign.center,
              style: legend,
            ),
          ],
        );
    }
  }
}
