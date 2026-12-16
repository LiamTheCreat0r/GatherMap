import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../domain/native_sign_in.dart';

/// OAuth client id of the **Web application** client in Google Cloud. Android
/// needs it as `serverClientId` to get an ID token at all, and Supabase must
/// list it under Google's "Client IDs". Passed with
/// `--dart-define=GOOGLE_WEB_CLIENT_ID=…` (or `.env`); empty keeps Google on the
/// browser flow.
const String googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

/// OAuth client id of the **iOS** client in Google Cloud. Its reversed form is
/// the URL scheme in `ios/Runner/Info.plist`. Empty keeps Google on the browser
/// flow on iOS.
const String googleIosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');

/// [NativeSignIn] on the platform plugins: `google_sign_in` (Credential
/// Manager on Android, Google's SDK on iOS) and `sign_in_with_apple` (the
/// system sheet, iOS only — on Android the plugin would only open a browser
/// tab, which the Supabase browser flow already does better).
///
/// The constructor touches nothing; Google's SDK is initialised on the first
/// sign-in.
class DeviceNativeSignIn implements NativeSignIn {
  DeviceNativeSignIn({
    this.webClientId = googleWebClientId,
    this.iosClientId = googleIosClientId,
    TargetPlatform? platform,
    bool? isWeb,
  }) : _platform = platform,
       _isWeb = isWeb ?? kIsWeb;

  final String webClientId;
  final String iosClientId;
  final TargetPlatform? _platform;
  final bool _isWeb;

  Future<void>? _googleReady;

  TargetPlatform get _target => _platform ?? defaultTargetPlatform;

  @override
  bool isAvailable(SocialProvider provider) {
    if (_isWeb) return false;
    return switch (provider) {
      SocialProvider.google => switch (_target) {
        TargetPlatform.android => webClientId.isNotEmpty,
        TargetPlatform.iOS => iosClientId.isNotEmpty,
        _ => false,
      },
      SocialProvider.apple => _target == TargetPlatform.iOS,
    };
  }

  @override
  Future<SocialCredential?> signIn(SocialProvider provider) =>
      switch (provider) {
        SocialProvider.google => _signInWithGoogle(),
        SocialProvider.apple => _signInWithApple(),
      };

  Future<SocialCredential?> _signInWithGoogle() async {
    final google = GoogleSignIn.instance;
    try {
      await _initializeGoogle(google);
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const SocialSignInException(
          'Google n\'a pas renvoyé d\'identité. Réessayez.',
        );
      }
      return SocialCredential(idToken: idToken);
    } on GoogleSignInException catch (error) {
      final message = googleSignInMessage(error.code);
      if (message == null) return null;
      throw SocialSignInException(message);
    } on PlatformException {
      throw const SocialSignInException(
        'La connexion avec Google a échoué. Réessayez.',
      );
    }
  }

  /// Runs Google's `initialize` once per app run, as the plugin requires. A
  /// failed run is forgotten so the next tap can try again.
  Future<void> _initializeGoogle(GoogleSignIn google) async {
    final ready = _googleReady ??= google.initialize(
      clientId: _target == TargetPlatform.iOS ? iosClientId : null,
      serverClientId: webClientId.isEmpty ? null : webClientId,
    );
    try {
      await ready;
    } on Object {
      if (identical(_googleReady, ready)) _googleReady = null;
      rethrow;
    }
  }

  Future<SocialCredential?> _signInWithApple() async {
    // The plugin's secure random nonce (32 URL-safe characters).
    final rawNonce = generateNonce();
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: const [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashNonce(rawNonce),
      );
      final idToken = credential.identityToken;
      if (idToken == null) {
        throw const SocialSignInException(
          'Apple n\'a pas renvoyé d\'identité. Réessayez.',
        );
      }
      return SocialCredential(idToken: idToken, rawNonce: rawNonce);
    } on SignInWithAppleAuthorizationException catch (error) {
      final message = appleSignInMessage(error.code);
      if (message == null) return null;
      throw SocialSignInException(message);
    } on SignInWithAppleNotSupportedException {
      throw const SocialSignInException(
        'Connexion avec Apple indisponible sur cet appareil.',
      );
    } on PlatformException {
      throw const SocialSignInException(
        'La connexion avec Apple a échoué. Réessayez.',
      );
    }
  }
}

/// French copy for a Google sign-in failure, or `null` when the user simply
/// closed the sheet (nothing to report).
@visibleForTesting
String? googleSignInMessage(GoogleSignInExceptionCode code) => switch (code) {
  GoogleSignInExceptionCode.canceled ||
  GoogleSignInExceptionCode.interrupted => null,
  GoogleSignInExceptionCode.clientConfigurationError ||
  GoogleSignInExceptionCode.providerConfigurationError =>
    'La connexion avec Google n\'est pas configurée pour cette version de '
        'l\'app.',
  GoogleSignInExceptionCode.uiUnavailable =>
    'Impossible d\'afficher la connexion Google pour le moment.',
  GoogleSignInExceptionCode.userMismatch ||
  GoogleSignInExceptionCode.unknownError =>
    'La connexion avec Google a échoué. Réessayez.',
};

/// French copy for a Sign in with Apple failure, or `null` when the user
/// closed the sheet.
@visibleForTesting
String? appleSignInMessage(AuthorizationErrorCode code) => switch (code) {
  AuthorizationErrorCode.canceled => null,
  _ => 'La connexion avec Apple a échoué. Réessayez.',
};

/// The hex SHA-256 of [rawNonce]: what the provider embeds in the ID token and
/// what Supabase recomputes from the raw value.
@visibleForTesting
String hashNonce(String rawNonce) =>
    sha256.convert(utf8.encode(rawNonce)).toString();
