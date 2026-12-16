import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/auth/data/device_native_sign_in.dart';
import 'package:gathermap/features/auth/domain/native_sign_in.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

DeviceNativeSignIn _device(
  TargetPlatform platform, {
  String web = 'web-client',
  String ios = 'ios-client',
  bool isWeb = false,
}) => DeviceNativeSignIn(
  webClientId: web,
  iosClientId: ios,
  platform: platform,
  isWeb: isWeb,
);

void main() {
  group('isAvailable', () {
    test('Android: Google natively once the web client id is set', () {
      expect(
        _device(TargetPlatform.android).isAvailable(SocialProvider.google),
        isTrue,
      );
      expect(
        _device(
          TargetPlatform.android,
          web: '',
        ).isAvailable(SocialProvider.google),
        isFalse,
      );
    });

    test('Android: Apple stays on the browser', () {
      expect(
        _device(TargetPlatform.android).isAvailable(SocialProvider.apple),
        isFalse,
      );
    });

    test('iOS: Google needs the iOS client id, Apple is always native', () {
      expect(
        _device(TargetPlatform.iOS).isAvailable(SocialProvider.google),
        isTrue,
      );
      expect(
        _device(TargetPlatform.iOS, ios: '').isAvailable(SocialProvider.google),
        isFalse,
      );
      expect(
        _device(
          TargetPlatform.iOS,
          web: '',
          ios: '',
        ).isAvailable(SocialProvider.apple),
        isTrue,
      );
    });

    test('the web and desktop keep both on the browser', () {
      for (final provider in SocialProvider.values) {
        expect(
          _device(
            TargetPlatform.android,
            isWeb: true,
          ).isAvailable(provider),
          isFalse,
        );
        expect(_device(TargetPlatform.macOS).isAvailable(provider), isFalse);
      }
    });

    test('a build without client ids keeps Google on the browser', () {
      // The defaults read the dart-defines, which tests never pass.
      final device = DeviceNativeSignIn(platform: TargetPlatform.android);
      expect(device.isAvailable(SocialProvider.google), isFalse);
    });
  });

  group('nonce', () {
    test('Apple gets the SHA-256 of the raw value, in hex', () {
      expect(
        hashNonce('raw-nonce'),
        sha256.convert(utf8.encode('raw-nonce')).toString(),
      );
      expect(hashNonce('raw-nonce'), matches(RegExp(r'^[0-9a-f]{64}$')));
    });
  });

  group('messages', () {
    test('a closed Google sheet says nothing', () {
      expect(googleSignInMessage(GoogleSignInExceptionCode.canceled), isNull);
      expect(
        googleSignInMessage(GoogleSignInExceptionCode.interrupted),
        isNull,
      );
    });

    test('a Google failure is in French', () {
      expect(
        googleSignInMessage(GoogleSignInExceptionCode.clientConfigurationError),
        contains('n\'est pas configurée'),
      );
      expect(
        googleSignInMessage(GoogleSignInExceptionCode.unknownError),
        'La connexion avec Google a échoué. Réessayez.',
      );
    });

    test('a closed Apple sheet says nothing, a failure is in French', () {
      expect(appleSignInMessage(AuthorizationErrorCode.canceled), isNull);
      expect(
        appleSignInMessage(AuthorizationErrorCode.failed),
        'La connexion avec Apple a échoué. Réessayez.',
      );
    });
  });
}
