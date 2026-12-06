/// Someone the signed-in user can find, befriend or answer.
///
/// The friends feature's own view of a profile row: only what the search
/// results and the request list show.
class Person {
  const Person({
    required this.id,
    this.username = '',
    this.name = '',
    this.surname = '',
    this.city = '',
  });

  final String id;

  /// Handle without the `@`; empty until onboarding picked one.
  final String username;
  final String name;
  final String surname;
  final String city;

  /// "Prénom Nom", falling back to the handle, then to a neutral label.
  String get displayName {
    final full = [
      name,
      surname,
    ].map((part) => part.trim()).where((part) => part.isNotEmpty).join(' ');
    if (full.isNotEmpty) return full;
    return username.isNotEmpty ? '@$username' : 'Utilisateur';
  }

  /// Up to two letters for the avatar: the initials of the name, or the
  /// first letter of the handle when there is no name.
  String get initials {
    final first = name.trim();
    final last = surname.trim();
    final fromName =
        '${first.isEmpty ? '' : first[0]}${last.isEmpty ? '' : last[0]}';
    if (fromName.isNotEmpty) return fromName.toUpperCase();
    return username.isEmpty ? '?' : username[0].toUpperCase();
  }

  /// "@pseudo · Ville", dropping whichever half is missing.
  String get subtitle => [
    if (username.isNotEmpty) '@$username',
    if (city.trim().isNotEmpty) city.trim(),
  ].join(' · ');

  @override
  bool operator ==(Object other) =>
      other is Person &&
      other.id == id &&
      other.username == username &&
      other.name == name &&
      other.surname == surname &&
      other.city == city;

  @override
  int get hashCode => Object.hash(id, username, name, surname, city);
}
