import 'package:driveit_project/config/supabase_bootstrap.dart';
import 'package:driveit_project/features/dev_acceptance/isolated_dev_profile_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool permits({
    String url = IsolatedDevProfilePolicy.devUrl,
    String key = 'sb_publishable_fixture_only',
    bool auth = true,
    bool conflict = false,
    bool debug = true,
    bool play = false,
    String package = 'com.example.driveit_project.isolated_test',
  }) => SupabaseBootstrap.permitsBootstrapProfile(
    authEnabled: auth,
    conflictingFeature: conflict,
    testProfileEnabled: true,
    isolatedAndroidTest: true,
    android: true,
    debug: debug,
    playRelease: play,
    applicationId: package,
    url: url,
    publishableKey: key,
    mapsAcceptance: false,
  );

  test('bootstrap accepts the explicit isolated DEV Auth configuration', () {
    expect(permits(), isTrue);
  });

  test('bootstrap rejects invalid or disabled isolated DEV Auth', () {
    expect(permits(url: 'https://wrong.supabase.co'), isFalse);
    expect(permits(url: 'https://arwnbogcswisfesayosy.supabase.co'), isFalse);
    expect(permits(key: ''), isFalse);
    expect(permits(auth: false), isFalse);
    expect(permits(conflict: true), isFalse);
    expect(permits(debug: false), isFalse);
    expect(permits(play: true), isFalse);
    expect(permits(package: 'com.example.driveit_project'), isFalse);
  });
}
