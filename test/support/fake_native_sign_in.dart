import 'dart:async';

import 'package:gathermap/features/auth/domain/native_sign_in.dart';

/// An in-memory [NativeSignIn]: [available] lists the providers with a sheet,
/// and [result] decides what the sheet does — a credential, `null` for a
/// closed sheet, or a thrown [SocialSignInException].
///
/// [pending] holds the next sign-in open until it is completed, so a widget
/// test can look at the screen while the sheet is up.
class FakeNativeSignIn implements NativeSignIn {
  FakeNativeSignIn({
    this.available = const {SocialProvider.google, SocialProvider.apple},
    this.result,
  });

  Set<SocialProvider> available;

  /// Called for every sign-in; returns the credential to hand back.
  FutureOr<SocialCredential?> Function(SocialProvider provider)? result;

  /// When set, the next sign-in waits for this completer.
  Completer<SocialCredential?>? pending;

  /// Every provider a sheet was shown for, in order.
  final List<SocialProvider> requested = [];

  @override
  bool isAvailable(SocialProvider provider) => available.contains(provider);

  @override
  Future<SocialCredential?> signIn(SocialProvider provider) async {
    requested.add(provider);
    final waiting = pending;
    if (waiting != null) return waiting.future;
    return result?.call(provider);
  }
}
