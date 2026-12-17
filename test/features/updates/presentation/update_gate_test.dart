import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/features/updates/domain/update_exception.dart';
import 'package:gathermap/features/updates/domain/update_installer.dart';
import 'package:gathermap/features/updates/presentation/update_controller.dart';
import 'package:gathermap/features/updates/presentation/update_gate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../support/fake_update.dart';

/// The app as `MyApp` builds it: the gate in `MaterialApp.builder`, over a
/// home page with a route pushed on top of it.
Future<void> _pumpApp(WidgetTester tester, UpdateController updates) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<UpdateController>.value(
      value: updates,
      child: MaterialApp(
        theme: AppThemes.lightTheme,
        builder: (context, child) => UpdateGate(child: child!),
        home: const Scaffold(body: Text('app')),
      ),
    ),
  );
  // The launch check runs after the first frame.
  await tester.pump();
  await tester.pump();
}

/// Background, then back to the app, through every intermediate state.
void _backgroundThenResume(WidgetTester tester) {
  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  late FakeUpdateRepository repository;
  late FakeUpdateInstaller installer;
  late DateTime now;

  setUp(() {
    repository = FakeUpdateRepository();
    installer = FakeUpdateInstaller();
    now = DateTime(2026, 12, 17, 12);
  });

  UpdateController controller({int? installedBuild = 154}) => UpdateController(
    repository,
    installer,
    installedBuild: installedBuild,
    now: () => now,
  );

  testWidgets('a build that never checks shows the app', (tester) async {
    repository.publish(155);
    await _pumpApp(tester, controller(installedBuild: null));

    expect(find.text('app'), findsOneWidget);
    expect(find.text('Mise à jour requise'), findsNothing);
    expect(repository.calls, 0);
  });

  testWidgets('an up-to-date build shows the app after the check', (
    tester,
  ) async {
    repository.publish(154);
    await _pumpApp(tester, controller());

    expect(repository.calls, 1);
    expect(find.text('app'), findsOneWidget);
  });

  testWidgets('a failed check shows the app', (tester) async {
    repository.error = Exception('offline');
    await _pumpApp(tester, controller());

    expect(find.text('app'), findsOneWidget);
    expect(find.text('Mise à jour requise'), findsNothing);
  });

  testWidgets('a newer build replaces the whole app, with no way back', (
    tester,
  ) async {
    repository.publish(155);
    await _pumpApp(tester, controller());

    expect(find.text('Mise à jour requise'), findsOneWidget);
    expect(find.text('Mettre à jour'), findsOneWidget);
    expect(find.text('app'), findsNothing);
    expect(find.byType(Navigator), findsNothing);
    expect(find.textContaining('Plus tard'), findsNothing);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
  });

  testWidgets('shows the download, then the installer, then a retry', (
    tester,
  ) async {
    repository.publish(155);
    final updates = controller();
    await _pumpApp(tester, updates);

    await tester.tap(find.text('Mettre à jour'));
    await tester.pump();
    expect(find.text('Téléchargement…'), findsOneWidget);
    expect(find.byKey(const ValueKey('update-progress')), findsOneWidget);
    expect(find.text('Mettre à jour'), findsNothing);

    installer.steps.add(const InstallDownloading(42));
    await tester.pump();
    expect(find.text('Téléchargement… 42 %'), findsOneWidget);

    installer.steps.add(const InstallHandedOff());
    await installer.steps.close();
    await tester.pump();
    expect(find.textContaining('Installation en cours'), findsOneWidget);

    // Back from Android's installer without installing.
    _backgroundThenResume(tester);
    await tester.pump();
    expect(find.text('Réessayer'), findsOneWidget);
    expect(find.text(UpdateException.installNotFinished), findsOneWidget);
    expect(find.text('Mise à jour requise'), findsOneWidget);

    await tester.tap(find.text('Réessayer'));
    await tester.pump();
    expect(installer.installed, hasLength(2));
    expect(find.text('Téléchargement…'), findsOneWidget);
  });

  testWidgets('a failed download stays on the screen with its message', (
    tester,
  ) async {
    repository.publish(155);
    await _pumpApp(tester, controller());

    await tester.tap(find.text('Mettre à jour'));
    await tester.pump();
    installer.steps.addError(
      const UpdateException(UpdateException.downloadFailed),
    );
    await tester.pump();

    expect(find.text('Mise à jour requise'), findsOneWidget);
    expect(find.text(UpdateException.downloadFailed), findsOneWidget);
    expect(find.text('Réessayer'), findsOneWidget);
  });

  testWidgets('coming back to the app checks again after an hour', (
    tester,
  ) async {
    repository.publish(154);
    await _pumpApp(tester, controller());
    expect(repository.calls, 1);

    _backgroundThenResume(tester);
    await tester.pump();
    expect(repository.calls, 1);

    now = now.add(const Duration(hours: 1));
    repository.publish(155);
    _backgroundThenResume(tester);
    await tester.pump();
    await tester.pump();

    expect(repository.calls, 2);
    expect(find.text('Mise à jour requise'), findsOneWidget);
  });
}
