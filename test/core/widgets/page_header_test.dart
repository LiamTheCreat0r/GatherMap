import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/core/widgets/app_logo.dart';
import 'package:gathermap/core/widgets/page_header.dart';

Future<void> _pump(WidgetTester tester, PageHeader header) {
  return tester.pumpWidget(
    MaterialApp(
      theme: AppThemes.lightTheme,
      home: Scaffold(body: Column(children: [header])),
    ),
  );
}

void main() {
  testWidgets('has no logo by default', (tester) async {
    await _pump(tester, const PageHeader(title: 'Détails'));

    expect(find.byType(AppLogo), findsNothing);
  });

  testWidgets('shows a white mascot before the title when asked', (
    tester,
  ) async {
    await _pump(tester, const PageHeader(title: 'Carte', showLogo: true));

    final logo = tester.widget<AppLogo>(find.byType(AppLogo));
    expect(logo.color, Colors.white);
    expect(logo.size, PageHeader.logoSize);
    expect(
      tester.getCenter(find.byType(AppLogo)).dx,
      lessThan(tester.getTopLeft(find.text('Carte')).dx),
    );
  });

  test('refuses a logo and a leading widget together', () {
    expect(
      () => PageHeader(
        title: 'Carte',
        showLogo: true,
        leading: const BackButton(),
      ),
      throwsAssertionError,
    );
  });
}
