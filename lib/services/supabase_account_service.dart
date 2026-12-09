import 'dart:async';
import 'dart:convert';
import '../config/isolated_dev_auth_transport.dart';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/local_ownership_gate.dart';
import '../config/play_auth_runtime_policy.dart';
import '../config/driveit_auth_callback.dart';
import '../config/supabase_bootstrap.dart';
import 'local_owner_lifecycle.dart';
import 'gps_session_ownership.dart';
import 'owner_profile_gateway.dart';
import 'owner_session_vault.dart';

/// Cloud identity is deliberately separate from the existing local profile.
class DriveItAccountProfile {
  const DriveItAccountProfile({
    required this.id,
    required this.email,
    required this.username,
    required this.displayName,
    this.avatarUrl,
  });

  final String id;
  final String? email;
  final String? username;
  final String? displayName;
  final String? avatarUrl;

  factory DriveItAccountProfile.fromRow(
    String id,
    String? email,
    Map<String, dynamic> row,
  ) => DriveItAccountProfile(
    id: row['id']?.toString() ?? id,
    email: email,
    username: row['username'] as String?,
    displayName: row['display_name'] as String?,
    avatarUrl: row['avatar_url'] as String?,
  );
}

enum AccountUsernameStatus { invalid, checking, available, taken, unavailable }

/// Single source for choosing the visible name without ever writing a cloud
/// identity into the local Hive profile.
abstract final class DriveItEffectiveProfile {
  static String? displayName({
    required String? localName,
    required bool hasSession,
    required DriveItAccountProfile? cloudProfile,
    required bool cloudProfileLoaded,
    required bool cloudProfileFailed,
  }) {
    if (!hasSession) return _nonEmpty(localName);
    if (!cloudProfileLoaded || cloudProfileFailed) return null;
    return _nonEmpty(cloudProfile?.displayName) ??
        _usernameLabel(cloudProfile?.username) ??
        'DriveIt kullanıcısı';
  }

  static String? username({
    required String? localUsername,
    required bool hasSession,
    required DriveItAccountProfile? cloudProfile,
    required bool cloudProfileLoaded,
    required bool cloudProfileFailed,
  }) {
    if (!hasSession) return _usernameLabel(localUsername);
    if (!cloudProfileLoaded || cloudProfileFailed) return null;
    return _usernameLabel(cloudProfile?.username);
  }

  static String? _usernameLabel(String? value) {
    final username = _nonEmpty(value)?.replaceFirst(RegExp(r'^@+'), '');
    return username == null ? null : '@$username';
  }

  static String? _nonEmpty(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }
}

abstract interface class DriveItAccountGateway {
  bool get isAvailable;
  bool get hasSession;
  String? get currentDisplayName;
  Stream<dynamic> get authStateChanges;
  Future<bool> isUsernameAvailable(String username);
  Future<bool> signUp({
    required String displayName,
    required String username,
    required String email,
    required String password,
  });
  Future<void> signIn({required String email, required String password});
  Future<void> signOut();
  Future<void> resetPasswordForEmail(String email);
  Future<void> completePasswordRecovery(String newPassword);
  Future<DriveItAccountProfile?> fetchCurrentProfile();
  Future<DriveItAccountProfile> updateDisplayName(String displayName);
  Future<DriveItAccountProfile> updateUsername(String username);
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  });
}

class _PinnedRecoverySession {
  const _PinnedRecoverySession({
    required this.session,
    required this.userId,
    required this.lease,
    required this.epoch,
  });

  final Session session;
  final String userId;
  final LocalOwnerLease? lease;
  final int? epoch;
}

abstract final class AccountUsernameAvailability {
  static AccountUsernameStatus resolve({
    required String username,
    bool checking = false,
    bool? available,
    bool checkFailed = false,
  }) {
    if (AccountInputRules.validateUsername(username) != null) {
      return AccountUsernameStatus.invalid;
    }
    if (checkFailed) return AccountUsernameStatus.unavailable;
    if (checking || available == null) return AccountUsernameStatus.checking;
    return available
        ? AccountUsernameStatus.available
        : AccountUsernameStatus.taken;
  }
}

