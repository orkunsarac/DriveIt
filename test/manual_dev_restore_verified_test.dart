import 'dart:convert';
import 'package:driveit_project/features/dev_acceptance/manual_dev_session_checks.dart';
import 'package:driveit_project/services/owner_session_vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MemoryStorage implements OwnerSessionStorage {
  String? data;
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String value) async {
    data = value;
  }

  @override
  Future<void> clear() async {
    data = null;
  }
}

const a = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
    b = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
Map<String, dynamic> user(String id) => {
  'id': id,
  'aud': 'authenticated',
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{},
  'is_anonymous': false,
  'created_at': '2026-01-01T00:00:00Z',
};
String jwt(String id, int expiry) =>
    'e30.${base64Url.encode(utf8.encode(jsonEncode({'sub': id, 'exp': expiry}))).replaceAll('=', '')}.synthetic';
Session stored(bool expired) => Session.fromJson({
  'access_token': jwt(
    a,
    DateTime.now().millisecondsSinceEpoch ~/ 1000 + (expired ? -60 : 3600),
  ),
  'refresh_token': 'synthetic-refresh',
  'token_type': 'bearer',
  'user': user(a),
})!;
void main() {
  for (final expired in [false, true]) {
    test(
      'real SDK verified restore expired=$expired saves rotation and same owner',
      () async {
        final memory = MemoryStorage(), paths = <String>[];
        final vault = OwnerSessionVault(memory);
        await vault.save(stored(expired));
        final sdk = SupabaseClient(
          'https://example.invalid',
          'synthetic',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((r) async {
            paths.add(r.url.path);
            return http.Response(
              jsonEncode(
                r.url.path.endsWith('/user')
                    ? user(a)
                    : {
                        'access_token': jwt(
                          a,
                          DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
                        ),
                        'refresh_token': 'synthetic-rotated',
                        'expires_in': 3600,
                        'token_type': 'bearer',
                        'user': user(a),
                      },
              ),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        expect(
          await ManualDevSessionChecks.restoreVerified(
            client: sdk,
            vault: vault,
            expectedOwner: a,
          ),
          a,
        );
        expect(sdk.auth.currentUser!.id, a);
        expect(
          (await vault.load())!.refreshToken,
          expired ? 'synthetic-rotated' : 'synthetic-refresh',
        );
        expect(
          paths.where((p) => p.endsWith('/token')).length,
          expired ? 1 : 0,
        );
        expect(paths.any((p) => p.endsWith('/logout')), isFalse);
        await sdk.dispose();
      },
    );
  }
  for (final kind in [
    'revoked',
    'wrong_user',
    'network',
    'wrong_stored_owner',
    'refresh_foreign',
  ]) {
    test('failed restore $kind never returns an authorized owner', () async {
      final memory = MemoryStorage();
      final vault = OwnerSessionVault(memory);
      await vault.save(stored(kind == 'refresh_foreign'));
      final original = memory.data;
      var requests = 0;
      final sdk = SupabaseClient(
        'https://example.invalid',
        'synthetic',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((r) async {
          requests++;
          if (kind == 'network') {
            throw http.ClientException('synthetic offline');
          }
          if (kind == 'revoked') {
            return http.Response(
              '{"code":"session_not_found","msg":"Session not found"}',
              403,
              headers: {
                'content-type': 'application/json',
                'x-supabase-api-version': '2024-01-01',
              },
            );
          }
          return http.Response(
            jsonEncode(
              r.url.path.endsWith('/user')
                  ? user(b)
                  : {
                      'access_token': jwt(
                        b,
                        DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
                      ),
                      'refresh_token': 'synthetic-foreign',
                      'expires_in': 3600,
                      'token_type': 'bearer',
                      'user': user(b),
                    },
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      String? owner;
      final result = await ManualDevSessionChecks.restoreForConnection(
        client: sdk,
        create: () => SupabaseClient(
          'https://example.invalid',
          'synthetic',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
        restore: () async {
          owner = await ManualDevSessionChecks.restoreVerified(
            client: sdk,
            vault: vault,
            expectedOwner: kind == 'wrong_stored_owner' ? b : a,
          );
        },
        closeOwner: () {
          owner = null;
        },
      );
      expect(result.restoreError, isNotNull);
      expect(owner, isNull);
      expect(result.client.auth.currentSession, isNull);
      expect(memory.data, original);
      if (kind == 'wrong_stored_owner') expect(requests, 0);
      await result.client.dispose();
    });
  }
  test('SDK local signOut calls server revoke; dispose does not', () async {
    final paths = <String>[];
    final sdk = SupabaseClient(
      'https://example.invalid',
      'synthetic',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        paths.add(r.url.path);
        return http.Response('{}', 200);
      }),
    );
    await sdk.auth.recoverSession(jsonEncode(stored(false).toJson()));
    await sdk.auth.signOut(scope: SignOutScope.local);
    expect(paths.any((p) => p.endsWith('/logout')), isTrue);
    await sdk.dispose();
  });
}

