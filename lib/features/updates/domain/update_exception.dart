/// A failed update step, with a French [message] ready for the screen.
class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  /// The download did not finish (network, server error).
  static const String downloadFailed =
      'Le téléchargement a échoué. Vérifiez votre connexion et réessayez.';

  /// The downloaded file does not match the release's SHA-256.
  static const String checksumFailed =
      'Le fichier téléchargé est endommagé. Réessayez.';

  /// Android refused to let the app install packages.
  static const String permissionDenied =
      'Autorisez Gathermap à installer des applis inconnues, puis réessayez.';

  /// Android's installer reported a failure.
  static const String installFailed = "L'installation a échoué. Réessayez.";

  /// The user came back from Android's installer without installing.
  static const String installNotFinished =
      "L'installation n'a pas abouti. Si Android le demande, autorisez "
      'Gathermap à installer des applis inconnues, puis réessayez.';

  /// Anything else.
  static const String unknown = 'La mise à jour a échoué. Réessayez.';

  @override
  String toString() => 'UpdateException: $message';
}

/// Why a check found nothing usable (no CI release, no APK for this device);
/// logged, never shown — a failed check does not block the app.
class UpdateCheckFailure implements Exception {
  const UpdateCheckFailure(this.message);

  final String message;

  @override
  String toString() => 'UpdateCheckFailure: $message';
}
