import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/widgets/app_logo.dart';

Future<void> _pump(WidgetTester tester, Widget logo) {
  return tester.pumpWidget(MaterialApp(home: Center(child: logo)));
}

Image _image(WidgetTester tester) => tester.widget<Image>(find.byType(Image));

void main() {
  test('the mascot asset is bundled', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final data = await rootBundle.load(AppLogo.mascotAsset);
    expect(data.lengthInBytes, greaterThan(0));
  });

  testWidgets('renders the mascot at the requested square size', (
    tester,
  ) async {
    await _pump(tester, const AppLogo(size: 48));

    final image = _image(tester);
    expect((image.image as AssetImage).assetName, AppLogo.mascotAsset);
    expect(tester.getSize(find.byType(AppLogo)), const Size(48, 48));
  });

  testWidgets('keeps the brand colours unless tinted', (tester) async {
    await _pump(tester, const AppLogo());

    expect(_image(tester).color, isNull);
    expect(_image(tester).colorBlendMode, isNull);
  });

  testWidgets('tints the whole mascot with srcIn', (tester) async {
    await _pump(tester, const AppLogo(color: Colors.white));

    expect(_image(tester).color, Colors.white);
    expect(_image(tester).colorBlendMode, BlendMode.srcIn);
  });

  testWidgets('is hidden from screen readers without a label', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, const AppLogo());
    expect(find.bySemanticsLabel('GatherMap'), findsNothing);

    await _pump(tester, const AppLogo(semanticLabel: 'GatherMap'));
    expect(find.bySemanticsLabel('GatherMap'), findsOneWidget);
    semantics.dispose();
  });
}
