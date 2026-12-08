import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:http/http.dart' as http;
import 'package:driveit_project/main.dart';
import 'package:driveit_project/config/play_release_profile.dart';
import 'package:driveit_project/config/supabase_bootstrap.dart';
import 'package:driveit_project/config/local_ownership_gate.dart';
import 'package:driveit_project/services/production_owner_runtime_factory.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'isolated DEV uses the real closed-beta startup and controlled Auth',
    (tester) async {
      expect(PlayReleaseProfile.selected, isTrue);
      expect(PlayReleaseProfile.isolated, isTrue);
      expect(LocalOwnershipGate.syntheticRuntimeAvailable, isFalse);
      expect(ProductionOwnerRuntimeFactory.accountSyncEnabled, isTrue);
      expect(ProductionOwnerRuntimeFactory.accountDeletionEnabled, isTrue);
      expect(ProductionOwnerRuntimeFactory.accountGroupDriveEnabled, isFalse);
      expect(
        await const MethodChannel(
          'driveit/device_archive_security',
        ).invokeMethod<bool>('isLocalProductionOwnerRuntime'),
        isTrue,
      );
      final runtime =
          await startDriveIt(); // No injected owner/Auth/GPS dependencies.
      await tester.pump(const Duration(seconds: 1));
      expect(SupabaseBootstrap.isInitialized, isTrue);
      expect(SupabaseBootstrap.usesControlledAuth, isTrue);
      expect(
        SupabaseBootstrap.applicationId,
        'com.example.driveit_project.isolated_test',
      );
      expect(SupabaseConfig.url, 'https://viqngnjfgknpxtoapzcg.supabase.co');
      expect(SupabaseBootstrap.playAuthOptions.autoRefreshToken, isFalse);
      expect(SupabaseBootstrap.playAuthOptions.persistSession, isFalse);
      expect(SupabaseBootstrap.playAuthOptions.detectSessionInUri, isFalse);
      // GET only: proves the pinned DEV target/key reaches real Auth; no signup/mail/data mutation.
      final response = await http
          .get(
            Uri.parse('${SupabaseConfig.url}/auth/v1/settings'),
            headers: {'apikey': SupabaseConfig.publishableKey},
          )
          .timeout(const Duration(seconds: 20));
      expect(response.statusCode, 200);
      if (runtime != null && !await runtime.dependencies.producerRunning()) {
        await runtime.closeAfterProducerDetached();
      }
      // Legal/onboarding and real-account callback acceptance are deliberately not bypassed.
    },
  );
}
