import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'driveit_auth_callback.dart';
import 'play_auth_runtime_policy.dart';
import 'supabase_environment_policy.dart';
import 'supabase_public_key_policy.dart';
import 'play_release_profile.dart';
import '../features/dev_acceptance/isolated_dev_profile_policy.dart';
import 'isolated_dev_auth_transport.dart';

/// Compile-time client configuration. Only the public publishable key belongs
/// in a client app; secret/service-role keys must never be supplied here.
abstract final class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  static bool get isConfigured => url.isNotEmpty && publishableKey.isNotEmpty;

  static List<String> get missingValues => [
    if (url.isEmpty) 'SUPABASE_URL',
    if (publishableKey.isEmpty) 'SUPABASE_PUBLISHABLE_KEY',
  ];
}

/// Initializes Supabase only when both public client values are supplied.
/// Failure is non-fatal so all local DriveIt features remain available.
abstract final class SupabaseBootstrap {
  /// Explicit kill switch for isolated Android integration-test builds. Even
  /// if somebody accidentally supplies real dart-defines, tests stay offline.
  static const isIsolatedAndroidTest = bool.fromEnvironment(
    'DRIVEIT_ISOLATED_ANDROID_TEST',
  );

  static bool _initialized = false;
  static bool _isPlayPackage = false;

  static bool get isInitialized => _initialized;
  static bool get isIsolatedDevAuth =>
      _initialized && IsolatedDevProfilePolicy.authEnabled;
  static bool get isCloudDataEnabled => _initialized && !isIsolatedDevAuth;
  static bool get isPlayPackage => _isPlayPackage;
  static String _applicationId = 'com.osaracx.driveit';
  static String get applicationId => _applicationId;
  static bool get usesControlledAuth =>
      _isPlayPackage || (_initialized && PlayReleaseProfile.selected);

  // The default artifact remains closed. Only the validated release profile
  // selects controlled Auth; Gradle and native package markers also agree.
  static const playAuthEnabled = PlayReleaseProfile.selected;

  static FlutterAuthClientOptions get authOptions => FlutterAuthClientOptions(
    authFlowType: AuthFlowType.pkce,
    detectSessionInUriPredicate: DriveItAuthCallback.accepts,
  );

  // Delivery, vault restore and refresh are coordinated by the owner runtime;
  // SDK automatic handlers must remain off in both profile targets.
  static FlutterAuthClientOptions get playAuthOptions =>
      const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        detectSessionInUri: false,
        persistSession: false,
        autoRefreshToken: false,
      );

  @visibleForTesting
  static bool permitsBootstrapProfile({
    required bool authEnabled,
    required bool conflictingFeature,
    required bool testProfileEnabled,
    required bool isolatedAndroidTest,
    required bool android,
    required bool debug,
    required bool playRelease,
    required String applicationId,
    required String url,
    required String publishableKey,
    required bool mapsAcceptance,
  }) {
    if (!authEnabled) return !isolatedAndroidTest || playRelease;
    return !conflictingFeature &&
        IsolatedDevProfilePolicy.permits(
          testProfileEnabled: testProfileEnabled,
          isolatedAndroidTest: isolatedAndroidTest,
          android: android,
          debug: debug,
          playRelease: playRelease,
          applicationId: applicationId,
          supabaseUrl: url,
          supabasePublishableKey: publishableKey,
          auth: authEnabled,
          mapsAcceptance: mapsAcceptance,
        );
  }

  static Future<bool> initializeIfConfigured() async {
    if (_initialized) return true;
    if (isIsolatedAndroidTest &&
        !PlayReleaseProfile.selected &&
        !IsolatedDevProfilePolicy.authEnabled) {
      if (kDebugMode) {
        debugPrint(
          '[SUPABASE] Disabled in isolated Android integration tests.',
        );
      }
      return false;
    }
    if (!SupabaseConfig.isConfigured) {
      if (kDebugMode) {
        debugPrint(
          '[SUPABASE] Not configured; missing ${SupabaseConfig.missingValues.join(', ')}. '
          'Continuing with local DriveIt features.',
        );
      }
      return false;
    }

    try {
      if (!SupabasePublicKeyPolicy.permits(SupabaseConfig.publishableKey)) {
        throw StateError('Supabase client key is not a publishable key');
      }
      final package = await PackageInfo.fromPlatform();
      if (!permitsBootstrapProfile(
        authEnabled: IsolatedDevProfilePolicy.authEnabled,
        conflictingFeature: IsolatedDevProfilePolicy.conflictingFeature,
        testProfileEnabled: IsolatedDevProfilePolicy.enabled,
        isolatedAndroidTest: isIsolatedAndroidTest,
        android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
        debug: kDebugMode,
        playRelease: PlayReleaseProfile.selected,
        applicationId: package.packageName,
        url: SupabaseConfig.url,
        publishableKey: SupabaseConfig.publishableKey,
        mapsAcceptance: const bool.fromEnvironment(
          'DRIVEIT_ISOLATED_MAPS_ACCEPTANCE',
        ),
      )) {
        throw StateError('Isolated DEV Auth configuration rejected');
      }
      if (PlayReleaseProfile.name.isNotEmpty && !PlayReleaseProfile.selected) {
        throw StateError('Unknown release profile');
      }
      if (PlayReleaseProfile.selected &&
          !PlayReleaseProfile.permits(
            profile: PlayReleaseProfile.name,
            applicationId: package.packageName,
            url: SupabaseConfig.url,
            approvedRef: const String.fromEnvironment(
              'DRIVEIT_APPROVED_PROD_PROJECT_REF',
            ),
            isolated: isIsolatedAndroidTest,
            release: kReleaseMode,
          )) {
        throw StateError('Release profile target mismatch');
      }
      if (!PlayAuthRuntimePolicy.permitsBootstrap(
        applicationId: package.packageName,
        playAuthEnabled: playAuthEnabled,
      )) {
        throw StateError('Play Auth runtime is disabled');
      }
      if (!SupabaseEnvironmentPolicy.permits(
        applicationId: package.packageName,
        url: SupabaseConfig.url,
        strictDev: package.packageName != 'com.osaracx.driveit',
      )) {
        throw StateError('Supabase environment does not match application');
      }
      DriveItAuthCallback.configureForApplicationId(package.packageName);
      await Supabase.initialize(
        url: SupabaseConfig.url,
        publishableKey: SupabaseConfig.publishableKey,
        httpClient: IsolatedDevProfilePolicy.authEnabled
            ? IsolatedDevAuthTransport()
            : null,
        authOptions:
            package.packageName == 'com.osaracx.driveit' ||
                PlayReleaseProfile.selected
            ? playAuthOptions
            : authOptions,
        // Supabase's debug callback logger can include incoming URI details.
        // Keep Auth codes and callback parameters out of application logs.
        debug: false,
      );
      _isPlayPackage = package.packageName == 'com.osaracx.driveit';
      _applicationId = package.packageName;
      _initialized = true;
      if (kDebugMode) debugPrint('[SUPABASE] Client initialized.');
      return true;
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          '[SUPABASE] Initialization failed (${error.runtimeType}); '
          'continuing with local DriveIt features.',
        );
        debugPrintStack(
          label: '[SUPABASE] Initialization stack',
          stackTrace: stackTrace,
        );
      }
      return false;
    }
  }
}