class SupabaseAccountService extends ChangeNotifier
    implements DriveItAccountGateway {
  SupabaseAccountService._();

  @visibleForTesting
  SupabaseAccountService.forTesting(
    this._testClient,
    this._testGateway, {
    OwnerSessionVault? sessionVault,
    SupabaseClient Function()? recoveryClientFactory,
  }) : _testSessionVault = sessionVault,
       _testRecoveryClientFactory = recoveryClientFactory;
  SupabaseClient? _testClient;
  OwnerProfileGateway? _testGateway;
  OwnerSessionVault? _testSessionVault;
  SupabaseClient Function()? _testRecoveryClientFactory;
  OwnerSessionVault? get _sessionVault =>
      _testSessionVault ??
      (SupabaseBootstrap.usesControlledAuth
          ? OwnerSessionVault(const AndroidOwnerSessionStorage())
          : null);
  int? _profileEpoch;
  _PinnedRecoverySession? _pinnedRecovery;
  Session? _observedPasswordRecoverySession;

  bool get _requiresScopedProfile =>
      _testGateway != null || SupabaseBootstrap.usesControlledAuth;

  OwnerProfileGateway _profileGateway(SupabaseClient client) {
    final injected = _testGateway;
    if (injected != null) return injected;
    final owner = _controlledOwner;
    if (owner == null) throw StateError('Owner context unavailable');
    return OwnerProfileGateway(
      authClient: client,
      url: SupabaseConfig.url,
      publicKey: SupabaseConfig.publishableKey,
      applicationId: SupabaseBootstrap.applicationId,
      strictDev: !SupabaseBootstrap.isPlayPackage,
      approvedOwner: () => owner.lease.owner.userId,
      approvedEpoch: () => owner.epoch,
      isLeaseCurrent: (epoch) {
        try {
          return owner.lease.epoch == epoch && owner.lease.isCurrent;
        } catch (_) {
          return false;
        }
      },
    );
  }

  Future<T> _profileOperation<T>(
    SupabaseClient client,
    Future<T> Function(SupabaseClient, String) operation,
  ) {
    if (_requiresScopedProfile) return _profileGateway(client).run(operation);
    final uid = client.auth.currentUser?.id;
    if (uid == null) throw StateError('Session unavailable');
    return operation(client, uid);
  }

  bool _profileIsVisible() {
    if (!_requiresScopedProfile) return true;
    try {
      final owner =
          _testGateway?.approvedOwner() ?? _controlledOwner?.lease.owner.userId;
      final epoch = _testGateway?.approvedEpoch() ?? _controlledOwner?.epoch;
      if (epoch == null ||
          !(_testGateway?.isLeaseCurrent(epoch) ??
              (_controlledOwner?.lease.isCurrent ?? false))) {
        return false;
      }
      return owner != null &&
          _client?.auth.currentUser?.id == owner &&
          (_profile == null ||
              (_profile!.id == owner &&
                  _profileEpoch ==
                      (_testGateway?.approvedEpoch() ??
                          _controlledOwner?.epoch)));
    } catch (_) {
      return false;
    }
  }

  (String?, String?, int?) _profileContext() => (
    _client?.auth.currentUser?.id,
    _client?.auth.currentSession?.accessToken,
    _testGateway?.approvedEpoch() ?? _controlledOwner?.epoch,
  );

  void _requireProfileContext((String?, String?, int?) captured) {
    if (!_requiresScopedProfile) return;
    final client = _client;
    if (client == null) throw StateError('Owner context revoked');
    final gateway = _profileGateway(client);
    if (captured != _profileContext() ||
        captured.$1 == null ||
        captured.$1 != gateway.approvedOwner() ||
        captured.$3 == null ||
        !gateway.isLeaseCurrent(captured.$3!)) {
      throw StateError('Owner context revoked');
    }
  }

  static final instance = SupabaseAccountService._();
  LocalOwnerLifecycle? _controlledOwner;

  /// Planet readers pin the approved lease; they never follow a new account.
  OwnerProfileGateway requirePlanetReadGateway() {
    final client = _client;
    final lease = _controlledOwner?.lease;
    if (!SupabaseBootstrap.usesControlledAuth ||
        client == null ||
        lease == null) {
      throw StateError('Planet owner context unavailable');
    }
    lease.requireCurrent();
    return OwnerProfileGateway(
      authClient: client,
      url: SupabaseConfig.url,
      publicKey: SupabaseConfig.publishableKey,
      applicationId: SupabaseBootstrap.applicationId,
      strictDev: !SupabaseBootstrap.isPlayPackage,
      approvedOwner: () => lease.owner.userId,
      approvedEpoch: () => lease.epoch,
      isLeaseCurrent: (epoch) => epoch == lease.epoch && lease.isCurrent,
    );
  }

  /// Planet writes are bound to the exact screen lease that proved the drive
  /// and telemetry are in the current account's private store. The public
  /// Play Auth gate still controls whether this can be constructed at runtime.
  OwnerProfileGateway requirePlanetPublicationGateway({
    required LocalOwnerLease lease,
  }) {
    final client = _client;
    final owner = _controlledOwner;
    if (!SupabaseBootstrap.usesControlledAuth ||
        client == null ||
        owner == null ||
        !identical(owner.lease, lease) ||
        lease.owner.kind != GpsOwnerKind.account ||
        !lease.cloudDeletionEnabled ||
        lease.owner.userId == null) {
      throw StateError('Planet publication owner context unavailable');
    }
    lease.requireCurrent();
    return OwnerProfileGateway(
      authClient: client,
      url: SupabaseConfig.url,
      publicKey: SupabaseConfig.publishableKey,
      applicationId: SupabaseBootstrap.applicationId,
      strictDev: !SupabaseBootstrap.isPlayPackage,
      approvedOwner: () => lease.owner.userId,
      approvedEpoch: () => lease.epoch,
      isLeaseCurrent: (epoch) => epoch == lease.epoch && lease.isCurrent,
    );
  }

  int? _observedOwnerEpoch;
  LocalOwnerState? _observedOwnerState;

  void _onOwnerStateChanged() {
    final owner = _controlledOwner;
    if (owner == null) return;
    final recovery = _pinnedRecovery;
    if (recovery != null &&
        (owner.epoch != recovery.epoch ||
            owner.state != LocalOwnerState.ready ||
            recovery.lease?.isCurrent != true)) {
      _pinnedRecovery = null;
    }
    if (!_requiresScopedProfile || _identitySubscription == null) return;
    if (_observedOwnerEpoch == owner.epoch &&
        _observedOwnerState == owner.state) {
      return;
    }
    _observedOwnerEpoch = owner.epoch;
    _observedOwnerState = owner.state;
    if (owner.state != LocalOwnerState.ready) {
      _clearCloudIdentity();
    } else if (_profileIsVisible() && _client?.auth.currentUser != null) {
      unawaited(_refreshProfileQuietly());
    }
  }

  /// Same public Auth entry points, fenced only in an explicit debug harness.
  void attachOwnerForTesting(LocalOwnerLifecycle owner) {
    if (!LocalOwnershipGate.syntheticRuntimeAvailable ||
        !owner.gate.enabled ||
        _controlledOwner != null) {
      throw StateError('Controlled Auth owner unavailable');
    }
    _controlledOwner = owner;
    owner.addListener(_onOwnerStateChanged);
  }

  /// Fences real account switches against active local GPS operations in the
  /// explicitly activated normal-app composition. No fake Auth is accepted.
  void attachOwnerForProduction(LocalOwnerLifecycle owner) {
    if (!LocalOwnershipGate.localProductionActivation ||
        !owner.gate.enabled ||
        _controlledOwner != null) {
      throw StateError('Production Auth owner unavailable');
    }
    _controlledOwner = owner;
    owner.addListener(_onOwnerStateChanged);
  }

  void detachOwnerForTesting(LocalOwnerLifecycle owner) {
    if (!identical(_controlledOwner, owner)) {
      throw StateError('Auth owner conflict');
    }
    owner.removeListener(_onOwnerStateChanged);
    _controlledOwner = null;
    _observedOwnerEpoch = null;
    _observedOwnerState = null;
  }

  void detachOwnerForProduction(LocalOwnerLifecycle owner) {
    if (!LocalOwnershipGate.localProductionActivation ||
        !identical(_controlledOwner, owner)) {
      throw StateError('Production Auth owner conflict');
    }
    owner.removeListener(_onOwnerStateChanged);
    _controlledOwner = null;
    _observedOwnerEpoch = null;
    _observedOwnerState = null;
  }

  Future<T> _identityChange<T>(Future<T> Function() action) {
    if (!PlayAuthRuntimePolicy.permitsIdentityChange(
      isPlay: SupabaseBootstrap.usesControlledAuth,
      ownerBound: _controlledOwner != null,
    )) {
      throw StateError('Play Auth owner runtime unavailable');
    }
    return _controlledOwner?.authorizeIdentityChange(() async {
          _pinnedRecovery = null;
          // A failed switch must not resurrect a prior stored account.
          final vault = _sessionVault;
          if (vault != null) await vault.clear();
          final result = await action();
          if (vault != null) {
            final current = _client?.auth.currentSession;
            if (current == null) {
              await vault.clear();
            } else {
              await vault.save(current);
              if (_client?.auth.currentSession?.accessToken !=
                      current.accessToken ||
                  _client?.auth.currentUser?.id != current.user.id) {
                await vault.clear();
                throw StateError('Session changed during storage');
              }
            }
          }
          return result;
        }, revokeBeforeChange: true) ??
        action();
  }

  /// Exchange only an exact PKCE callback while the existing owner/GPS fence
  /// has already revoked personal leases. Delivery and recovery UI must wait
  /// until this method has returned and the new owner is ready.
  Future<AuthSessionUrlResponse> exchangeOwnerCallback(Uri uri) async {
    final client = _client;
    if (client == null ||
        _controlledOwner == null ||
        !DriveItAuthCallback.accepts(uri) ||
        uri.queryParameters['code']?.isNotEmpty != true ||
        uri.queryParametersAll['code']?.length != 1 ||
        uri.hasFragment) {
      throw StateError('Auth callback unavailable');
    }
    return _identityChange(() => client.auth.getSessionFromUrl(uri));
  }

  /// Account deletion must never fall back to an unfenced legacy/GPS composition.
  Future<void> authorizeAccountDeletion(Future<void> Function() action) async {
    final owner = _controlledOwner;
    if (owner == null || !owner.gate.enabled) {
      throw StateError('Safe account deletion owner runtime unavailable');
    }
    if (SupabaseBootstrap.usesControlledAuth) {
      final lease = requireAccountDeletionLease();
      await owner.authorizeIdentityChange(() async {
        lease.requireCurrent();
        if (_client?.auth.currentUser?.id != lease.owner.userId) {
          throw StateError('Account deletion owner changed');
        }
        await action();
      });
      return;
    }
    await owner.authorizeIdentityChange(action);
  }

  Future<void> withDeletedOwnerClosed(String owner, Future<void> Function() action) {
    final runtime = _controlledOwner;
    if (runtime == null) throw StateError('Owner runtime unavailable');
    return runtime.withDeletedOwnerClosed(owner, action);
  }

  /// Captures the only Play owner context allowed to start a destructive
  /// request. Receipt-only recovery deliberately does not use this method.
  LocalOwnerLease requireAccountDeletionLease([String? expectedOwner]) {
    final client = _client;
    final owner = _controlledOwner;
    if (!SupabaseBootstrap.usesControlledAuth ||
        client == null ||
        owner == null) {
      throw StateError('Play account deletion owner unavailable');
    }
    final lease = owner.lease;
    final uid = lease.owner.userId;
    if (!lease.isCurrent ||
        lease.owner.kind != GpsOwnerKind.account ||
        !lease.cloudDeletionEnabled ||
        uid == null ||
        client.auth.currentUser?.id != uid ||
        (expectedOwner != null && expectedOwner != uid)) {
      throw StateError('Play account deletion owner mismatch');
    }
    return lease;
  }

  /// A per-request client pins this lease's owner, epoch and current Auth
  /// credential. It cannot follow a later SDK session mutation.
  OwnerProfileGateway requireAccountDeletionGateway({
    required LocalOwnerLease lease,
  }) {
    final owner = _controlledOwner;
    final client = _client;
    if (!SupabaseBootstrap.usesControlledAuth ||
        owner == null ||
        client == null ||
        !identical(owner.lease, lease) ||
        lease.owner.kind != GpsOwnerKind.account ||
        lease.owner.userId == null) {
      throw StateError('Play account deletion gateway unavailable');
    }
    lease.requireCurrent();
    return OwnerProfileGateway(
      authClient: client,
      url: SupabaseConfig.url,
      publicKey: SupabaseConfig.publishableKey,
      applicationId: SupabaseBootstrap.applicationId,
      strictDev: !SupabaseBootstrap.isPlayPackage,
      approvedOwner: () => lease.owner.userId,
      approvedEpoch: () => lease.epoch,
      isLeaseCurrent: (epoch) => epoch == lease.epoch && lease.isCurrent,
    );
  }

  StreamSubscription<AuthState>? _identitySubscription;
  DriveItAccountProfile? _profile;
  bool _profileLoaded = false;
  bool _profileLoading = false;
  bool _profileFailed = false;
  String? _profileError;
  int _profileRequest = 0;
  Future<DriveItAccountProfile?>? _profileLoadFuture;
  (String?, String?, int?)? _profileLoadContext;

  DriveItAccountProfile? get profile => _profileIsVisible() ? _profile : null;
  bool get profileLoaded => _profileIsVisible() && _profileLoaded;
  bool get profileLoading => _profileLoading;
  bool get profileFailed => _profileFailed;
  String? get profileError => _profileError;

  /// Start observing the restored persisted session before the first screen
  /// renders. A failed profile read remains visible as an error state.
  void startIdentitySync() {
    final client = _client;
    if (client == null || _identitySubscription != null) return;
    _identitySubscription = client.auth.onAuthStateChange.listen(
      (state) {
        if (state.event == AuthChangeEvent.passwordRecovery &&
            state.session != null) {
          _observedPasswordRecoverySession = state.session;
        } else {
          _observedPasswordRecoverySession = null;
        }
        if (state.session == null) {
          _clearCloudIdentity();
        } else {
          // Auth changes can arrive before the replacement profile request
          // completes. Drop the previous account's name immediately so no
          // screen can briefly render it under the new identity.
          if (_profile?.id != state.session!.user.id) {
            _clearCloudIdentity();
          }
          unawaited(_refreshProfileQuietly());
        }
      },
      onError: (Object _) {
        // Supabase reports invalid/expired callback exchanges on this stream.
        // The UI handles a safe generic message; never echo callback details.
      },
    );
    if (client.auth.currentSession != null) {
      unawaited(_refreshProfileQuietly());
    } else {
      _clearCloudIdentity();
    }
  }

  /// Refresh only near expiry, through the existing owner identity fence.
  /// Network/auth failures are left to the caller's generic UI handling; the
  /// local owner runtime and GPS journal retain their existing state.
  Future<bool> refreshOwnerSessionIfNeeded() async {
    final owner = _controlledOwner;
    final client = _client;
    final vault = _sessionVault;
    if (owner == null || client == null || vault == null) return false;
    if (client.auth.currentSession == null) {
      await restoreVerifiedOwnerSession(
        owner: owner,
        client: client,
        vault: vault,
      );
      return owner.lease.owner.userId != null;
    }
    return refreshVerifiedOwnerSession(
      owner: owner,
      client: client,
      vault: vault,
    );
  }

  Future<void> _refreshProfileQuietly() async {
    try {
      await fetchCurrentProfile();
    } catch (_) {
      // The failure is retained in profileFailed/profileError for the UI.
    }
  }

  String? effectiveDisplayName({required String? localName}) =>
      DriveItEffectiveProfile.displayName(
        localName: localName,
        hasSession: hasSession,
        cloudProfile: profile,
        cloudProfileLoaded: profileLoaded,
        cloudProfileFailed: _profileFailed,
      );

  String? effectiveUsername({required String? localUsername}) =>
      DriveItEffectiveProfile.username(
        localUsername: localUsername,
        hasSession: hasSession,
        cloudProfile: profile,
        cloudProfileLoaded: profileLoaded,
        cloudProfileFailed: _profileFailed,
      );

  void _clearCloudIdentity() {
    _profileRequest++;
    _profileLoadFuture = null;
    _profileLoadContext = null;
    _profile = null;
    _profileLoaded = false;
    _profileLoading = false;
    _profileFailed = false;
    _profileError = null;
    notifyListeners();
  }

  void _setProfileFailure(String message, int request) {
    if (request != _profileRequest) return;
    _profile = null;
    _profileLoaded = true;
    _profileLoading = false;
    _profileFailed = true;
    _profileError = message;
    notifyListeners();
  }

  SupabaseClient? get _client =>
      _testClient ??
      (SupabaseBootstrap.isInitialized ? Supabase.instance.client : null);

  @override
  bool get isAvailable => _client != null;
  Session? get currentSession => _client?.auth.currentSession;
  User? get currentUser => _client?.auth.currentUser;
  @override
  bool get hasSession => currentSession != null;
  @override
  String? get currentDisplayName {
    if (!_profileIsVisible()) return null;
    return currentUser?.userMetadata?['display_name']?.toString();
  }

  @override
  Stream<dynamic> get authStateChanges =>
      _client?.auth.onAuthStateChange ?? const Stream<dynamic>.empty();

  @override
  Future<bool> isUsernameAvailable(String username) async {
    final client = _client;
    if (client == null) throw const AccountServiceException.unavailable();
    final result = await client.rpc(
      'is_username_available',
      params: {'candidate': username},
    );
    if (result is bool) return result;
    throw const AccountServiceException.unavailable();
  }

  @override
  Future<bool> signUp({
    required String displayName,
    required String username,
    required String email,
    required String password,
  }) => _identityChange(
    () => _signUp(
      displayName: displayName,
      username: username,
      email: email,
      password: password,
    ),
  );
  Future<bool> _signUp({
    required String displayName,
    required String username,
    required String email,
    required String password,
  }) async {
    final client = _client;
    if (client == null) throw const AccountServiceException.unavailable();
    try {
      final result = await client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'username': username, 'display_name': displayName.trim()},
        emailRedirectTo: DriveItAuthCallback.uri,
      );
      final sessionCreated = result.session != null;
      if (sessionCreated) {
        // Auth signup remains successful even if profile propagation is
        // momentarily delayed by the database trigger.
        try {
          await fetchCurrentProfile();
        } catch (_) {}
      }
      return sessionCreated;
    } on AuthException catch (error) {
      throw AccountServiceException.fromAuth(error);
    }
  }

  @override
  Future<void> signIn({required String email, required String password}) =>
      _identityChange(() => _signIn(email: email, password: password));
  Future<void> _signIn({
    required String email,
    required String password,
  }) async {
    final client = _client;
    if (client == null) throw const AccountServiceException.unavailable();
    try {
      await client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      // Login/session should not be discarded if profile propagation is
      // temporarily delayed by the database trigger.
      try {
        await fetchCurrentProfile();
      } catch (_) {}
    } on AuthException catch (error) {
      throw AccountServiceException.fromAuth(error);
    }
  }

  @override
  Future<void> signOut() => _identityChange(_signOut);
  Future<void> _signOut() async {
    final client = _client;
    if (client == null) throw const AccountServiceException.unavailable();
    await _sessionVault?.clear();
    await client.auth.signOut();
  }

  @override
  Future<void> resetPasswordForEmail(String email) async {
    final client = _client;
    if (client == null) throw const AccountServiceException.unavailable();
    try {
      await client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: DriveItAuthCallback.uri,
      );
    } on AuthException catch (error) {
      throw AccountServiceException.fromAuth(error);
    }
  }

  @override
  Future<void> completePasswordRecovery(String newPassword) async {
    final client = _client;
    final recovery = _pinnedRecovery;
    final owner = _controlledOwner;
    if (client == null ||
        recovery == null ||
        (owner == null && !SupabaseBootstrap.isIsolatedDevAuth)) {
      throw const AccountServiceException.unavailable();
    }
    final validation = AccountInputRules.validatePassword(newPassword);
    if (validation != null) throw AccountServiceException(validation);
    try {
      await _runRecoveryAction(owner, () async {
        _requirePinnedRecovery(client, owner, recovery);
        final verified = await client.auth.getUser(
          recovery.session.accessToken,
        );
        if (verified.user?.id != recovery.userId ||
            verified.user?.isAnonymous != false) {
          throw const AccountServiceException(
            'Bağlantı geçersiz veya süresi dolmuş. Yeni bir bağlantı iste.',
          );
        }
        _requirePinnedRecovery(client, owner, recovery);

        final proof = _newRecoveryClient();
        try {
          await proof.auth.recoverSession(
            jsonEncode(recovery.session.toJson()),
          );
          final proofUser = await proof.auth.getUser(
            recovery.session.accessToken,
          );
          if (proofUser.user?.id != recovery.userId ||
              proofUser.user?.isAnonymous != false) {
            throw const AccountServiceException(
              'Bağlantı geçersiz veya süresi dolmuş. Yeni bir bağlantı iste.',
            );
          }
          _requirePinnedRecovery(client, owner, recovery);
          final updated = await proof.auth.updateUser(
            UserAttributes(password: newPassword),
          );
          if (updated.user?.id != recovery.userId) {
            throw StateError('Recovery user changed');
          }
          _requirePinnedRecovery(client, owner, recovery);
          _pinnedRecovery = null;
        } finally {
          try {
            if (proof.auth.currentSession != null) {
              await proof.auth.signOut(scope: SignOutScope.local);
            }
          } catch (_) {
            // Cleanup is local; never replace the update outcome with it.
          }
          await proof.dispose();
        }
      });
    } on AuthException catch (error) {
      throw AccountServiceException.fromAuth(error);
    }
  }

  /// Pins and verifies exactly the session delivered by the recovery callback.
  /// The ticket is bound to the current owner lease and can never follow a
  /// later change to Supabase's shared singleton session.
  Future<void> preparePasswordRecovery(Session callbackSession) async {
    final client = _client;
    final owner = _controlledOwner;
    final observed = _observedPasswordRecoverySession;
    if (client == null ||
        (owner == null && !SupabaseBootstrap.isIsolatedDevAuth) ||
        callbackSession.user.isAnonymous ||
        !_sameSession(observed, callbackSession)) {
      throw const AccountServiceException.unavailable();
    }
    final lease = owner?.lease;
    final ticket = _PinnedRecoverySession(
      session: callbackSession,
      userId: callbackSession.user.id,
      lease: lease,
      epoch: lease?.epoch,
    );
    await _runRecoveryAction(owner, () async {
      if (!_sameSession(_observedPasswordRecoverySession, callbackSession)) {
        throw const AccountServiceException(
          'Kurtarma bağlantısı kullanılmış veya oturum değişmiş.',
        );
      }
      _requirePinnedRecovery(client, owner, ticket, requireRegistered: false);
      final verified = await client.auth.getUser(callbackSession.accessToken);
      if (verified.user?.id != callbackSession.user.id ||
          verified.user?.isAnonymous != false) {
        throw const AccountServiceException(
          'Bağlantı geçersiz veya süresi dolmuş. Yeni bir bağlantı iste.',
        );
      }
      _requirePinnedRecovery(client, owner, ticket, requireRegistered: false);
      _pinnedRecovery = ticket;
      _observedPasswordRecoverySession = null;
    });
  }

  Future<void> _runRecoveryAction(
    LocalOwnerLifecycle? owner,
    Future<void> Function() action,
  ) => owner == null ? action() : owner.authorizeIdentityChange(action);

  bool _sameSession(Session? left, Session right) =>
      left?.user.id == right.user.id &&
      left?.accessToken == right.accessToken &&
      left?.refreshToken == right.refreshToken;

  void _requirePinnedRecovery(
    SupabaseClient client,
    LocalOwnerLifecycle? owner,
    _PinnedRecoverySession ticket, {
    bool requireRegistered = true,
  }) {
    final current = client.auth.currentSession;
    final active = owner?.lease;
    final ownerMatches = owner == null
        ? SupabaseBootstrap.isIsolatedDevAuth && ticket.lease == null
        : owner.epoch == ticket.epoch &&
              identical(active, ticket.lease) &&
              active?.owner.userId == ticket.userId &&
              ticket.lease?.isCurrent == true;
    if ((requireRegistered && !identical(_pinnedRecovery, ticket)) ||
        !ownerMatches ||
        current?.user.id != ticket.userId ||
        current?.accessToken != ticket.session.accessToken ||
        current?.refreshToken != ticket.session.refreshToken ||
        ticket.session.isExpired) {
      throw const AccountServiceException(
        'Oturum değişti. Yeni bir parola sıfırlama bağlantısı iste.',
      );
    }
  }

  SupabaseClient _newRecoveryClient() {
    final factory = _testRecoveryClientFactory;
    if (factory != null) return factory();
    if (!SupabaseConfig.isConfigured ||
        !(SupabaseBootstrap.usesControlledAuth ||
            SupabaseBootstrap.isIsolatedDevAuth)) {
      throw const AccountServiceException.unavailable();
    }
    return SupabaseClient(
      SupabaseConfig.url,
      SupabaseConfig.publishableKey,
      httpClient: SupabaseBootstrap.isIsolatedDevAuth
          ? IsolatedDevAuthTransport()
          : null,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
  }

  @override
  Future<DriveItAccountProfile> updateDisplayName(String displayName) async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw const AccountServiceException.unavailable();
    }
    final normalized = displayName.trim();
    final context = _profileContext();
    final validation = AccountInputRules.validateDisplayName(normalized);
    if (validation != null) throw AccountServiceException(validation);
    try {
      final row = await _profileOperation(client, (data, uid) {
        if (uid != user.id) throw StateError('Owner changed');
        return data
            .from('profiles')
            .update({'display_name': normalized})
            .eq('id', uid)
            .select('id, username, display_name, avatar_url')
            .maybeSingle();
      });
      if (row == null || row['id'] != user.id) {
        throw const AccountServiceException.profileUnavailable();
      }
      _requireProfileContext(context);
      final profile = DriveItAccountProfile.fromRow(user.id, user.email, row);
      _publishCloudProfile(profile);
      return profile;
    } on PostgrestException catch (error) {
      throw AccountServiceException.fromPostgrest(error);
    }
  }

  @override
  Future<DriveItAccountProfile> updateUsername(String username) async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw const AccountServiceException.unavailable();
    }
    final normalized = AccountInputRules.normalizeUsername(username);
    final context = _profileContext();
    final validation = AccountInputRules.validateUsername(normalized);
    if (validation != null) throw AccountServiceException(validation);
    final current = profile ?? await fetchCurrentProfile();
    if (current?.username?.trim().toLowerCase() == normalized) {
      _requireProfileContext(context);
      if (current == null) {
        throw const AccountServiceException.profileUnavailable();
      }
      return current;
    }
    try {
      final row = await _profileOperation(client, (data, uid) {
        if (uid != user.id) throw StateError('Owner changed');
        return data
            .from('profiles')
            .update({'username': normalized})
            .eq('id', uid)
            .select('id, username, display_name, avatar_url')
            .maybeSingle();
      });
      if (row == null || row['id'] != user.id) {
        throw const AccountServiceException.profileUnavailable();
      }
      _requireProfileContext(context);
      final profile = DriveItAccountProfile.fromRow(user.id, user.email, row);
      _publishCloudProfile(profile);
      return profile;
    } on PostgrestException catch (error) {
      throw AccountServiceException.fromPostgrest(error, usernameUpdate: true);
    }
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw const AccountServiceException.unavailable();
    }
    if (currentPassword.isEmpty) {
      throw const AccountServiceException('Mevcut şifreni yaz.');
    }
    final validation = AccountInputRules.validatePassword(newPassword);
    if (validation != null) throw AccountServiceException(validation);
    final email = user.email;
    if (email == null || email.trim().isEmpty) {
      throw const AccountServiceException(
        'Hesap e-postası bulunamadığı için şifre değiştirilemiyor.',
      );
    }
    if (_requiresScopedProfile) {
      await _changeScopedPassword(
        client,
        user.id,
        email,
        currentPassword,
        newPassword,
      );
      return;
    }
    try {
      final response = await client.auth.signInWithPassword(
        email: email,
        password: currentPassword,
      );
      if (response.user?.id != user.id) {
        throw const AccountServiceException('Mevcut şifren yanlış.');
      }
    } on AuthException catch (error) {
      final text = error.message.toLowerCase();
      if (text.contains('invalid login') ||
          text.contains('invalid credentials') ||
          text.contains('invalid_grant')) {
        throw const AccountServiceException('Mevcut şifren yanlış.');
      }
      throw AccountServiceException.fromAuth(error);
    }
    try {
      await client.auth.updateUser(UserAttributes(password: newPassword));
    } on AuthException catch (error) {
      throw AccountServiceException.fromAuth(error);
    }
  }

  // Reauthentication must not replace the shared SDK session. A temporary
  // Auth client owns the proof session; its credential cannot follow a later
  // account switch. The owner context is checked on both sides of each await.
  Future<void> _changeScopedPassword(
    SupabaseClient client,
    String uid,
    String email,
    String currentPassword,
    String newPassword,
  ) async {
    final context = _profileContext();
    _requireProfileContext(context);
    final gateway = _profileGateway(client);
    if (!gateway.isAuthorized) throw StateError('Owner context unavailable');
    final proof = SupabaseClient(
      gateway.url,
      gateway.publicKey,
      httpClient: gateway.transport,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    try {
      final response = await proof.auth.signInWithPassword(
        email: email,
        password: currentPassword,
      );
      _requireProfileContext(context);
      if (response.user?.id != uid) {
        throw const AccountServiceException('Mevcut şifren yanlış.');
      }
      await proof.auth.updateUser(UserAttributes(password: newPassword));
      _requireProfileContext(context);
    } on AuthException catch (error) {
      throw AccountServiceException.fromAuth(error);
    } finally {
      try {
        if (proof.auth.currentSession != null) {
          await proof.auth.signOut(scope: SignOutScope.local);
        }
      } catch (_) {
        // A failed proof-session cleanup must not hide the original result.
      }
      await proof.dispose();
    }
  }

  @override
  Future<DriveItAccountProfile?> fetchCurrentProfile() {
    final context = _profileContext();
    if (_requiresScopedProfile && context.$1 != null) {
      _requireProfileContext(context);
    }
    final inFlight = _profileLoadFuture;
    if (inFlight != null &&
        (!_requiresScopedProfile || _profileLoadContext == context)) {
      return inFlight;
    }
    final future = _fetchCurrentProfile();
    _profileLoadFuture = future;
    _profileLoadContext = context;
    return future.whenComplete(() {
      if (identical(_profileLoadFuture, future)) {
        _profileLoadFuture = null;
        _profileLoadContext = null;
      }
    });
  }

  Future<DriveItAccountProfile?> _fetchCurrentProfile() async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return null;
    final request = ++_profileRequest;
    final context = _profileContext();
    _profileLoading = true;
    _profileFailed = false;
    _profileError = null;
    notifyListeners();
    try {
      final row = await _profileOperation(client, (data, uid) {
        if (uid != user.id) throw StateError('Owner changed');
        return data
            .from('profiles')
            .select('id, username, display_name, avatar_url')
            .eq('id', uid)
            .maybeSingle();
      });
      if (request != _profileRequest ||
          _client?.auth.currentUser?.id != user.id) {
        return this.profile;
      }
      _requireProfileContext(context);
      if (row == null || row['id'] != user.id) {
        _setProfileFailure(
          'Hesap profili bulunamadı. Biraz sonra yeniden deneyebilirsin.',
          request,
        );
        return null;
      }
      final profile = DriveItAccountProfile.fromRow(user.id, user.email, row);
      _publishCloudProfile(profile);
      return profile;
    } on PostgrestException {
      _requireProfileContext(context);
      _setProfileFailure(
        'Hesap bilgileri alınamadı. Yeniden deneyebilirsin.',
        request,
      );
      throw const AccountServiceException.profileUnavailable();
    } catch (_) {
      _requireProfileContext(context);
      _setProfileFailure(
        'Hesap bilgileri alınamadı. Yeniden deneyebilirsin.',
        request,
      );
      rethrow;
    }
  }

  void _publishCloudProfile(DriveItAccountProfile profile) {
    _profileRequest++;
    _profileEpoch = _testGateway?.approvedEpoch() ?? _controlledOwner?.epoch;
    _profile = profile;
    _profileLoaded = true;
    _profileLoading = false;
    _profileFailed = false;
    _profileError = null;
    notifyListeners();
  }
}

