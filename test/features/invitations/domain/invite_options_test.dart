import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/invitations/domain/invite_options.dart';

void main() {
  group('InviteCircle.displayName', () {
    test('is the name when the circle has one', () {
      const circle = InviteCircle(
        id: 'c',
        name: '  Coloc ',
        memberNames: ['Léa'],
      );

      expect(circle.displayName, 'Coloc');
    });

    test('lists up to two members of an unnamed circle', () {
      const two = InviteCircle(id: 'c', name: '', memberNames: ['Léa', 'Tom']);
      const five = InviteCircle(
        id: 'c',
        name: '',
        memberNames: ['Léa', 'Tom', 'Inès', 'Marc', 'Zoé'],
      );

      expect(two.displayName, 'Léa, Tom');
      expect(five.displayName, 'Léa, Tom +3');
    });

    test('falls back to a generic label for an empty unnamed circle', () {
      const circle = InviteCircle(id: 'c', name: '');

      expect(circle.displayName, 'Cercle sans nom');
      expect(circle.memberCount, 0);
    });
  });

  test('InviteOptions is empty without friends or circles', () {
    expect(const InviteOptions().isEmpty, isTrue);
    expect(
      const InviteOptions(
        circles: [InviteCircle(id: 'c', name: 'Coloc')],
      ).isEmpty,
      isFalse,
    );
  });
}
