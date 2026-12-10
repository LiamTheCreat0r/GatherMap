import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/core/routing/app_routes.dart';

void main() {
  test('parameterOf reads the id of a matching route', () {
    expect(AppRoutes.parameterOf(AppRoutes.conversation, '/chats/42'), '42');
    expect(AppRoutes.parameterOf(AppRoutes.circleInfo, '/circles/c-1'), 'c-1');
  });

  test('parameterOf is null for another route', () {
    expect(
      AppRoutes.parameterOf(AppRoutes.conversation, '/circles/42'),
      isNull,
    );
    expect(AppRoutes.parameterOf(AppRoutes.conversation, null), isNull);
  });

  test('the chat and circle pages hide the bottom bar', () {
    expect(AppRoutes.isNavHidden(AppRoutes.conversationPath('c')), isTrue);
    expect(AppRoutes.isNavHidden(AppRoutes.createCircle), isTrue);
    expect(AppRoutes.isNavHidden(AppRoutes.circleInfoPath('c')), isTrue);
    expect(AppRoutes.isNavHidden(AppRoutes.messages), isFalse);
  });
}