class AccountServiceException implements Exception {
  const AccountServiceException(this.message);

  const AccountServiceException.unavailable()
    : message = 'Çevrimiçi hesap hizmeti şu anda kullanılamıyor.';

  const AccountServiceException.profileUnavailable()
    : message = 'Hesap bilgileri şu anda alınamıyor. Tekrar deneyebilirsin.';

  const AccountServiceException.usernameTaken()
    : message = 'Bu kullanıcı adı kullanımda. Başka bir ad deneyebilirsin.';

  const AccountServiceException.profileUpdateFailed()
    : message = 'Profil bilgileri kaydedilemedi. Tekrar deneyebilirsin.';

  factory AccountServiceException.fromPostgrest(
    PostgrestException error, {
    bool usernameUpdate = false,
  }) {
    final text = error.message.toLowerCase();
    if (usernameUpdate &&
        (error.code == '23505' ||
            text.contains('duplicate key') ||
            text.contains('unique constraint'))) {
      return const AccountServiceException.usernameTaken();
    }
    return const AccountServiceException.profileUpdateFailed();
  }

  factory AccountServiceException.fromAuth(AuthException error) {
    final text = error.message.toLowerCase();
    if (text.contains('email not confirmed') ||
        text.contains('not confirmed')) {
      return const AccountServiceException(
        'Giriş yapmadan önce e-posta doğrulama bağlantısına tıkla.',
      );
    }
    if (text.contains('invalid login') ||
        text.contains('invalid credentials')) {
      return const AccountServiceException('E-posta veya şifre hatalı.');
    }
    if (text.contains('already registered') ||
        text.contains('already exists')) {
      return const AccountServiceException(
        'Bu e-posta ile daha önce hesap oluşturulmuş.',
      );
    }
    if (text.contains('password')) {
      return const AccountServiceException('Şifre şartlarını kontrol et.');
    }
    if (text.contains('email')) {
      return const AccountServiceException('E-posta adresini kontrol et.');
    }
    return const AccountServiceException(
      'İşlem tamamlanamadı. Bağlantını kontrol edip tekrar dene.',
    );
  }

