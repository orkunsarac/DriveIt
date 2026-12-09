import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:driveit_project/features/dev_acceptance/manual_dev_session_checks.dart';
import 'package:driveit_project/services/owner_session_vault.dart';

class VolatileVault implements OwnerSessionStorage {
  String? raw;
  @override
  Future<String?> read() async => raw;
  @override
  Future<void> write(String v) async {
    raw = v;
  }

  @override
  Future<void> clear() async {
    raw = null;
  }
}

void main() {
  test(
    'LIVE DEV manual restore, refresh, recreation, profile and local revoke',
    () async {
      final key = Platform.environment['DRIVEIT_SESSION_KEY'] ?? '',
          email = Platform.environment['DRIVEIT_SESSION_EMAIL'] ?? '',
          password = Platform.environment['DRIVEIT_SESSION_PASSWORD'] ?? '';
      if (!key.startsWith('sb_publishable_') ||
          email.isEmpty ||
          password.isEmpty) {
        fail('BLOCKED: approved local DEV test credentials are missing');
      }
      SupabaseClient create() => SupabaseClient(
        'https://viqngnjfgknpxtoapzcg.supabase.co',
        key,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      var sdk = create();
      final vault = OwnerSessionVault(VolatileVault());
      try {
        final signed = await sdk.auth.signInWithPassword(
          email: email,
          password: password,
        );
        if (signed.session == null || signed.user == null) {
          fail('DEV sign-in returned no session');
        }
        final uid = signed.user!.id;
        await vault.save(signed.session!);
        sdk = await ManualDevSessionChecks.recreate(sdk, create);
        final restored = await ManualDevSessionChecks.restoreVerified(
          client: sdk,
          vault: vault,
          expectedOwner: uid,
        );
        expect(
          restored == uid,
          isTrue,
          reason: 'restored owner must be server verified',
        );
        final profile = await sdk
            .from('profiles')
            .select('id')
            .eq('id', uid)
            .single();
        expect(profile['id'] == uid, isTrue);
        final before = await vault.load();
        sdk = await ManualDevSessionChecks.recreate(sdk, create);
        expect(
          await ManualDevSessionChecks.restoreVerified(
                client: sdk,
                vault: vault,
                expectedOwner: uid,
                forceRefresh: true,
              ) ==
              uid,
          isTrue,
        );
        final rotated = await vault.load();
        expect(
          rotated!.refreshToken != before!.refreshToken,
          isTrue,
          reason: 'first controlled refresh must rotate token',
        );
        sdk = await ManualDevSessionChecks.recreate(sdk, create);
        expect(
          await ManualDevSessionChecks.restoreVerified(
                client: sdk,
                vault: vault,
                expectedOwner: uid,
              ) ==
              uid,
          isTrue,
        );
        // Revoke only this test-created session; no existing account sessions are used.
        await sdk.auth.signOut(scope: SignOutScope.local);
        sdk = await ManualDevSessionChecks.recreate(sdk, create);
        var rejected = false;
        try {
          await ManualDevSessionChecks.restoreVerified(
            client: sdk,
            vault: vault,
            expectedOwner: uid,
          );
        } on AuthException catch (e) {
          rejected =
              e.code == 'session_not_found' ||
              e.code == 'refresh_token_not_found';
        }
        expect(
          rejected,
          isTrue,
          reason: 'revoked session must not authorize owner',
        );
      } on AuthException catch (e) {
        final code = e.code ?? 'unknown';
        fail(
          'DEV Auth failed: ${RegExp(r"^[a-z_]{1,64}$").hasMatch(code) ? code : 'suppressed'}',
        );
      } catch (e) {
        if (e is TestFailure) rethrow;
        fail(
          'DEV operation failed (${e.runtimeType}); sensitive details suppressed',
        );
      } finally {
        if (sdk.auth.currentSession != null) {
          try {
            await sdk.auth.signOut(scope: SignOutScope.local);
          } catch (_) {}
        }
        await sdk.dispose();
      }
    },
    skip: Platform.environment['DRIVEIT_RUN_LIVE_SESSION_TEST'] == 'true'
        ? false
        : 'Requires explicit DRIVEIT_RUN_LIVE_SESSION_TEST=true opt-in.',
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
