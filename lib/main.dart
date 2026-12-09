import 'dart:async';
import 'dart:io' show Platform;
import 'config/local_ownership_gate.dart';
import 'config/driveit_auth_callback.dart';
import 'services/local_ownership_bootstrap.dart';
import 'services/device_drive_archive.dart';
import 'services/android_device_archive_authorizer.dart';
import 'services/local_owner_lifecycle.dart';
import 'services/owner_auth_callback_delivery.dart';
import 'services/owner_auth_link_listener.dart';
import 'widgets/owner_personal_navigator.dart';

import 'services/foreground_service.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'models/route_point.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'models/drive_session.dart';
import 'features/my_world/persistence/my_world_hive.dart';
import 'features/my_world/services/my_world_settings_service.dart';
import 'services/drive_score_storage_service.dart';
import 'services/drive_telemetry_storage_service.dart';
import 'services/profile_storage_service.dart';
import 'config/supabase_bootstrap.dart';
import 'services/supabase_account_service.dart';
import 'features/my_world/services/my_world_runtime.dart';
import 'features/onboarding/screens/onboarding_screen.dart';
import 'features/account/screens/driveit_password_recovery_screen.dart';
import 'screens/home_screen.dart';
import 'screens/drive_recovery_screen.dart';
import 'services/drive_recovery_status.dart';
import 'services/career_contribution_repository.dart';
import 'services/local_lifecycle_journal.dart';
import 'features/world_publish/segments/planet_segment_outbox.dart';
import 'features/my_world/repositories/world_source_snapshot_repository.dart';
import 'features/group_drive/group_drive_service.dart';
import 'features/group_drive/group_gps_source.dart';
import 'services/production_owner_runtime_factory.dart';
import 'services/install_onboarding_store.dart';
import 'services/account_deletion_runtime.dart';
import 'config/play_release_profile.dart';
import 'features/dev_acceptance/isolated_maps_acceptance_screen.dart';
import 'features/dev_acceptance/isolated_dev_profile_policy.dart';
import 'features/dev_acceptance/isolated_dev_sample_data.dart';
import 'features/dev_acceptance/isolated_dev_legal_fixture.dart';

void main() async {
  await startDriveIt();
}

