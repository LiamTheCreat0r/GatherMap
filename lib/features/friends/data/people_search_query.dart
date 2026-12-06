/// Turns what the user typed in the people search into a PostgREST filter.
///
/// Every word is matched against the username, first name and last name. The
/// server returns anyone matching *any* word; [matchesAll] then keeps the rows
/// matching *every* word, so "camille dur" finds Camille Durand.
class PeopleSearchQuery {
  PeopleSearchQuery(String raw) : terms = _termsOf(raw);

  /// Characters PostgREST reserves inside a logical filter, plus the LIKE
  /// wildcards: user input never gets to build its own pattern.
  static final RegExp _reserved = RegExp(r'[,()"\\%*:]');

  /// Fewer letters than this match half the table and say nothing.
  static const int minLength = 2;

  /// Extra words past this are dropped to keep the filter short.
  static const int maxTerms = 3;

  /// The cleaned, lower-cased words, at most [maxTerms].
  final List<String> terms;

  /// False when there is nothing worth sending.
  bool get isSearchable => terms.join().length >= minLength;

  /// Columns every word is matched against.
  static const List<String> columns = ['username', 'name', 'surname'];

  /// The `or=(...)` body: `username.ilike."%cam%",name.ilike."%cam%",…`.
  String get orFilter => [
    for (final term in terms)
      for (final column in columns) '$column.ilike."%$term%"',
  ].join(',');

  /// True when every term is in one of [fields], ignoring case.
  bool matchesAll(Iterable<String?> fields) {
    final haystack = fields
        .whereType<String>()
        .map((field) => field.toLowerCase())
        .toList();
    return terms.every((term) => haystack.any((field) => field.contains(term)));
  }

  static List<String> _termsOf(String raw) => raw
      .replaceAll(_reserved, ' ')
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .map((term) => term.replaceFirst(RegExp(r'^@'), ''))
      .where((term) => term.isNotEmpty)
      .take(maxTerms)
      .toList();
}
