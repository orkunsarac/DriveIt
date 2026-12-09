import 'dart:convert';

import 'package:driveit_project/config/isolated_dev_auth_transport.dart';
import 'package:driveit_project/features/dev_acceptance/isolated_dev_profile_policy.dart';
import 'package:driveit_project/services/supabase_account_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const dev = IsolatedDevProfilePolicy.devUrl;

  test(
    'account service handles sign-in, restore and sign-out on DEV',
    () async {
      const owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
      var rejectPassword = true;
      http.Response json(Object value, [int status = 200]) => http.Response(
        jsonEncode(value),
        status,
        headers: {'content-type': 'application/json'},
      );
      final transport = IsolatedDevAuthTransport(
        MockClient((request) async {
          switch (request.url.path) {
            case '/auth/v1/token':
              if (rejectPassword) {
                return json({
                  'code': 'invalid_credentials',
                  'msg': 'Invalid login credentials',
                }, 400);
              }
              return json({
                'access_token': 'synthetic-token',
                'refresh_token': 'synthetic-refresh',
                'expires_in': 3600,
                'token_type': 'bearer',
                'user': {
                  'id': owner,
                  'aud': 'authenticated',
                  'app_metadata': {},
                  'user_metadata': {},
                  'created_at': '2026-01-01T00:00:00Z',
                },
              });
            case '/rest/v1/profiles':
              expect(request.url.queryParameters['id'], 'eq.$owner');
              return json({
                'id': owner,
                'username': 'fixture',
                'display_name': 'Fixture',
              });
            case '/auth/v1/logout':
              return http.Response('', 204);
          }
          fail('Unexpected isolated request');
        }),
      );
      final sdk = SupabaseClient(
        dev,
        'sb_publishable_fixture_only',
        httpClient: transport,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final service = SupabaseAccountService.forTesting(sdk, null);
      addTearDown(() async {
        service.dispose();
        await sdk.dispose();
      });
      Future<void> signIn() =>
          service.signIn(email: 'fixture@example.invalid', password: 'fixture');
      await expectLater(signIn(), throwsA(isA<AccountServiceException>()));
      expect(service.hasSession, isFalse);
      rejectPassword = false;
      await signIn();
      expect(service.currentUser?.id, owner);
      final persisted = jsonEncode(service.currentSession!.toJson());
      await service.signOut();
      expect(service.currentUser, isNull);
      await sdk.auth.recoverSession(persisted);
      expect(service.currentUser?.id, owner);
      await service.signOut();
      expect(service.hasSession, isFalse);
    },
  );

  test('account calls stay on DEV without following redirects', () async {
    final client = IsolatedDevAuthTransport(
      MockClient((request) async {
        expect(request.followRedirects, isFalse);
        return http.Response('{}', 200);
      }),
    );
    addTearDown(client.close);
    expect(
      (await client.post(
        Uri.parse('$dev/auth/v1/token?grant_type=refresh_token'),
      )).statusCode,
      200,
    );
    expect(
      (await client.patch(
        Uri.parse('$dev/rest/v1/profiles?id=eq.fixture'),
      )).statusCode,
      200,
    );
  });

  test('rejects non-account requests before sending any data', () async {
    final client = IsolatedDevAuthTransport(
      MockClient((_) async {
        fail('Blocked URL reached the underlying client');
      }),
    );
    addTearDown(client.close);
    for (final path in [
      'https://other.supabase.co/auth/v1/token',
      '$dev/storage/v1/object/drives',
      '$dev/rest/v1/rpc/read_planet_viewport',
      '$dev/rest/v1/world_publishes',
      '$dev/rest/v1/rpc/phase8_group_command',
      '$dev/functions/v1/delete-account',
    ]) {
      await expectLater(
        client.post(Uri.parse(path)),
        throwsA(isA<http.ClientException>()),
      );
    }
  });
}