/// The application entry point is shared by main and isolated acceptance.
/// Production remains OFF; an enabled gate requires the complete composition.
Future<ControlledOwnershipRuntime?> startDriveIt({
  LocalOwnershipGate gate = LocalOwnershipGate.production,
  ControlledOwnershipDependencies? controlled,
  SavedDriveArchiveSource? archiveSource,
  Future<Set<String>> Function()? unfinishedArchiveDrives,
  DeviceArchiveAuthorizer? archiveAuthorizer,
  void Function(Widget) mountApplication = runApp,
  Future<void> Function()? legacyBootstrap,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  const mapsAcceptance = bool.fromEnvironment(
    'DRIVEIT_ISOLATED_MAPS_ACCEPTANCE',
  );
  if (IsolatedDevProfilePolicy.enabled ||
      IsolatedDevProfilePolicy.authEnabled) {
    final package = await PackageInfo.fromPlatform();
    final permitted = IsolatedDevProfilePolicy.permits(
      testProfileEnabled: IsolatedDevProfilePolicy.enabled,
      isolatedAndroidTest: IsolatedDevProfilePolicy.isolatedAndroidTest,
      android: Platform.isAndroid,
      debug: IsolatedDevProfilePolicy.currentBuildIsDebug,
      playRelease: PlayReleaseProfile.selected,
      applicationId: package.packageName,
      supabaseUrl: SupabaseConfig.url,
      supabasePublishableKey: SupabaseConfig.publishableKey,
      mapsAcceptance: mapsAcceptance,
      auth: IsolatedDevProfilePolicy.authEnabled,
    );
    final nativePermitted = await const MethodChannel(
      'driveit/device_archive_security',
    ).invokeMethod<bool>('isIsolatedDevProfileAllowed');
    if (!permitted ||
        nativePermitted != true ||
        gate.enabled ||
        controlled != null ||
        IsolatedDevProfilePolicy.conflictingFeature) {
      throw StateError('Isolated DEV app profile guard rejected this build');
    }
  }
  if (mapsAcceptance) {
    if (!Platform.isAndroid ||
        !PlayReleaseProfile.isolated ||
        PlayReleaseProfile.selected ||
        gate.enabled ||
        controlled != null) {
      throw StateError(
        'Maps acceptance is restricted to isolated Android builds',
      );
    }
    runApp(const DriveItApp(initialScreen: IsolatedMapsAcceptanceScreen()));
    return null;
  }
  if (PlayReleaseProfile.name.isNotEmpty && !PlayReleaseProfile.selected) {
    throw StateError('Unknown release profile');
  }
  if (PlayReleaseProfile.selected && controlled != null) {
    throw StateError('Release profile forbids injected owner dependencies');
  }
  if (controlled == null && gate.enabled) {
    if (!LocalOwnershipGate.localProductionActivation) {
      throw StateError('Production owner dependencies are not enabled');
    }
    if (Platform.isAndroid &&
        await const MethodChannel(
              'driveit/device_archive_security',
            ).invokeMethod<bool>('isLocalProductionOwnerRuntime') !=
            true) {
      throw StateError('Local production owner activation is not verified');
    }
    await ForegroundService.init();
  }
  if (controlled == null && !IsolatedDevProfilePolicy.enabled)
    await AccountDeletionRuntime.recoverLocalErasureAtStartup();
  if (!gate.enabled) {
    return LocalOwnershipBootstrap.run(
      gate: gate,
      legacyBootstrap: legacyBootstrap ?? _legacyBootstrap,
    );
  }
  if (controlled == null) {
    return _startProductionOwnerRuntime(
      gate: gate,
      mountApplication: mountApplication,
      legacyBootstrap: legacyBootstrap ?? _legacyBootstrap,
    );
  }
  // Controlled Android activation is test-only and cannot run in the real
  // application's sandbox, even if a caller supplies synthetic dependencies.
  if (Platform.isAndroid) {
    if (!SupabaseBootstrap.isIsolatedAndroidTest ||
        await const MethodChannel(
              'driveit/device_archive_security',
            ).invokeMethod<bool>('isIsolatedControlledRuntime') !=
            true) {
      throw StateError('Controlled Android runtime requires isolated package');
    }
  }
  if (archiveSource == null ||
      unfinishedArchiveDrives == null ||
      controlled.writerFence == null) {
    throw StateError('Owner application dependencies incomplete');
  }
  // Restore Auth before opening any personal store. A missing session is the
  // guest owner selected on onboarding page five (or an existing guest install).
  final auth = await controlled.restoreAuth();
  LocalOwnerLifecycle.ownerFor(auth.userId);
  if ((await unfinishedArchiveDrives()).isNotEmpty) {
    throw StateError('Legacy GPS recovery required before owner activation');
  }
  final dependencies = ControlledOwnershipDependencies(
    restoreAuth: () async => auth,
    descriptor: controlled.descriptor,
    databaseFactory: controlled.databaseFactory,
    openStore: controlled.openStore,
    producerRunning: controlled.producerRunning,
    attachForeground: controlled.attachForeground,
    detachForeground: controlled.detachForeground,
    writerFence: controlled.writerFence,
    worldRoadMatching: controlled.worldRoadMatching,
    groupDriveServiceForTesting: controlled.groupDriveServiceForTesting,
    groupDriveService: controlled.groupDriveService,
    restoreSession: controlled.restoreSession,
  );
  final runtime = (await LocalOwnershipBootstrap.run(
    gate: gate,
    legacyBootstrap: () async => throw StateError('Shared storage forbidden'),
    controlled: dependencies,
  ))!;
  try {
    // A supplied attach callback must actually bind this runtime. Never inspect
    // the legacy global journal when the controlled composition is incomplete.
    ForegroundService.requireOwnerLease(runtime.owner.lease);
    await initializeDateFormatting('tr_TR');
    await ForegroundService.init();
    SupabaseAccountService.instance.startIdentitySync();
    final recovery = await ForegroundService.inspectRecovery();
    mountApplication(
      DriveItApp(
        ownerRuntime: runtime,
        groupDriveServiceForTesting: dependencies.groupDriveServiceForTesting,
        ownerInitialRoute:
            recovery.canStartNewDrive &&
                runtime.owner.lease.pendingDriveFinalizations().isEmpty
            ? '/'
            : '/drive',
        deviceArchiveLoader: (lease) => runtime.owner.withOwnerOperation((
          current,
        ) async {
          lease.requireCurrent();
          if (!identical(current, lease)) {
            throw StateError('Archive owner changed');
          }
          final archive = await DeviceDriveArchiveSnapshot.prepare(
            source: archiveSource,
            writers: controlled.writerFence!,
            unfinishedDriveIds: () async => {
              ...await unfinishedArchiveDrives(),
              ...((await runtime.gps.journal.recoverableSessions()).map(
                (s) => s.id,
              )),
              if (await runtime.gps.journal.active() case final session?)
                session.id,
              if (await controlled.producerRunning()) 'native_producer_running',
            },
          );
          lease.requireCurrent();
          return DeviceDriveArchiveAccess(
            gate: gate,
            snapshot: archive,
            authorizer: archiveAuthorizer ?? AndroidDeviceArchiveAuthorizer(),
          );
        }),
      ),
    );
    return runtime;
  } catch (_) {
    // Never detach or close a running producer on a failed UI composition.
    // Its immutable journal remains the recovery authority.
    if (!await controlled.producerRunning()) {
      await runtime.closeAfterProducerDetached();
    }
    rethrow;
  }
}

Future<ControlledOwnershipRuntime?> _startProductionOwnerRuntime({
  required LocalOwnershipGate gate,
  required void Function(Widget) mountApplication,
  required Future<void> Function() legacyBootstrap,
}) async {
  if (!LocalOwnershipGate.localProductionActivation || !gate.enabled) {
    throw StateError('Production owner gate configuration invalid');
  }
  // A pre-existing legacy capture/recovery remains on the legacy UI until it
  // is explicitly completed. The new journal never adopts it.
  final legacyRecovery = await ForegroundService.inspectRecovery();
  final composition = await ProductionOwnerRuntimeFactory.create();
  if (composition.legacyRecoveryRequired || !legacyRecovery.canStartNewDrive) {
    await legacyBootstrap();
    return null;
  }

  final onboardingStore = await InstallOnboardingStore.open();
  if (!onboardingStore.isCompleted) {
    mountApplication(
      DriveItApp(
        initialScreen: OnboardingScreen(
          loadLocalProfile: false,
          installCompletionWriter: onboardingStore.markCompleted,
          profileReadyLoader: () async => false,
          onEnterApp: () {
            unawaited(
              _startProductionOwnerRuntime(
                gate: gate,
                mountApplication: mountApplication,
                legacyBootstrap: legacyBootstrap,
              ),
            );
          },
        ),
      ),
    );
    return null;
  }

  final auth = composition.auth;
  if (auth.userId != null) {
    LocalOwnerLifecycle.ownerFor(auth.userId); // Validate the actual Auth UUID.
  }
  final dependencies = composition.controlledBootstrap;
  final runtime = (await LocalOwnershipBootstrap.run(
    gate: gate,
    legacyBootstrap: () async =>
        throw StateError('Shared storage fallback is forbidden'),
    controlled: dependencies,
  ))!;
  try {
    ForegroundService.requireOwnerLease(runtime.owner.lease);
    await initializeDateFormatting('tr_TR');
    SupabaseAccountService.instance.startIdentitySync();
    final recovery = await ForegroundService.inspectRecovery();
    mountApplication(
      DriveItApp(
        ownerRuntime: runtime,
        installationOnboardingCompleted: true,
        ownerInitialRoute:
            recovery.canStartNewDrive &&
                runtime.owner.lease.pendingDriveFinalizations().isEmpty
            ? '/'
            : '/drive',
        deviceArchiveLoader: (lease) => runtime.owner.withOwnerOperation((
          current,
        ) async {
          lease.requireCurrent();
          if (!identical(current, lease)) {
            throw StateError('Archive owner changed');
          }
          Future<bool> sourceIsQuiescent() async {
            if (!lease.isCurrent || await dependencies.producerRunning()) {
              return false;
            }
            if (await runtime.gps.journal.active() != null ||
                (await runtime.gps.journal.recoverableSessions()).isNotEmpty) {
              return false;
            }
            return lease.isCurrent;
          }

          final snapshot = await loadLegacyDeviceDriveArchiveSnapshot(
            sourceIsQuiescent: sourceIsQuiescent,
          );
          lease.requireCurrent();
          return DeviceDriveArchiveAccess(
            gate: gate,
            snapshot: snapshot,
            authorizer: AndroidDeviceArchiveAuthorizer(),
          );
        }),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(runtime.processWorldJobs());
    });
    return runtime;
  } catch (_) {
    if (!await dependencies.producerRunning()) {
      await runtime.closeAfterProducerDetached();
    }
    rethrow;
  }
}

Future<void> _legacyBootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
  ]);

  await Hive.initFlutter();

  Hive.registerAdapter(DriveSessionAdapter());
  Hive.registerAdapter(RoutePointAdapter());
  DriveTelemetryHive.registerAdapters(Hive);
  DriveScoreHive.registerAdapters(Hive);
  MyWorldHive.registerAdapters(Hive);

  await Hive.openBox<DriveSession>('drives');
  await Hive.openBox<dynamic>('career_totals');
  await Hive.openBox<dynamic>('symbolic_routes');
  // Drive names live in their own box so the existing DriveSession adapter
  // and all previously stored field indexes remain untouched.
  await Hive.openBox<dynamic>('drive_names');
  await Hive.openBox<dynamic>(ProfileStorageService.boxName);
  await DriveTelemetryHive.openBox(Hive);
  await DriveScoreHive.openBox(Hive);
  await MyWorldHive.openBoxes(Hive);
  // Additive stores only: no legacy backfill or consumer activation at startup.
  await WorldSourceSnapshotRepository.open(Hive);
  await CareerContributionRepository.open(Hive);
  await LocalLifecycleJournal.open(Hive);
  await PlanetSegmentOutbox.open(Hive);
  await HiveMyWorldSettingsStore.openBox(Hive);

  final isolatedDevProfile = IsolatedDevProfilePolicy.enabled;
  final onboardingStore = await InstallOnboardingStore.open();
  if (isolatedDevProfile) {
    await IsolatedDevSampleData.seedIfEmpty(
      Hive.box<dynamic>('app_preferences'),
    );
  }

  // Apply World rule/index migrations before the first screen can read the
  // active snapshot. The operation is local and reuses stored validated roads;
  // it never triggers a Mapbox request.
  await MyWorldRuntime.ensureCurrentWorldIndex();

  await initializeDateFormatting('tr_TR');

  await ForegroundService.init();
  final recovery = await ForegroundService.isDriveActive();
  await ProfileStorageService.open();
  await SupabaseBootstrap.initializeIfConfigured();
  if (!isolatedDevProfile || SupabaseBootstrap.isIsolatedDevAuth) {
    SupabaseAccountService.instance.startIdentitySync();
  }
  final onboardingCompleted = isolatedDevProfile
      ? onboardingStore.isIsolatedDevCompleted
      : onboardingStore.isCompleted;
  runApp(
    DriveItApp(
      recoveryStatus: recovery,
      initialScreen: onboardingCompleted || !recovery.canStartNewDrive
          ? HomeScreen(
              installationOnboardingCompleted:
                  onboardingCompleted && recovery.canStartNewDrive,
            )
          : OnboardingScreen(
              legalTestMode: isolatedDevProfile,
              legalCatalogLoader: isolatedDevProfile
                  ? () async => isolatedDevLegalFixture()
                  : null,
              installCompletionWriter: isolatedDevProfile
                  ? onboardingStore.markIsolatedDevCompleted
                  : null,
              onEnterApp: isolatedDevProfile
                  ? () => runApp(
                      DriveItApp(
                        recoveryStatus: recovery,
                        installationOnboardingCompleted: true,
                        initialScreen: const HomeScreen(
                          installationOnboardingCompleted: true,
                        ),
                      ),
                    )
                  : null,
            ),
    ),
  );
  // Do not block app startup; pending World jobs are durable and retryable.
  // Diagnostics remain available through the explicit debug tool rather than
  // scanning and printing the entire World projection on every launch.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(MyWorldRuntime.drainPendingJobs());
  });
}

