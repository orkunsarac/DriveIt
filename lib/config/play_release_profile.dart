/// One explicit artifact profile, not a server activation switch.
abstract final class PlayReleaseProfile {
  static const name = String.fromEnvironment('DRIVEIT_RELEASE_PROFILE');
  static const selected = name == 'PLAY_CLOSED_BETA';
  static const isolated = bool.fromEnvironment('DRIVEIT_ISOLATED_ANDROID_TEST');
  static const prodRef = 'arwnbogcswisfesayosy';
  static const devRef = 'viqngnjfgknpxtoapzcg';

  static bool permits({
    required String profile,
    required String applicationId,
    required String url,
    required String approvedRef,
    required bool isolated,
    required bool release,
  }) {
    if (profile != 'PLAY_CLOSED_BETA' || !release) return false;
    final ref = isolated ? devRef : prodRef;
    return applicationId ==
            (isolated
                ? 'com.example.driveit_project.isolated_test'
                : 'com.osaracx.driveit') &&
        approvedRef == prodRef &&
        url == 'https://$ref.supabase.co';
  }
}
