import 'package:driveit_project/features/dev_acceptance/isolated_dev_profile_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const package = 'com.example.driveit_project.isolated_test';

  bool permits({
    bool enabled = true,
    bool isolated = true,
    bool android = true,
    bool debug = true,
    bool play = false,
    String applicationId = package,
    String url = '',
    String key = '',
    bool maps = false,
    bool auth = false,
  }) => IsolatedDevProfilePolicy.permits(
    testProfileEnabled: enabled,
    isolatedAndroidTest: isolated,
    android: android,
    debug: debug,
    playRelease: play,
    applicationId: applicationId,
    supabaseUrl: url,
    supabasePublishableKey: key,
    mapsAcceptance: maps,
    auth: auth,
  );

  test('permits only isolated offline Android debug profile', () {
    expect(permits(), isTrue);
    expect(permits(enabled: false), isFalse);
    expect(permits(isolated: false), isFalse);
    expect(permits(android: false), isFalse);
    expect(permits(debug: false), isFalse);
    expect(permits(play: true), isFalse);
    expect(permits(applicationId: 'com.example.driveit_project'), isFalse);
    expect(permits(url: 'https://prod.example.supabase.co'), isFalse);
    expect(permits(key: 'publishable-test-key'), isFalse);
    expect(permits(maps: true), isFalse);
  });

  test(
    'Auth requires explicit isolated Android debug and exact DEV target',
    () {
      const dev = IsolatedDevProfilePolicy.devUrl;
      const key = 'sb_publishable_fixture_only';
      expect(permits(auth: true, url: dev, key: key), isTrue);
      expect(permits(url: dev, key: key), isFalse);
      expect(permits(auth: true, url: '$dev/', key: key), isFalse);
      expect(permits(auth: true, url: dev, key: ''), isFalse);
      expect(permits(auth: true, url: 'https://arwnbogcswisfesayosy.supabase.co', key: key), isFalse);
      expect(permits(auth: true, url: dev, key: 'sb_secret_fixture'), isFalse);
      expect(permits(auth: true, url: dev, key: key, debug: false), isFalse);
      expect(permits(auth: true, url: dev, key: key, play: true), isFalse);
      expect(permits(auth: true, url: dev, key: key, isolated: false), isFalse);
      expect(permits(auth: true, url: dev, key: key, enabled: false), isFalse);
    },
  );
}