class DriveItApp extends StatefulWidget {
  final ControlledOwnershipRuntime? ownerRuntime;
  final String ownerInitialRoute;
  final DeviceDriveArchiveSnapshot? deviceArchiveSnapshot;
  final FakeGroupDriveService? groupDriveServiceForTesting;
  final Future<DeviceDriveArchiveAccess> Function(LocalOwnerLease)?
  deviceArchiveLoader;
  final Widget initialScreen;
  final bool resumeDrive;
  final bool installationOnboardingCompleted;
  final DriveRecoveryStatus? recoveryStatus;
  const DriveItApp({
    super.key,
    this.initialScreen = const HomeScreen(),
    this.resumeDrive = false,
    this.installationOnboardingCompleted = false,
    this.recoveryStatus,
    this.ownerRuntime,
    this.ownerInitialRoute = '/',
    this.deviceArchiveSnapshot,
    this.groupDriveServiceForTesting,
    this.deviceArchiveLoader,
  });

  @override
  State<DriveItApp> createState() => _DriveItAppState();
}

final GlobalKey<NavigatorState> driveNavigatorKey = GlobalKey<NavigatorState>();

class _DriveItAppState extends State<DriveItApp> {
  StreamSubscription<AuthState>? _authCallbackSubscription;
  OwnerAuthLinkListener? _ownerLinkListener;
  bool _recoveryRouteOpen = false;

