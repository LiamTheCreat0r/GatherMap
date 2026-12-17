import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/data/supabase/supabase_service.dart';
import 'package:gathermap/features/notifications/data/supabase_device_token_repository.dart';
import 'package:http/http.dart' as http;

import '../../../support/auth_harness.dart';

void main() {
  test('goes through the token database functions', () async {
    final calls = <String>[];
    final auth = await authController((request) async {
      calls.add('${request.url.path} ${request.body}');
      return http.Response('', 204);
    });
    final repository = SupabaseDeviceTokenRepository(
      SupabaseService(client: auth.client),
    );

    await repository.register('token-1', platform: 'android');
    await repository.unregister('token-1');

    expect(calls, [
      '/rest/v1/rpc/register_device_token '
          '${jsonEncode({'target_token': 'token-1', 'target_platform': 'android'})}',
      '/rest/v1/rpc/unregister_device_token '
          '${jsonEncode({'target_token': 'token-1'})}',
    ]);
  });
}
