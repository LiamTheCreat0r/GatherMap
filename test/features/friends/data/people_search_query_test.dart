import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/friends/data/people_search_query.dart';

void main() {
  group('PeopleSearchQuery', () {
    test('splits, lower-cases and drops a leading @', () {
      final query = PeopleSearchQuery('  @Camille   DUR ');

      expect(query.terms, ['camille', 'dur']);
      expect(query.isSearchable, isTrue);
    });

    test('one letter is not worth a query', () {
      expect(PeopleSearchQuery('c').isSearchable, isFalse);
      expect(PeopleSearchQuery('  ').isSearchable, isFalse);
      expect(PeopleSearchQuery('@').isSearchable, isFalse);
    });

    test('matches every word against the three columns', () {
      expect(
        PeopleSearchQuery('lea').orFilter,
        'username.ilike."%lea%",name.ilike."%lea%",surname.ilike."%lea%"',
      );
    });

    test('user input can not reshape the filter', () {
      // Commas and parentheses would start a new condition, quotes would end
      // the value, and % or * would become wildcards.
      final query = PeopleSearchQuery('a,b.eq.x) or("%*\\:');

      expect(query.terms, ['a', 'b.eq.x', 'or']);
      for (final reserved in [',', '(', ')', '"', '%', '*', r'\', ':']) {
        expect(query.terms.join(), isNot(contains(reserved)));
      }
    });

    test('keeps at most three words', () {
      expect(PeopleSearchQuery('a b c d e').terms, ['a', 'b', 'c']);
    });

    test('matchesAll needs every word somewhere', () {
      final query = PeopleSearchQuery('camille dur');

      expect(query.matchesAll(['camille_d', 'Camille', 'Durand']), isTrue);
      expect(query.matchesAll(['camille_d', 'Camille', 'Martin']), isFalse);
      expect(query.matchesAll([null, 'CAMILLE', 'DURAND']), isTrue);
    });
  });
}
