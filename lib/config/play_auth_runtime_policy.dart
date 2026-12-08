/// Play Auth requires the explicit artifact profile and a bound owner runtime.
abstract final class PlayAuthRuntimePolicy {
  static bool permitsBootstrap({
    required String applicationId,
    required bool playAuthEnabled,
  }) => applicationId != 'com.osaracx.driveit' || playAuthEnabled;

  static bool permitsIdentityChange({
    required bool isPlay,
    required bool ownerBound,
  }) => !isPlay || ownerBound;
}
