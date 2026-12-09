import 'package:flutter/foundation.dart';

/// Policy for the interactive A55 development profile.
abstract final class IsolatedDevProfilePolicy {
  static const enabled = bool.fromEnvironment('DRIVEIT_ISOLATED_DEV_APP');
  static const authEnabled = bool.fromEnvironment('DRIVEIT_ISOLATED_DEV_AUTH');
  static const devUrl = 'https://viqngnjfgknpxtoapzcg.supabase.co';
  static const conflictingFeature =
      bool.fromEnvironment('DRIVEIT_LOCAL_OWNER_ACTIVATION') ||
      bool.fromEnvironment('DRIVEIT_ACCOUNT_SYNC_ENABLED') ||
      bool.fromEnvironment('DRIVEIT_ACCOUNT_DELETE_ENABLED') ||
      bool.fromEnvironment('DRIVEIT_ACCOUNT_DELETION_ENABLED') ||
      bool.fromEnvironment('DRIVEIT_GROUP_DRIVE_ENABLED') ||
      bool.fromEnvironment('DRIVEIT_MANUAL_DEV_ACCEPTANCE');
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
    bool auth = false,
  }) =>
      testProfileEnabled &&
      isolatedAndroidTest &&
      android &&
      debug &&
      !playRelease &&
      !mapsAcceptance &&
      applicationId == 'com.example.driveit_project.isolated_test' &&
      (auth
          ? supabaseUrl == devUrl &&
                RegExp(
                  r'^sb_publishable_[A-Za-z0-9_-]+$',
                ).hasMatch(supabasePublishableKey)
          : supabaseUrl.isEmpty && supabasePublishableKey.isEmpty);

  static bool get currentBuildIsDebug => kDebugMode;
}
