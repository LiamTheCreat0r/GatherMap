import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/circles/domain/circle.dart';

void main() {
  group('CircleRules.nameError', () {
    test('a name is required', () {
      expect(CircleRules.nameError(''), isNotNull);
      expect(CircleRules.nameError('   '), isNotNull);
    });

    test('60 characters fit, 61 do not', () {
      expect(CircleRules.nameError('a' * 60), isNull);
      expect(CircleRules.nameError('a' * 61), contains('60'));
    });

    test('surrounding spaces do not count', () {
      expect(CircleRules.nameError('  Les Carmes  '), isNull);
    });
  });

  group('CircleDetails', () {
    const circle = CircleDetails(
      id: 'c',
      name: '',
      ownerId: 'me',
      members: [
        CirclePerson(id: 'me', displayName: 'Moi'),
        CirclePerson(id: 'lea', displayName: 'Léa'),
        CirclePerson(id: 'tom', displayName: 'Tom'),
        CirclePerson(id: 'ines', displayName: 'Inès'),
      ],
    );

    test('an unnamed circle is shown by the others in it', () {
      expect(circle.displayNameFor('me'), 'Léa, Tom +1');
    });

    test('a named circle keeps its name', () {
      const named = CircleDetails(id: 'c', name: ' Carmes ', ownerId: 'me');
      expect(named.displayNameFor('me'), 'Carmes');
    });

    test('only the owner owns it', () {
      expect(circle.isOwner('me'), isTrue);
      expect(circle.isOwner('lea'), isFalse);
      expect(circle.isOwner(null), isFalse);
    });

    test('hasMember checks the roster', () {
      expect(circle.hasMember('tom'), isTrue);
      expect(circle.hasMember('zoe'), isFalse);
    });
  });
}