  void _onTaskData(Object data) {
    if (data is Map && data['openDrive'] == true) {
      driveNavigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => const DriveRecoveryScreen()),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    final runtime = widget.ownerRuntime;
    if (runtime != null &&
        SupabaseBootstrap.isInitialized &&
        SupabaseBootstrap.usesControlledAuth &&
        Platform.isAndroid) {
      final delivery = OwnerAuthCallbackDelivery(
        owner: runtime.owner,
        exchange: (uri) async {
          await SupabaseAccountService.instance.exchangeOwnerCallback(uri);
        },
      );
      _ownerLinkListener = OwnerAuthLinkListener(delivery)..start();
    }
    if (SupabaseBootstrap.isInitialized) {
      _authCallbackSubscription = Supabase
          .instance
          .client
          .auth
          .onAuthStateChange
          .listen(
            (state) {
              if (DriveItAuthCallback.shouldOpenPasswordRecovery(
                event: state.event,
                hasSession: state.session != null,
              )) {
                _openPasswordRecovery(state.session!);
              }
            },
            onError: (Object _) {
              // Do not log callback URIs, codes, tokens, or Auth error payloads.
              _showAuthCallbackFailure();
            },
          );
    }
    if (widget.ownerRuntime != null) return;
    FlutterForegroundTask.addTaskDataCallback(_onTaskData);
    final recovery = widget.recoveryStatus;
    if (widget.resumeDrive ||
        (recovery != null && !recovery.canStartNewDrive)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        driveNavigatorKey.currentState?.push(
          MaterialPageRoute(
            builder: (_) => DriveRecoveryScreen(initialStatus: recovery),
          ),
        );
      });
    }
  }

  void _openPasswordRecovery(Session recoveredSession) {
    if (_recoveryRouteOpen) return;
    _recoveryRouteOpen = true;
    unawaited(_openVerifiedPasswordRecovery(recoveredSession));
  }

  Future<void> _openVerifiedPasswordRecovery(Session recoveredSession) async {
    final owner = widget.ownerRuntime?.owner;
    LocalOwnerLease? lease;
    if (owner != null) {
      try {
        await owner.settled;
        lease = owner.lease;
        if (lease.owner.userId != recoveredSession.user.id) {
          throw StateError('Recovery owner mismatch');
        }
      } catch (_) {
        _recoveryRouteOpen = false;
        _showAuthCallbackFailure();
        return;
      }
    }
    try {
      await SupabaseAccountService.instance.preparePasswordRecovery(
        recoveredSession,
      );
    } catch (_) {
      _recoveryRouteOpen = false;
      _showAuthCallbackFailure();
      return;
    }
    bool contextCurrent() {
      final current = Supabase.instance.client.auth.currentSession;
      if (current?.user.id != recoveredSession.user.id ||
          current?.accessToken != recoveredSession.accessToken) {
        return false;
      }
      return owner == null ||
          (lease != null &&
              lease.isCurrent &&
              lease.owner.userId == current?.user.id);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = driveNavigatorKey.currentState;
      if (!mounted || navigator == null || !contextCurrent()) {
        _recoveryRouteOpen = false;
        return;
      }
      unawaited(
        navigator
            .push<void>(
              MaterialPageRoute<void>(
                builder: (_) => DriveItPasswordRecoveryScreen(
                  isRecoveryContextCurrent: contextCurrent,
                ),
              ),
            )
            .whenComplete(() => _recoveryRouteOpen = false),
      );
    });
  }

  void _showAuthCallbackFailure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = driveNavigatorKey.currentContext;
      if (context == null || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Giriş bağlantısı doğrulanamadı. Süresi dolmuş olabilir; yeni bir bağlantı iste.',
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    _ownerLinkListener?.close();
    _authCallbackSubscription?.cancel();
    FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'DriveIt',
      navigatorKey: driveNavigatorKey,
      theme: ThemeData(
        brightness: Brightness.dark,
        fontFamily: 'Noto Sans',
        textTheme: ThemeData.dark().textTheme
            .apply(
              fontFamily: 'Noto Sans',
              bodyColor: Colors.white,
              displayColor: Colors.white,
            )
            .copyWith(
              bodyMedium: const TextStyle(fontSize: 14, letterSpacing: -0.15),
              bodySmall: const TextStyle(fontSize: 12, letterSpacing: -0.1),
              titleMedium: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
              titleLarge: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.25,
              ),
            ),
      ),
      routes: widget.ownerRuntime == null
          ? {OnboardingScreen.previewRoute: (_) => const OnboardingScreen()}
          : const {},
      home: widget.ownerRuntime == null
          ? widget.initialScreen
          : _OwnedApplicationHome(
              runtime: widget.ownerRuntime!,
              groupDriveServiceForTesting: widget.groupDriveServiceForTesting,
              archive: widget.deviceArchiveSnapshot,
              archiveLoader: widget.deviceArchiveLoader,
              initialRoute: widget.ownerInitialRoute,
              installationOnboardingCompleted:
                  widget.installationOnboardingCompleted,
            ),
    );
  }
}

