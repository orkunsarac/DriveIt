import 'package:flutter_test/flutter_test.dart';
import 'package:driveit_project/config/play_release_profile.dart';
import 'package:driveit_project/config/local_ownership_gate.dart';
import 'package:driveit_project/config/supabase_bootstrap.dart';
import 'package:driveit_project/services/production_owner_runtime_factory.dart';
import 'package:driveit_project/services/account_deletion_runtime.dart';

void main() {
  bool permits({
    String profile = 'PLAY_CLOSED_BETA',
    String id = 'com.osaracx.driveit',
    String url = 'https://arwnbogcswisfesayosy.supabase.co',
    String ref = 'arwnbogcswisfesayosy',
    bool isolated = false,
    bool release = true,
  }) => PlayReleaseProfile.permits(
    profile: profile,
    applicationId: id,
    url: url,
    approvedRef: ref,
    isolated: isolated,
    release: release,
  );

  test('one profile binds only Play PROD or isolated DEV release', () {
    expect(permits(), isTrue);
    expect(
      permits(
        id: 'com.example.driveit_project.isolated_test',
        url: 'https://viqngnjfgknpxtoapzcg.supabase.co',
        isolated: true,
      ),
      isTrue,
    );
    expect(permits(profile: ''), isFalse);
    expect(permits(profile: 'PLAY_CLOSED_BETAA'), isFalse);
    expect(permits(release: false), isFalse);
    expect(permits(ref: ''), isFalse);
    expect(permits(ref: 'aaaaaaaaaaaaaaaaaaaa'), isFalse);
    expect(permits(url: 'https://viqngnjfgknpxtoapzcg.supabase.co'), isFalse);
    expect(permits(id: 'com.example.driveit_project'), isFalse);
    expect(
      permits(id: 'com.example.driveit_project.isolated_test', isolated: true),
      isFalse,
    );
    for (final suffix in ['/', '?x=1', '.evil.test']) {
      expect(
        permits(url: 'https://arwnbogcswisfesayosy.supabase.co$suffix'),
        isFalse,
      );
    }
  });

  test(
    'selected profile uses existing production owner and all account capabilities',
    () {
      expect(SupabaseBootstrap.playAuthEnabled, PlayReleaseProfile.selected);
      expect(
        ProductionOwnerRuntimeFactory.accountSyncEnabled,
        PlayReleaseProfile.selected,
      );
      expect(
        ProductionOwnerRuntimeFactory.accountDeletionEnabled,
        PlayReleaseProfile.selected,
      );
      expect(ProductionOwnerRuntimeFactory.accountGroupDriveEnabled, isFalse);
      expect(
        LocalOwnershipGate.localProductionActivation,
        PlayReleaseProfile.selected,
      );
      expect(
        LocalOwnershipGate.production.enabled,
        PlayReleaseProfile.selected,
      );
      if (PlayReleaseProfile.selected) {
        expect(LocalOwnershipGate.syntheticRuntimeAvailable, isFalse);
        expect(() => LocalOwnershipGate.synthetic(), throwsStateError);
      }
      expect(SupabaseBootstrap.playAuthOptions.autoRefreshToken, isFalse);
      expect(SupabaseBootstrap.playAuthOptions.persistSession, isFalse);
      expect(SupabaseBootstrap.playAuthOptions.detectSessionInUri, isFalse);
      // No ready, server-verified owner exists in this process.
      expect(AccountDeletionRuntime.enabled, isFalse);
      expect(AccountDeletionRuntime.recoveryEnabled, isFalse);
    },
  );
}
