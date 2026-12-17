/// The identity providers the app offers next to email sign-in.
enum SocialProvider { google, apple }

/// What a native sign-in sheet hands back: an ID token for Supabase to verify
/// (`signInWithIdToken`), plus the extras some providers need.
class SocialCredential {
  const SocialCredential({
    required this.idToken,
    this.accessToken,
    this.rawNonce,
  });

  /// The OpenID Connect ID token issued by the provider.
  final String idToken;

  /// An OAuth access token, when the provider gave one.
  final String? accessToken;

  /// The nonce before hashing. The provider saw its SHA-256 (embedded in
  /// [idToken]); Supabase gets the raw value and checks the two match.
  final String? rawNonce;
}

/// A sign-in refused or broken on the provider's side, with a French message
/// ready to show.
class SocialSignInException implements Exception {
  const SocialSignInException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The device's own sign-in sheets (Google's account picker, Sign in with
/// Apple), as opposed to the browser flow.
///
/// [isAvailable] says whether this device and build can show the sheet for a
/// provider: a platform without it, or a build without the provider's client
/// ids, keeps using the browser. [signIn] shows it and returns `null` when the
/// user closes it; any other failure is thrown as a
/// [SocialSignInException].
abstract interface class NativeSignIn {
  bool isAvailable(SocialProvider provider);

  Future<SocialCredential?> signIn(SocialProvider provider);
}

/// A [NativeSignIn] with no sheet at all, so every provider goes through the
/// browser. The default when none is injected (tests, unsupported builds).
class NoNativeSignIn implements NativeSignIn {
  const NoNativeSignIn();

  @override
  bool isAvailable(SocialProvider provider) => false;

  @override
  Future<SocialCredential?> signIn(SocialProvider provider) async => null;
}
