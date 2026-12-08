import 'package:flutter/foundation.dart';

/// Fail-closed policy for the interactive, local-only A55 development profile.
abstract final class IsolatedDevProfilePolicy {
  static const enabled = bool.fromEnvironment('DRIVEIT_ISOLATED_DEV_APP');
  static const isolatedAndroidTest = bool.fromEnvironment(
    'DRIVEIT_ISOLATED_ANDROID_TEST',
  );

  static bool permits({
    required bool testProfileEnabled,
    required bool isolatedAndroidTest,
    required bool android,
    required bool debug,
    required bool playRelease,
    required String applicationId,
    required String supabaseUrl,
    required String supabasePublishableKey,
    required bool mapsAcceptance,
  }) =>
      testProfileEnabled &&
      isolatedAndroidTest &&
      android &&
      debug &&
      !playRelease &&
      !mapsAcceptance &&
      applicationId == 'com.example.driveit_project.isolated_test' &&
      supabaseUrl.isEmpty &&
      supabasePublishableKey.isEmpty;

  static bool get currentBuildIsDebug => kDebugMode;
}
