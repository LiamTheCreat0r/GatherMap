import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gathermap/core/theme/app_themes.dart';
import 'package:gathermap/core/widgets/app_text_field.dart';

void main() {
  testWidgets('"next" on a password field skips its show/hide toggle', (
    WidgetTester tester,
  ) async {
    final password = TextEditingController();
    final confirmation = TextEditingController();
    addTearDown(password.dispose);
    addTearDown(confirmation.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.lightTheme,
        home: Scaffold(
          body: Column(
            children: [
              AppTextField(
                controller: password,
                label: 'Mot de passe',
                obscureText: true,
                textInputAction: TextInputAction.next,
              ),
              AppTextField(
                controller: confirmation,
                label: 'Confirmer le mot de passe',
                obscureText: true,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.widgetWithText(TextFormField, 'Mot de passe'));
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();

    final focused = tester.binding.focusManager.primaryFocus;
    final confirmationField = tester.widget<EditableText>(
      find.descendant(
        of: find.widgetWithText(TextFormField, 'Confirmer le mot de passe'),
        matching: find.byType(EditableText),
      ),
    );
    expect(focused, same(confirmationField.focusNode));
  });

  testWidgets('the toggle still reveals the password on tap', (
    WidgetTester tester,
  ) async {
    final password = TextEditingController(text: 'secret123');
    addTearDown(password.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.lightTheme,
        home: Scaffold(
          body: AppTextField(
            controller: password,
            label: 'Mot de passe',
            obscureText: true,
          ),
        ),
      ),
    );

    EditableText field() =>
        tester.widget<EditableText>(find.byType(EditableText));
    expect(field().obscureText, isTrue);

    await tester.tap(find.byTooltip('Afficher'));
    await tester.pump();

    expect(field().obscureText, isFalse);
  });
}
