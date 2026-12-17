import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/supabase/supabase_service.dart';
import '../domain/device_token_repository.dart';

/// [DeviceTokenRepository] over the `register_device_token` /
/// `unregister_device_token` database functions. Clients never write
/// `device_token` directly: a token moves to whoever signs in on the device,
/// and the previous owner's row is hidden by RLS.
class SupabaseDeviceTokenRepository implements DeviceTokenRepository {
  SupabaseDeviceTokenRepository(this._service);

  final SupabaseService _service;

  @override
  Future<void> register(String token, {required String platform}) async {
    await _service.client.rpc(
      'register_device_token',
      params: {'target_token': token, 'target_platform': platform},
    );
  }

  @override
  Future<void> unregister(String token) async {
    await _service.client.rpc(
      'unregister_device_token',
      params: {'target_token': token},
    );
  }
}

/// [PushPromptStore] on the platform's key-value storage, reached on first
/// use only.
class SharedPreferencesPushPromptStore implements PushPromptStore {
  SharedPreferencesPushPromptStore();

  static const String _key = 'push_permission_asked';

  SharedPreferencesAsync? _prefs;
  SharedPreferencesAsync get _storage => _prefs ??= SharedPreferencesAsync();

  @override
  Future<bool> hasAsked() async => await _storage.getBool(_key) ?? false;

  @override
  Future<void> markAsked() => _storage.setBool(_key, true);
}
