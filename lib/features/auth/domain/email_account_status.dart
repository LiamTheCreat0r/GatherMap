/// What the email step of the login screen should do with an address.
///
/// Decided from the sign-in methods the `email_account_status` database
/// function reports for it (`auth.identities.provider` values).
enum EmailAccountStatus {
  /// No account uses the address: on to the account-creation steps.
  none,

  /// The account has a password: ask for it.
  password,

  /// The account was created with Google and has no password.
  google,

  /// The account was created with Apple and has no password.
  apple;

  /// Maps the providers of an account to the step to show.
  ///
  /// A password wins over a provider, since it is what the user came to type.
  /// An account that only has some other provider is treated as a password
  /// one: the password step offers « Mot de passe oublié ? », which is a way in
  /// whatever the account was made with.
  static EmailAccountStatus fromProviders(Iterable<String> providers) {
    final known = providers.toSet();
    if (known.isEmpty) return none;
    if (known.contains('email')) return password;
    if (known.contains('google')) return google;
    if (known.contains('apple')) return apple;
    return password;
  }
}