  final String message;

  @override
  String toString() => message;
}

abstract final class AccountInputRules {
  static String normalizeUsername(String value) => value.trim().toLowerCase();

  static String? validateUsername(String value) {
    final normalized = normalizeUsername(value);
    if (normalized.length < 3 || normalized.length > 20) {
      return 'Kullanıcı adı 3–20 karakter olmalı.';
    }
    if (!RegExp(r'^[a-z0-9_]+$').hasMatch(normalized)) {
      return 'Yalnızca a-z, 0-9 ve _ kullanabilirsin.';
    }
    return null;
  }

  static String? validateDisplayName(String value) {
    final length = value.trim().runes.length;
    if (length < 2 || length > 40) return 'İsim 2–40 karakter olmalı.';
    return null;
  }

  static String? validateEmail(String value) {
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim())) {
      return 'Geçerli bir e-posta adresi yaz.';
    }
    return null;
  }

  static String? validatePassword(String value) =>
      value.length < 8 ? 'Şifre en az 8 karakter olmalı.' : null;

  static String? validateCurrentPassword(String value) =>
      value.isEmpty ? 'Mevcut şifreni yaz.' : null;

  static String? validatePasswordConfirmation(String password, String repeat) =>
      password != repeat ? 'Şifreler eşleşmiyor.' : null;
}