class _OwnedApplicationHome extends StatefulWidget {
  const _OwnedApplicationHome({
    required this.runtime,
    this.groupDriveServiceForTesting,
    this.archive,
    this.archiveLoader,
    this.initialRoute = '/',
    required this.installationOnboardingCompleted,
  });
  final ControlledOwnershipRuntime runtime;
  final FakeGroupDriveService? groupDriveServiceForTesting;
  final String initialRoute;
  final bool installationOnboardingCompleted;
  final DeviceDriveArchiveSnapshot? archive;
  final Future<DeviceDriveArchiveAccess> Function(LocalOwnerLease)?
  archiveLoader;
  @override
  State<_OwnedApplicationHome> createState() => _OwnedApplicationHomeState();
}

class _OwnedApplicationHomeState extends State<_OwnedApplicationHome>
    with WidgetsBindingObserver {
  int? _workerEpoch;
  int? _initialEpoch;
  StreamSubscription<dynamic>? _connectivitySubscription;
  GlobalKey<NavigatorState> _personalNavKey = GlobalKey<NavigatorState>();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (WidgetsBinding.instance.lifecycleState != null &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      widget.runtime.owner.onApplicationInactive();
    }
    if (Platform.isAndroid) {
      _connectivitySubscription = const EventChannel('driveit/connectivity')
          .receiveBroadcastStream()
          .listen((value) {
            if (value is bool) {
              widget.runtime.owner.onConnectivityChanged(value);
            }
          }, onError: (Object _) {});
    }
    FlutterForegroundTask.addTaskDataCallback(_taskData);
    widget.runtime.owner.addListener(_ownerChanged);
    _initialEpoch = widget.runtime.owner.epoch;
    _ownerChanged();
  }

  void _ownerChanged() {
    final owner = widget.runtime.owner;
    if (_workerEpoch != owner.epoch) {
      _personalNavKey = GlobalKey<NavigatorState>();
    }
    if (owner.state != LocalOwnerState.ready || _workerEpoch == owner.epoch) {
      return;
    }
    _workerEpoch = owner.epoch;
    owner.scheduleWorldJobs(owner.lease);
  }

  void _taskData(Object data) {
    if (data is Map &&
        data['openGroup'] == true &&
        widget.runtime.owner.state == LocalOwnerState.ready &&
        widget.runtime.dependencies.groupDriveService != null) {
      _personalNavKey.currentState?.pushNamed('/group');
      return;
    }
    if (data is Map &&
        data['openDrive'] == true &&
        widget.runtime.owner.state == LocalOwnerState.ready) {
      _personalNavKey.currentState?.pushNamed('/drive');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final owner = widget.runtime.owner;
    if (state == AppLifecycleState.resumed &&
        owner.state == LocalOwnerState.ready) {
      owner.scheduleWorldJobs(owner.lease);
      owner.onOwnerResumed();
      unawaited(_refreshOwnerSessionQuietly());
    } else if (state == AppLifecycleState.resumed) {
      owner.onOwnerResumed();
    } else {
      owner.onApplicationInactive();
    }
  }

  Future<void> _refreshOwnerSessionQuietly() async {
    try {
      await SupabaseAccountService.instance.refreshOwnerSessionIfNeeded();
    } catch (_) {
      // Cloud authentication remains unavailable; local drives and GPS data
      // remain owned by their existing local lifecycle.
    }
  }

  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    widget.runtime.owner.removeListener(_ownerChanged);
    FlutterForegroundTask.removeTaskDataCallback(_taskData);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.runtime.owner,
    builder: (context, _) {
      final owner = widget.runtime.owner;
      return Column(
        children: [
          if (owner.state == LocalOwnerState.ready &&
              owner.lease.owner.userId == null)
            const SafeArea(
              bottom: false,
              child: Material(
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: Text(
                    'Misafir sürüşleri bu cihazda '
                    'ayrı tutulur; hesaba otomatik aktarılmaz.',
                  ),
                ),
              ),
            ),
          if (owner.state == LocalOwnerState.ready &&
              owner.worldErrorCode != null)
            const Material(
              child: Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  'Sürüş kaydedildi. Benim Dünyam işlemi bekliyor. '
                  'owner_world_retry_pending',
                ),
              ),
            ),
          Expanded(
            child: NavigatorPopHandler<Object?>(
              onPopWithResult: (_) {
                final navigator = _personalNavKey.currentState;
                // maybePop preserves MapScreen's recording guard and the
                // completion screen's Home action. Never force-pop a recorder.
                if (navigator != null) {
                  unawaited(navigator.maybePop());
                }
              },
              child: OwnerPersonalNavigator(
                runtime: owner,
                navigatorKey: _personalNavKey,
                initialRoute: owner.epoch == _initialEpoch
                    ? widget.initialRoute
                    : '/',
                deviceArchiveSnapshot: widget.archive,
                deviceArchiveLoader: widget.archiveLoader,
                installationOnboardingCompleted:
                    widget.installationOnboardingCompleted,
                groupDriveServiceForTesting: widget.groupDriveServiceForTesting,
                groupDriveService:
                    widget.runtime.dependencies.groupDriveService,
                groupGpsSourceFactory:
                    (widget.groupDriveServiceForTesting != null ||
                            widget.runtime.dependencies.groupDriveService !=
                                null) &&
                        Platform.isAndroid
                    ? () => widget.groupDriveServiceForTesting == null
                          ? ForegroundGroupGpsSource()
                          : AndroidGroupGpsSource(
                              diagnostics:
                                  widget.groupDriveServiceForTesting == null
                                  ? null
                                  : (event) =>
                                        debugPrint('A55_GROUP_GPS_DIAG:$event'),
                            )
                    : null,
                legacyChild: const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      );
    },
  );
}
