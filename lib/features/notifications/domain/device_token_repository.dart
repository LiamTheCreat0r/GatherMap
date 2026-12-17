/// Which device tokens the server sends a user's notifications to.
abstract interface class DeviceTokenRepository {
  /// Ties [token] to the signed-in user, taking it from whoever had it.
  Future<void> register(String token, {required String platform});

  /// Stops sending the signed-in user's notifications to [token].
  Future<void> unregister(String token);
}

/// Remembers that the notification permission was asked, so the app asks
/// once per install.
abstract interface class PushPromptStore {
  Future<bool> hasAsked();

  Future<void> markAsked();
}
