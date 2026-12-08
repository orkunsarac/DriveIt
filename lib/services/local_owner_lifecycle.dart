import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../config/local_ownership_gate.dart';
import '../models/drive_session.dart';
import 'gps_session_ownership.dart';
import 'owner_scoped_local_store.dart';
import 'gps_session_store.dart';
import 'owned_gps_session_coordinator.dart';
import 'scoped_gps_transfer_sink.dart';
import '../models/drive_score_record.dart';
import '../models/canonical_telemetry_point.dart';
import 'drive_score_storage_service.dart';
import 'drive_time_analysis.dart';
import 'career_statistics_service.dart';
import '../features/world_publish/segments/planet_segment.dart';
import '../features/my_world/models/world_index_snapshot.dart';
import '../features/my_world/models/world_rebuild_result.dart';
import '../features/my_world/models/world_pending_job.dart';
import '../features/my_world/models/validated_road.dart';
import '../features/my_world/models/world_processing.dart';
import '../features/my_world/services/my_world_rebuild_service.dart';
import '../features/my_world/services/world_record_processing_service.dart';
import '../features/drive_score/models/drive_score_algorithm_version.dart';
import '../features/drive_poster/poster_store.dart';
import '../features/my_world/services/my_world_read_service.dart';
import '../features/my_world/services/world_trace_detail_service.dart';
import '../features/my_world/models/world_map_read_model.dart';
import '../features/my_world/services/my_world_validation_service.dart';
import '../features/my_world/services/road_matching_service.dart';
import '../features/my_world/services/legacy_world_backfill.dart';
import '../features/my_world/services/world_pending_job_processor.dart';
import '../features/my_world/services/world_index_mutation_planner.dart';
import '../features/my_world/config/my_world_rules.dart';
import '../features/my_world/models/world_trace_detail.dart';
import 'owner_revision_models.dart';
import 'owned_drive_finalization.dart';
import 'gps_session_transfer.dart';
import 'owner_drive_sync_client.dart';
import 'owner_sync_causality.dart';
import 'account_drive_transfer.dart';
import 'device_drive_archive.dart';

/// Auth boundary exposes only a stable UUID; never a Session/token/profile.
abstract interface class LocalOwnerAuth {
  String? get userId;
  Stream<String?> get changes;
}

enum LocalOwnerState { disabled, preparing, ready, blocked, failed, closed }

enum OwnerDownloadSyncState {
  idle,
  pending,
  running,
  complete,
  waiting,
  conflict,
}

class _OwnerOperationTicket {
  bool active = true;
}

/// A revoked context cannot be used even when its old store is still flushing.
/// No raw Hive box or scoped store is returned to a screen.
class LocalOwnerLease implements PosterOperationBoundary {
  LocalOwnerLease._(this._runtime, this._store, this.epoch);
  final LocalOwnerLifecycle _runtime;
  final OwnerScopedLocalStore _store;
  final int epoch;
  OwnerSyncAccountRemoteAdapter? _cachedCloudRemote;
  OwnerDriveLeaseHeartbeat? _cloudHeartbeat;
  String? _cloudLeaseSource;
  String? cloudLeaseError;

  /// Called only by the already owner-bound GPS bridge, never by Auth restore.
  /// Remote failure cannot fail the local GPS start or discard its journal.
  Future<void> beginCloudDriveLease(String sessionId, String source) async {
    if (!cloudDeletionEnabled) return;
    try {
      final device = _runtime.deviceGuestOwner?.guestIdentity;
      if (device == null) {
        throw StateError('Stable device identity unavailable');
      }
      await _store.put(owner, 'profile', 'cloud_lease:$source', {
        'sessionId': sessionId,
        'deviceId': device,
      });
      requireCurrent();
      final remote = _manualRemote();
      if (remote is! OwnerDriveLeaseTransport) {
        throw StateError('Lease transport unavailable');
      }
      stopCloudDriveLease();
      _cloudLeaseSource = source;
      final heartbeat = OwnerDriveLeaseHeartbeat(
        remote: remote as OwnerDriveLeaseTransport,
        requireCurrent: requireCurrent,
        onFailure: (_) {
          cloudLeaseError = 'lease_renewal_failed_local_drive_retained';
        },
      );
      _cloudHeartbeat = heartbeat;
      await heartbeat.start(
        sourceIdentity: source,
        deviceId: device,
        sessionId: sessionId,
      );
      requireCurrent();
      cloudLeaseError = null;
    } catch (_) {
      if (isCurrent) cloudLeaseError = 'lease_unavailable_local_drive_retained';
    }
  }

  void stopCloudDriveLease() {
    _cloudHeartbeat?.stop();
    _cloudHeartbeat = null;
    _cloudLeaseSource = null;
  }

  GpsOwner get owner => _store.owner;
  Listenable get changes => _runtime;
  int get worldRevision => _runtime._worldRevision;
  void _worldChanged() {
    _runtime._notifyWorldChange(this);
  }

  bool get isCurrent =>
      _runtime._lease == this &&
      _runtime.state == LocalOwnerState.ready &&
      _runtime.epoch == epoch;
  void requireCurrent() {
    if (!isCurrent) throw StateError('Owner view revoked');
  }

  @override
  Future<T> run<T>(Future<T> Function() action) =>
      _runtime.withOwnerOperation((current) async {
        requireCurrent();
        if (!identical(current, this)) throw StateError('Owner view revoked');
        return action();
      });

  T? read<T>(String group, Object key) {
    requireCurrent();
    return _store.read<T>(owner, group, key);
  }

  List<Object> keys(String group) {
    requireCurrent();
    return _store.keys(owner, group);
  }

  /// Snapshot bytes for the dormant revision planner. Callers must provide
  /// evidence-backed provenance; an unresolved row remains ambiguous and will
  /// be rejected by `OwnerRevisionRepository`.
  List<OwnerRevisionRecord> revisionRecords({
    required OwnerRevisionProvenanceResolver provenance,
  }) {
    requireCurrent();
    return _store.revisionRecords(owner, provenance: provenance);
  }

  List<DriveSession> drives() => keys('drives')
      .where(
        (id) =>
            !_hasRemoteTombstone(id.toString()) &&
            _store.writeDurable(OwnedDriveFinalization.group, id) &&
            (read<Map>(OwnedDriveFinalization.group, id)?['state'] == null ||
                read<Map>(OwnedDriveFinalization.group, id)?['state'] ==
                    'completed'),
      )
      .map((id) => read<DriveSession>('drives', id)!)
      .toList(growable: false);

  /// A caller-provided DriveSession is not ownership evidence.
  DriveSession requireDrive(String id) {
    final drive = read<DriveSession>('drives', id);
    final finalization = read<Map>(OwnedDriveFinalization.group, id);
    if (_hasRemoteTombstone(id) ||
        drive == null ||
        drive.id != id ||
        !_store.writeDurable(OwnedDriveFinalization.group, id) ||
        (finalization != null && finalization['state'] != 'completed')) {
      throw StateError('Owner drive unavailable');
    }
    return drive;
  }

  bool _hasRemoteTombstone(String id) {
    final proof = read<Map>('drive_source_provenance_v1', id);
    final source = proof?['sourceIdentity'];
    return source is String &&
        read(OwnerDriveSyncClient.deletionBox, 'source:$source') != null;
  }

  DriveTelemetryRecord? telemetry(String id) {
    requireDrive(id);
    final record = read<DriveTelemetryRecord>('drive_telemetry', id);
    if (record != null && record.driveSessionId != id) {
      throw StateError('Owner telemetry identity mismatch');
    }
    return record;
  }

  List<Map<String, dynamic>> publicationEntries(String id) {
    requireDrive(id);
    return _store.repositories(owner).segments(id);
  }

  /// Explicitly injected transport only: no remote is configured or started
  /// by the owner runtime. Any worker created here remains pinned to this lease.
  List<String> pendingSyncKeys() => OwnerDriveSyncClient(
    store: _store,
    requireCurrent: requireCurrent,
  ).pendingKeys();

  Map? syncRecord(String key) => OwnerDriveSyncClient(
    store: _store,
    requireCurrent: requireCurrent,
  ).readRecord(key);

  OwnerDriveSyncWorker syncWorker(OwnerSyncRemoteAdapter remote) =>
      OwnerDriveSyncWorker(
        client: OwnerDriveSyncClient(
          store: _store,
          requireCurrent: requireCurrent,
        ),
        remote: remote,
      );

  Future<OwnerSyncDownloadResult> downloadSync(
    OwnerSyncDownloadAdapter remote,
  ) => OwnerDriveSyncClient(
    store: _store,
    requireCurrent: requireCurrent,
  ).downloadOnce(remote);

  bool get manualCloudSyncAvailable =>
      isCurrent &&
      owner.kind == GpsOwnerKind.account &&
      _runtime.accountSyncAdapter != null;

  bool get cloudDeletionEnabled =>
      _runtime.cloudDeletionEnabled && manualCloudSyncAvailable;
  OwnerDriveSyncClient get _deletionClient =>
      OwnerDriveSyncClient(store: _store, requireCurrent: requireCurrent);
  bool historyHasCloudEvidence(String id) => _deletionClient.hasCloudDrive(id);
  String? cloudDeletionState(String id) =>
      _deletionClient.deletionStatus(id)?['state'] as String?;
  String? cloudDeletionErrorCode(String id) =>
      _deletionClient.deletionStatus(id)?['error'] as String?;
  String? get cloudSyncErrorCode => _runtime.syncErrorCode;
  String? get cloudDownloadErrorCode => _runtime.downloadErrorCode;
  bool get cloudSyncNeedsHelp =>
      cloudSyncErrorCode != null || cloudDownloadErrorCode != null;

  bool get accountTransferAvailable =>
      isCurrent &&
      owner.kind == GpsOwnerKind.account &&
      _runtime.transferSources != null;

  Future<T> _withTransfer<T>(
    Future<T> Function(AccountDriveTransfer, AccountDriveTransferSources)
    action,
  ) => _runtime.withOwnerOperation((current) async {
    requireCurrent();
    if (!identical(current, this) || !accountTransferAvailable) {
      throw StateError('transfer_account_required');
    }
    if (await _runtime.driveInProgress()) {
      throw StateError('transfer_recording_active');
    }
    requireCurrent();
    final sources = _runtime.transferSources!;
    final guest = await sources.openGuest();
    try {
      requireCurrent();
      return await action(
        AccountDriveTransfer(
          target: _store,
          guest: guest,
          requireCurrent: requireCurrent,
        ),
        sources,
      );
    } finally {
      await guest.close();
    }
  });

  Future<({int guest, bool legacy})> accountTransferAvailability() =>
      _withTransfer((transfer, sources) async {
        final count = transfer.guestIds().length;
        final legacy = await sources.hasLegacy();
        requireCurrent();
        return (guest: count, legacy: legacy);
      });

  Future<bool> shouldPromptGuestTransfer() => _withTransfer((
    transfer,
    _,
  ) async {
    if (transfer.guestIds().isEmpty) return false;
    final key = 'guest_transfer_prompt:${transfer.guestPromptFingerprint()}';
    if (read('profile', key) != null) return false;
    await put('profile', key, true);
    requireCurrent();
    return true;
  });

  Future<AccountTransferResult> transferGuestToAccount() async {
    final result = await _withTransfer(
      (transfer, _) => transfer.transferGuest(),
    );
    requireCurrent();
    _runtime.scheduleOwnerSync(this);
    _runtime.scheduleWorldJobs(this);
    _runtime._personalChanged(this);
    return result;
  }

  Future<DeviceDriveArchiveContext> authorizeArchiveTransfer() async {
    requireCurrent();
    if (!accountTransferAvailable) {
      throw StateError('transfer_account_required');
    }
    return DeviceDriveArchiveAccess(
      gate: _runtime.gate,
      snapshot: DeviceDriveArchiveSnapshot.empty(),
      authorizer: _runtime.transferSources!.authorizer,
      purpose: DeviceArchiveAccessPurpose.accountTransfer,
    ).open(this);
  }

  Future<T> _withLegacyTransfer<T>(
    DeviceDriveArchiveContext context,
    Future<T> Function(AccountDriveTransfer, LegacyTransferSource) action,
  ) => _withTransfer((transfer, sources) async {
    context.requireFor(this);
    final legacy = await sources.openLegacy(context);
    try {
      context.requireFor(this);
      return await action(
        AccountDriveTransfer(
          target: transfer.target,
          guest: transfer.guest,
          requireCurrent: () {
            requireCurrent();
            context.requireFor(this);
          },
        ),
        legacy,
      );
    } finally {
      await legacy.close();
    }
  });

  Future<List<LegacyTransferRow>> legacyTransferRows(
    DeviceDriveArchiveContext context,
  ) => _withLegacyTransfer(context, (_, source) => source.read());

  Future<AccountTransferResult> transferArchiveToAccount(
    DeviceDriveArchiveContext context,
  ) async {
    final result = await _withLegacyTransfer(
      context,
      (transfer, source) => transfer.transferLegacy(source),
    );
    requireCurrent();
    _runtime._personalChanged(this);
    return result;
  }

  Future<int> cleanIncompatibleArchive(
    DeviceDriveArchiveContext context,
    List<LegacyTransferRow> rows, {
    required bool confirmed,
  }) => _withLegacyTransfer(
    context,
    (transfer, source) =>
        transfer.cleanIncompatible(source, rows, confirmed: confirmed),
  );

  Future<bool> deleteCloudHistory(
    String id, {
    required bool userConfirmed,
  }) => _manualSync(() async {
    if (!cloudDeletionEnabled || !userConfirmed) {
      throw StateError('Cloud deletion not activated/confirmed');
    }
    final remote = _manualRemote();
    if (remote is! OwnerSyncDeletionAdapter) {
      throw StateError('M2 adapter unavailable');
    }
    await run(() => _deletionClient.prepareCloudDeletion(id));
    // No owner-operation barrier across network waits; stale results are denied.
    final acknowledged = await _deletionClient.sendCloudDeletion(
      id,
      remote as OwnerSyncDeletionAdapter,
    );
    requireCurrent();
    _runtime._personalChanged(this);
    return acknowledged;
  });

  Future<void> retryConsentedCloudDeletions() async {
    if (!cloudDeletionEnabled) return;
    final ids = keys(OwnerDriveSyncClient.deletionBox)
        .whereType<String>()
        .where((key) => key.startsWith('drive:'))
        .map((key) => key.substring(6))
        .where(
          (id) =>
              cloudDeletionState(id) != 'acknowledged' &&
              (cloudDeletionState(id) != 'conflict' ||
                  cloudDeletionErrorCode(id) == 'source_unavailable'),
        )
        .take(4)
        .toList();
    for (final id in ids) {
      requireCurrent();
      final ok = await deleteCloudHistory(
        id,
        userConfirmed: true,
      ); // persisted consent, never invent a new operation
      if (!ok) break; // one offline failure per lifecycle event, not polling
    }
  }

  List<({DriveSession drive, String? key, String state})>
  manualSyncCandidates() {
    requireCurrent();
    if (owner.kind != GpsOwnerKind.account) return [];
    return OwnerDriveSyncClient(
      store: _store,
      requireCurrent: requireCurrent,
    ).manualCandidates();
  }

  OwnerSyncAccountRemoteAdapter _manualRemote() {
    requireCurrent();
    if (!manualCloudSyncAvailable) {
      throw StateError('Account cloud sync unavailable');
    }
    return _cachedCloudRemote ??= _runtime.accountSyncAdapter!(this);
  }

  Future<T> _manualSync<T>(Future<T> Function() action) async {
    requireCurrent();
    if (!_runtime._manualSyncEpochs.add(epoch)) {
      throw StateError('Sync already running');
    }
    try {
      return await action();
    } finally {
      _runtime._manualSyncEpochs.remove(epoch);
    }
  }

  Future<void> checkManualCloudConnection() => _manualSync(() async {
    await _manualRemote().verifyBackend();
    requireCurrent();
  });

  bool get automaticAccountSyncForNewDrives =>
      owner.kind == GpsOwnerKind.account && _runtime.automaticAccountSync;

  /// User consent selects exactly one eligible drive; never drains the queue.
  Future<bool> uploadSelectedDrive(String driveId) => _manualSync(() async {
    final remote = _manualRemote();
    final client = OwnerDriveSyncClient(
      store: _store,
      requireCurrent: requireCurrent,
    );
    final key = await run(() async {
      if (!client.manualCandidates().any((c) => c.drive.id == driveId)) {
        throw StateError('Selected proven account drive unavailable');
      }
      return client.enqueueDrive(driveId);
    });
    await remote.verifyBackend();
    requireCurrent();
    if (cloudDeletionEnabled) {
      final mutation = OwnerSyncMutation.fromMap(
        client.readRecord(key)!['mutation'] as Map,
      );
      final evidence = read<Map>(
        'profile',
        'cloud_lease:${mutation.sourceIdentity}',
      );
      if (evidence != null) {
        if (remote is! OwnerDriveLeaseTransport) {
          throw StateError('Lease transport unavailable');
        }
        await (remote as OwnerDriveLeaseTransport).updateLease(
          sourceIdentity: mutation.sourceIdentity,
          deviceId: evidence['deviceId'] as String,
          sessionId: evidence['sessionId'] as String,
        );
        requireCurrent();
      }
    }
    final acknowledged = await client.sendStaged(key, remote);
    requireCurrent();
    return acknowledged;
  });

  /// Explicit one-page download. Existing local data is never overwritten.
  Future<OwnerSyncDownloadResult> downloadManualCloudPage() =>
      _manualSync(() => _downloadCloudPage(limit: 1));

  /// Bounded automatic pass. Each committed page has a durable cursor; callers
  /// may schedule another pass only when the server proves more pages exist.
  Future<List<OwnerSyncDownloadResult>> downloadAutomaticCloudPages({
    int pageSize = 20,
    int maxPages = 4,
  }) => _manualSync(() async {
    final results = <OwnerSyncDownloadResult>[];
    for (var i = 0; i < maxPages; i++) {
      requireCurrent();
      final result = await _downloadCloudPage(
        limit: pageSize,
        restartCompletedSnapshot: true,
      );
      results.add(result);
      if (!result.hasMore) break;
    }
    return results;
  });

  Future<OwnerSyncDownloadResult> _downloadCloudPage({
    required int limit,
    bool restartCompletedSnapshot = false,
  }) => (() async {
    void requireDownloadOwner() {
      requireCurrent();
      if (_runtime.auth.userId != owner.userId) {
        throw StateError('Authenticated owner changed');
      }
    }

    requireDownloadOwner();
    final remote = _manualRemote();
    final client = OwnerDriveSyncClient(
      store: _store,
      requireCurrent: requireDownloadOwner,
    );
    await remote.verifyBackend();
    requireDownloadOwner();
    final page = await client.fetchDownloadPage(
      remote,
      limit: limit,
      restartCompletedSnapshot: restartCompletedSnapshot,
    );
    final result = await run(
      () => client.applyDownloadPage(
        page,
        limit: limit,
        preserveExistingDrives: true,
        restartCompletedSnapshot: restartCompletedSnapshot,
      ),
    );
    requireDownloadOwner();
    _runtime._personalChanged(this);
    return result;
  })();

  Future<void> preparePublication(String id, Iterable<PlanetSegment> segments) {
    final frozen = List<PlanetSegment>.unmodifiable(segments);
    return _runtime.withOwnerOperation((current) async {
      requireCurrent();
      if (!identical(current, this)) throw StateError('Owner view revoked');
      requireDrive(id);
      final candidates = const PlanetSegmentBuilder()
          .build(id, telemetry(id))
          .eligible;
      final allowed = {
        for (final segment in candidates)
          segment.id: jsonEncode(segment.toMap()),
      };
      if (frozen.any(
        (s) => s.sourceDriveId != id || allowed[s.id] != jsonEncode(s.toMap()),
      )) {
        throw StateError('Publication source mismatch');
      }
      await _store.repositories(owner).prepareSegments(frozen);
    });
  }

  DriveScoreRecord? score(String driveId) {
    final record = read<DriveScoreRecord>(
      'drive_scores',
      DriveScoreStorageService.keyFor(
        driveId,
        DriveScoreRecord.currentAlgorithmVersion,
      ),
    );
    if (record != null && record.driveId != driveId) {
      throw StateError('Owner score identity mismatch');
    }
    return record;
  }

  DriveTimeAnalysis? timing(String driveId) {
    final telemetry = read<DriveTelemetryRecord>('drive_telemetry', driveId);
    return telemetry == null ? null : DriveTimeAnalysis.fromRecord(telemetry);
  }

  CareerStatistics career() {
    requireCurrent();
    final result = _store.repositories(owner).careerStatistics();
    if (result == null) throw StateError('Owner Career baseline not prepared');
    return result;
  }

  Future<WorldIndexSnapshot?> worldSnapshot() =>
      load((_) => _store.worldIndex(owner).getActiveSnapshot());
  Future<PosterStore> posters() {
    requireCurrent();
    return _store.posters(
      owner,
      requireCurrent: requireCurrent,
      requireDrive: requireDrive,
      epoch: epoch,
      operations: this,
    );
  }

  Future<List<ValidatedRoad>?> worldRoads() =>
      load((_) => _store.worldSources(owner).getAllValidatedRoads());

  Future<List<WorldPendingJob>?> worldPendingJobs() =>
      load((_) => _store.worldSources(owner).getPendingJobs());

  Future<ResolvedWorldTrace?> resolveWorldTrace(String id) async {
    final data = await worldMap();
    return data.traces.where((t) => t.trace.id == id).firstOrNull;
  }

  Future<WorldTraceDetail?> worldTraceDetail(String id) async {
    final trace = await resolveWorldTrace(id);
    if (trace == null) return null;
    final detail = await worldDetails().loadTrace(
      trace: trace.trace,
      geometry: trace.geometry,
    );
    requireCurrent();
    return detail;
  }

  List<DriveSession> worldDrives() {
    requireCurrent();
    return _store
        .repositories(owner)
        .rebuildSources()
        .map((s) => s.drive)
        .toList();
  }

  Future<LegacyWorldBackfillPreview> previewLegacyWorldBackfill() async {
    requireCurrent();
    if (owner.kind != GpsOwnerKind.account) {
      return const LegacyWorldBackfillPreview(
        inspected: 0,
        candidates: [],
        alreadyProcessed: 0,
        ineligible: 0,
      );
    }
    final snapshot = await _store.worldIndex(owner).getActiveSnapshot();
    requireCurrent();
    return LegacyWorldBackfill.inspect(
      store: _store,
      owner: owner,
      drives: drives(),
      snapshot: snapshot,
    );
  }

  /// Explicit, consent-gated local World recovery. The caller must explain
  /// that route coordinates are sent to the configured road-matching provider.
  /// No History, score, Career, sync outbox, or legacy archive row is written.
  Future<LegacyWorldBackfillResult> backfillLegacyWorld(
    LegacyWorldBackfillPreview preview, {
    required bool mapMatchingConsent,
  }) => run(() async {
    if (owner.kind != GpsOwnerKind.account) {
      throw StateError('legacy_world_account_required');
    }
    if (!mapMatchingConsent) {
      throw StateError('legacy_world_map_matching_consent_required');
    }
    final matching = _runtime.worldRoadMatching;
    if (matching == null) throw StateError('Owner World matching unavailable');
    var processed = 0, already = 0, ineligible = 0, failed = 0;
    final repositories = _store.repositories(owner);
    final world = _store.worldSources(owner);
    final index = _store.worldIndex(owner);
    final lifecycle = ScopedLifecycle(_store);
    Future<List<CanonicalTelemetryPoint>> noLegacyTelemetry(String _) async =>
        const [];
    final validation = MyWorldValidationService(
      repository: world,
      roadMatching: matching,
      telemetryLoader: noLegacyTelemetry,
      hasDeletion: lifecycle.worldHasDeletion,
    );
    final processor = WorldRecordProcessingService(
      repository: world,
      indexRepository: index,
      telemetryLoader: noLegacyTelemetry,
      worldDeleted: lifecycle.worldDeleted,
      traceFilter: lifecycle.filterTraces,
    );
    for (final candidate in preview.candidates) {
      requireCurrent();
      final source = repositories.source(candidate.driveId);
      final drive = source?.drive;
      if (drive == null ||
          !LegacyWorldBackfill.hasVerifiedLegacyTransfer(
            _store,
            owner,
            candidate.driveId,
          ) ||
          LegacyWorldBackfill.routeFingerprint(drive) !=
              candidate.routeFingerprint ||
          LegacyWorldBackfill.routeDistanceMeters(drive) <
              MyWorldRules.minimumValidDistanceMeters ||
          lifecycle.worldHasDeletion(drive.id)) {
        ineligible++;
        continue;
      }
      final currentSnapshot = await index.getActiveSnapshot();
      requireCurrent();
      if (currentSnapshot.hasProcessedDrive(drive.id)) {
        already++;
        continue;
      }
      await _store.put(owner, LegacyWorldBackfill.markerBox, drive.id, {
        'version': 1,
        'status': 'matching',
        'ownerScope': owner.targetStore,
        'ownerEpoch': epoch,
        'routeFingerprint': candidate.routeFingerprint,
        'provenance': 'legacy_device_archive_route_v1',
        'score': null,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      });
      requireCurrent();
      try {
        final validated = await validation.validateDrive(drive);
        requireCurrent();
        final road = validated.road;
        if (validated.state != WorldProcessingState.readyForWorldProcessing ||
            road == null ||
            road.processingVersion !=
                MyWorldRules.validatedRoadProcessingVersion ||
            road.validDistanceMeters <
                MyWorldRules.minimumValidDistanceMeters ||
            road.geometry.length < 2) {
          if (validated.state ==
                  WorldProcessingState.rejectedInsufficientValidDistance ||
              validated.state == WorldProcessingState.failedPermanent) {
            ineligible++;
          } else {
            failed++;
          }
          continue;
        }
        await _store.put(owner, LegacyWorldBackfill.markerBox, drive.id, {
          'version': 1,
          'status': 'validated',
          'ownerScope': owner.targetStore,
          'ownerEpoch': epoch,
          'routeFingerprint': candidate.routeFingerprint,
          'provenance': 'legacy_device_archive_route_v1',
          'validatedRoadId': road.id,
          'score': null,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        });
        requireCurrent();
        final result = await processor.processReadyDrive(drive.id);
        requireCurrent();
        if (result.outcome == WorldRecordProcessingOutcome.processed ||
            result.outcome == WorldRecordProcessingOutcome.alreadyProcessed) {
          await _store.put(owner, LegacyWorldBackfill.markerBox, drive.id, {
            'version': 1,
            'status': 'processed',
            'ownerScope': owner.targetStore,
            'ownerEpoch': epoch,
            'routeFingerprint': candidate.routeFingerprint,
            'provenance': 'legacy_device_archive_route_v1',
            'validatedRoadId': road.id,
            'traceCount': result.traceCount,
            'score': null,
            'updatedAt': DateTime.now().toUtc().toIso8601String(),
          });
          processed++;
        } else {
          failed++;
        }
      } catch (_) {
        requireCurrent();
        failed++;
      }
    }
    requireCurrent();
    if (processed > 0) _worldChanged();
    return LegacyWorldBackfillResult(
      processed: processed,
      alreadyProcessed: already,
      ineligible: ineligible,
      failed: failed,
    );
  });

  Future<MyWorldMapData> worldMap() async {
    requireCurrent();
    final value = await MyWorldReadService(
      repository: _store.worldSources(owner),
      indexRepository: _store.worldIndex(owner),
      traceFilter: ScopedLifecycle(_store).filterTraces,
      telemetryLoader: (id) async =>
          _store.repositories(owner).source(id)?.telemetry?.points ?? const [],
    ).load();
    requireCurrent();
    return value;
  }

  WorldTraceDetailService worldDetails() {
    requireCurrent();
    final repositories = _store.repositories(owner);
    return WorldTraceDetailService(
      driveLoader: (id) {
        requireCurrent();
        return repositories.source(id)?.drive;
      },
      scoreLoader: (id) {
        requireCurrent();
        return repositories.source(id)?.score;
      },
      telemetryLoader: (id) async {
        requireCurrent();
        return repositories.source(id)?.telemetry?.points ?? const [];
      },
      activeDistanceLoader: (id) async {
        requireCurrent();
        final value = await _store.worldIndex(owner).activeDistanceForDrive(id);
        requireCurrent();
        return value;
      },
    );
  }

  /// The write is pinned to this store until completion. External Auth revokes
  /// the view immediately, but the runtime drains this operation before close.
  Future<WorldRebuildResult> rebuildWorld() => run(() async {
    final result = await _rebuildWorld();
    if (result.success) _worldChanged();
    return result;
  });

  Future<WorldRebuildResult> _rebuildWorld({
    String reason = 'manualRebuild',
  }) async {
    final repositories = _store.repositories(owner);
    final sources = repositories.rebuildSources();
    final byId = {for (final source in sources) source.drive.id: source};
    final lifecycle = ScopedLifecycle(_store);
    final repository = _store.worldSources(owner);
    final index = _store.worldIndex(owner);
    Future<List<CanonicalTelemetryPoint>> telemetry(String id) async =>
        byId[id]?.telemetry?.points ?? const [];
    final processor = WorldRecordProcessingService(
      repository: repository,
      indexRepository: index,
      telemetryLoader: telemetry,
      worldDeleted: lifecycle.worldDeleted,
      traceFilter: lifecycle.filterTraces,
    );
    return MyWorldRebuildService(
      repository: repository,
      indexRepository: index,
      driveLoader: () async => sources.map((s) => s.drive).toList(),
      telemetryLoader: telemetry,
      processingService: processor,
      driveEligibility: (id) =>
          byId[id]?.score != null ||
          (byId[id] != null &&
              LegacyWorldBackfill.markerMatches(
                _store,
                owner,
                byId[id]!.drive,
              )),
      worldDeleted: lifecycle.worldDeleted,
      traceFilter: lifecycle.filterTraces,
    ).rebuild(targetVersion: DriveScoreAlgorithmVersion.v1, reason: reason);
  }

  Future<void> deleteWorldTrace(String id) => run(() async {
    try {
      await _deleteWorldTrace(id);
    } finally {
      _worldChanged();
    }
  });

  Future<void> _deleteWorldTrace(String id) async {
    final index = _store.worldIndex(owner);
    final repository = _store.worldSources(owner);
    final lifecycle = ScopedLifecycle(_store);
    final before = await index.getActiveSnapshot();
    final selected = before.traces.where((t) => t.id == id).firstOrNull;
    final key = 'worldTrace:$id';
    final prior = _store.read<Map>(owner, 'local_lifecycle_v1', key);
    if (selected == null && prior == null) {
      throw StateError('Owner World trace unavailable');
    }
    for (final trace in before.traces) {
      if (_store.repositories(owner).source(trace.sourceDriveSessionId) ==
              null ||
          await repository.getValidatedRoad(trace.validatedRoadId) == null) {
        throw StateError('World source incomplete; deletion blocked');
      }
    }
    // Reflush before every retry. An in-memory failed write is not durability.
    await lifecycle.serialized(
      () => _store.put(
        owner,
        'local_lifecycle_v1',
        key,
        prior ??
            {
              'version': 1,
              'state': 'prepared',
              'sourceId': selected!.sourceDriveSessionId,
              'roadId': selected.validatedRoadId,
              'sectionId': selected.matchedSectionId,
              'start': selected.startOffsetMeters,
              'end': selected.endOffsetMeters,
            },
      ),
    );
    final filtered = lifecycle.filterTraces(before.traces);
    if (filtered.length != before.traces.length ||
        List.generate(
          filtered.length,
          (i) => filtered[i].id != before.traces[i].id,
        ).any((v) => v)) {
      final result = await _rebuildWorld(
        reason: 'independentWorldDeletion:$id',
      );
      if (!result.success) throw StateError('World deletion needs recovery');
    }
    final intent = _store.read<Map>(owner, 'local_lifecycle_v1', key)!;
    await _purgeDeletedWorldSource(intent['sourceId'] as String);
    await _store.put(owner, 'local_lifecycle_v1', key, {
      ...intent,
      'state': 'completed',
    });
  }

  Future<void> _purgeDeletedWorldSource(String id) async {
    final lifecycle = ScopedLifecycle(_store);
    if (_store.read(owner, 'drives', id) != null ||
        !lifecycle.worldHasDeletion(id)) {
      return;
    }
    if ((await _store.worldIndex(owner).getActiveTracesForDrive(id))
        .isNotEmpty) {
      return;
    }
    final source = _store.repositories(owner).source(id);
    if (source == null) return;
    for (final road in source.roads.where(
      (r) =>
          r.processingVersion == MyWorldRules.validatedRoadProcessingVersion &&
          r.validDistanceMeters >= MyWorldRules.minimumValidDistanceMeters,
    )) {
      final footprint = const WorldIndexMutationPlanner()
          .plan(
            current: WorldIndexSnapshot.empty(
              driveScoreAlgorithmVersion: 1,
              validatedRoadProcessingVersion: MyWorldRules.worldRulesVersion,
            ),
            challengerRoad: road,
            overlaps: [],
            now: road.createdAt,
          )
          .resultingSnapshot
          .traces;
      if (lifecycle.filterTraces(footprint).isNotEmpty) return;
    }
    await _store.worldSources(owner).deleteWorldDataForDrive(id);
    await _store.remove(owner, 'my_world_source_snapshots_v1', id);
  }

  /// Explicit owner-pinned worker. A matching dependency is never invented and
  /// cannot silently fall back to global/real network configuration.
  Future<void> drainWorldJobs() => run(_drainWorldJobs);

  Future<void> _drainWorldJobs() async {
    for (final key
        in _store
            .keys(owner, 'local_lifecycle_v1')
            .whereType<String>()
            .toList()) {
      final record = _store.read<Map>(owner, 'local_lifecycle_v1', key)!;
      if (record['state'] == 'completed') continue;
      if (key.startsWith('worldTrace:')) {
        await _deleteWorldTrace(key.substring(11));
      }
      if (key.startsWith('history:')) {
        await _store.repositories(owner).deleteHistory(key.substring(8));
        await _purgeDeletedWorldSource(key.substring(8));
      }
    }
    final repository = _store.worldSources(owner);
    final jobs = await repository.getPendingJobs();
    if (jobs.isEmpty) {
      _worldChanged();
      return;
    }
    final matching = _runtime.worldRoadMatching;
    if (matching == null) {
      throw StateError('Owner World matching dependency unavailable');
    }
    final repositories = _store.repositories(owner);
    final lifecycle = ScopedLifecycle(_store);
    Future<List<CanonicalTelemetryPoint>> telemetry(String id) async =>
        repositories.source(id)?.telemetry?.points ?? const [];
    await WorldPendingJobProcessor(
      repository: repository,
      validation: MyWorldValidationService(
        repository: repository,
        roadMatching: matching,
        telemetryLoader: telemetry,
        hasDeletion: lifecycle.worldHasDeletion,
      ),
      recordProcessing: WorldRecordProcessingService(
        repository: repository,
        indexRepository: _store.worldIndex(owner),
        telemetryLoader: telemetry,
        worldDeleted: lifecycle.worldDeleted,
        traceFilter: lifecycle.filterTraces,
      ),
      driveLoader: (id) => repositories.source(id)?.drive,
      driveEligibility: (id) {
        if (lifecycle.worldHasDeletion(id)) return false;
        final source = repositories.source(id);
        return source?.score != null ||
            (source != null &&
                LegacyWorldBackfill.markerMatches(_store, owner, source.drive));
      },
      drainScope: _store.path,
    ).drain();
    _worldChanged();
  }

  Future<void> enqueueWorldDrive(String id) => run(() async {
    final source = _store.repositories(owner).source(id);
    if (source == null || source.score == null) {
      throw StateError('Owner World source unavailable');
    }
    await _store
        .worldSources(owner)
        .enqueueIfAbsent(
          WorldPendingJob.pending(
            driveSessionId: id,
            type: WorldJobType.validateRoad,
            now: DateTime.now().toUtc(),
          ),
        );
  });

  Future<void> deleteHistory(String id) => _runtime.withOwnerOperation((
    current,
  ) async {
    requireCurrent();
    if (!identical(current, this)) throw StateError('Owner view revoked');
    if (cloudDeletionEnabled && historyHasCloudEvidence(id)) {
      throw StateError('Cloud History deletion requires explicit confirmation');
    }
    await _store.repositories(owner).deleteHistory(id);
    await _purgeDeletedWorldSource(id);
  });

  Future<T?> load<T extends Object>(
    Future<T> Function(LocalOwnerLease) read,
  ) async {
    requireCurrent();
    try {
      final value = await read(this);
      return isCurrent ? value : null;
    } catch (_) {
      if (!isCurrent) return null;
      rethrow;
    }
  }

  /// An already-started write stays pinned to its old owner. A transition waits
  /// for it before closing the old store; it never redirects the write.
  Future<void> put(String group, Object key, Object? value) {
    requireCurrent();
    final write = _store.put(owner, group, key, value);
    _runtime._writes.add(write);
    return write.whenComplete(() => _runtime._writes.remove(write));
  }

  /// Reuse the already-open handle; never open the same Hive directory twice.
  Future<void> transferGps({
    required GpsSessionStore journal,
    required GpsOwnershipStore ownership,
    required GpsOwnershipManifest binding,
    required Map<String, dynamic> proposed,
  }) async {
    await _runtime.withOwnerOperation((current) async {
      requireCurrent();
      if (!identical(this, current)) throw StateError('Owner view revoked');
      _store.requireOwner(binding.owner);
      final finalization = OwnedDriveFinalization(
        store: _store,
        binding: binding,
        requireCurrent: requireCurrent,
        ownerEpoch: () => epoch,
      );
      driveItReleaseAcceptanceDiagnostic(
        'transfer_started',
        binding: binding,
        ownerEpoch: epoch,
      );
      await finalization.prepare(
        automaticSyncEligible: automaticAccountSyncForNewDrives,
      );
      final sink = ScopedGpsTransferSink(_store, binding);
      await OwnedGpsSessionCoordinator(
        journal: journal,
        ownership: ownership,
        journalId: binding.journalId,
        ownerAtStart: () => throw StateError('Transfer must not read Auth'),
      ).save(
        binding.sessionId!,
        proposed,
        sink,
        beforeAcknowledgement: finalization.derive,
      );
      driveItReleaseAcceptanceDiagnostic(
        'gps_transfer_acknowledged',
        binding: binding,
        ownerEpoch: epoch,
      );
      requireCurrent();
      final sidecarVerified = await ownership.verified(
        binding.journalId,
        binding.sessionId!,
      );
      final journalVerified = await GpsSessionTransfer(journal, sink).verify(
        binding.sessionId!,
        sourceIdentity: binding.provenance.sourceIdentity,
      );
      driveItReleaseAcceptanceDiagnostic(
        'receipts_verified sidecar=$sidecarVerified journal=$journalVerified',
        binding: binding,
        ownerEpoch: epoch,
      );
      if (!sidecarVerified || !journalVerified) {
        throw StateError('Owner save receipts incomplete');
      }
      await finalization.complete();
    });
    if (_cloudLeaseSource == binding.provenance.sourceIdentity) {
      stopCloudDriveLease();
    }
    // Queue work is scheduled only after owner Hive read-back, both GPS
    // receipts, and finalization completion. It cannot make the drive save
    // fail; an absent outbox row is recovered on the next owner bootstrap.
    _runtime.scheduleOwnerSync(this);
    _runtime.scheduleWorldJobs(this);
  }

  List<String> pendingDriveFinalizations() {
    requireCurrent();
    return keys(OwnedDriveFinalization.group)
        .whereType<String>()
        .where(
          (id) =>
              read<Map>(OwnedDriveFinalization.group, id)?['state'] !=
                  'completed' ||
              !_store.writeDurable(OwnedDriveFinalization.group, id),
        )
        .toList();
  }
}

/// Dormant, dependency-injected lifecycle. OFF does not touch Auth, open boxes,
/// inspect GPS or migrate legacy data. Failure invalidates the old view first.
class LocalOwnerLifecycle extends ChangeNotifier {
  void _personalChanged(LocalOwnerLease captured) {
    if (captured.isCurrent) notifyListeners();
  }

  LocalOwnerLifecycle({
    required this.gate,
    required this.auth,
    required this.openStore,
    required this.driveInProgress,
    this.activeSessionOwner,
    this.deviceGuestOwner,
    this.worldRoadMatching,
    this.syncRemoteForTesting,
    this.accountSyncAdapter,
    this.automaticAccountSync = true,
    this.automaticAccountDownload = true,
    this.automaticCloudDeletionRetry = true,
    this.cloudDeletionEnabled = false,
    this.transferSources,
  }) {
    if (accountSyncAdapter != null &&
        (!gate.enabled || syncRemoteForTesting != null)) {
      throw StateError('Account sync composition invalid');
    }
    if (syncRemoteForTesting != null &&
        (!gate.enabled || !LocalOwnershipGate.syntheticRuntimeAvailable)) {
      throw StateError('Automatic sync adapter is test-only');
    }
  }
  final LocalOwnershipGate gate;
  final LocalOwnerAuth auth;
  final RoadMatchingService? worldRoadMatching;

  /// Fake adapter only. Production composition must leave this null.
  final OwnerSyncRemoteAdapter? syncRemoteForTesting;
  final OwnerSyncAccountRemoteAdapter Function(LocalOwnerLease)?
  accountSyncAdapter;
  final bool automaticAccountSync;
  final bool automaticAccountDownload;
  final bool automaticCloudDeletionRetry;
  final bool cloudDeletionEnabled;
  final AccountDriveTransferSources? transferSources;
  final Set<int> _manualSyncEpochs = {};
  final Set<int> _deletionRetryEpochs = {};
  Future<void> _deletionWork = Future<void>.value();
  final Future<OwnerScopedLocalStore> Function(GpsOwner) openStore;

  /// Must return true for unfinished/recoverable sessions too; errors block.
  final Future<bool> Function() driveInProgress;

  /// Only durable sidecar evidence may answer this. Null is unknown, not guest.
  final Future<GpsOwner?> Function()? activeSessionOwner;

  /// Stable local installation identity used only when Auth explicitly has no
  /// account. Existing test and legacy callers retain the anonymous guest.
  final GpsOwner? deviceGuestOwner;
  LocalOwnerState _state = LocalOwnerState.disabled;
  int _epoch = 0;
  int _worldRevision = 0;
  String? _errorCode;
  LocalOwnerState get state => _state;
  int get epoch => _epoch;
  Future<void> _worldWork = Future<void>.value();
  final Set<int> _scheduledWorldEpochs = {};
  String? _worldErrorCode;
  String? get worldErrorCode => _worldErrorCode;
  Future<void> get worldSettled => _worldWork;
  Future<void> get syncSettled async {
    while (true) {
      final work = _syncWork;
      final download = _downloadWork;
      await work;
      if (download != null) await download;
      await _deletionWork;
      if (identical(work, _syncWork) && identical(download, _downloadWork)) {
        return;
      }
    }
  }

  String? _syncErrorCode;
  String? get syncErrorCode => _syncErrorCode;
  Future<void> _syncWork = Future<void>.value();
  final Set<int> _scheduledSyncEpochs = {};
  final Set<int> _syncRescheduleEpochs = {};
  Future<void>? _downloadWork;
  final Set<int> _scheduledDownloadEpochs = {};
  final Set<int> _downloadRescheduleEpochs = {};
  String? _downloadErrorCode;
  String? get downloadErrorCode => _downloadErrorCode;

  OwnerDownloadSyncState _downloadState = OwnerDownloadSyncState.idle;
  OwnerDownloadSyncState get downloadState => _downloadState;

  /// Bounded pages per scheduler pass; network waits never hold the owner
  /// write barrier. Manual and automatic downloads share the same guard.
  void scheduleOwnerDownload(LocalOwnerLease captured) {
    if (_closed ||
        !captured.isCurrent ||
        captured.owner.kind != GpsOwnerKind.account ||
        auth.userId != captured.owner.userId ||
        !automaticAccountSync ||
        !automaticAccountDownload ||
        accountSyncAdapter == null ||
        _networkValidated == false ||
        !_scheduledDownloadEpochs.add(captured.epoch)) {
      return;
    }
    _downloadState = OwnerDownloadSyncState.pending;
    _downloadWork = (() async {
      try {
        _downloadState = OwnerDownloadSyncState.running;
        final pages = await captured.downloadAutomaticCloudPages();
        captured.requireCurrent();
        if (auth.userId != captured.owner.userId) {
          throw StateError('Authenticated owner changed');
        }
        final more = pages.isNotEmpty && pages.last.hasMore;
        _downloadErrorCode = more ? 'owner_download_pending' : null;
        _downloadState = more
            ? OwnerDownloadSyncState.pending
            : OwnerDownloadSyncState.complete;
        if (more) _downloadRescheduleEpochs.add(captured.epoch);
      } on OwnerSyncConflict catch (_) {
        if (captured.isCurrent) {
          _downloadErrorCode = 'owner_download_conflict';
          _downloadState = OwnerDownloadSyncState.conflict;
        }
      } catch (_) {
        if (captured.isCurrent) {
          _downloadErrorCode = 'owner_download_pending';
          _downloadState = OwnerDownloadSyncState.waiting;
        }
      } finally {
        _scheduledDownloadEpochs.remove(captured.epoch);
        final rerun = _downloadRescheduleEpochs.remove(captured.epoch);
        if (rerun && captured.isCurrent) scheduleOwnerDownload(captured);
        if (captured.isCurrent) notifyListeners();
      }
    })();
  }

  bool? _networkValidated;
  bool _applicationActive = true;
  Timer? _connectivityDebounce;
  DateTime? _lastConnectivityRetryAt;

  /// Network validation is only a retry hint; the backend still verifies access.
  void onConnectivityChanged(bool validated) {
    if (_closed) return;
    final previous = _networkValidated;
    _networkValidated = validated;
    if (!validated) {
      _connectivityDebounce?.cancel();
      return;
    }
    if ((previous != false && !(previous == null && _syncErrorCode != null)) ||
        !_applicationActive) {
      return;
    }
    final captured = _lease;
    if (captured == null ||
        !captured.isCurrent ||
        captured.owner.kind != GpsOwnerKind.account ||
        !automaticAccountSync ||
        accountSyncAdapter == null) {
      return;
    }
    _connectivityDebounce?.cancel();
    const debounce = Duration(milliseconds: 500);
    const cooldown = Duration(seconds: 5);
    final elapsed = _lastConnectivityRetryAt == null
        ? cooldown
        : DateTime.now().difference(_lastConnectivityRetryAt!);
    final remaining = cooldown - elapsed;
    final delay = remaining > debounce ? remaining : debounce;
    _connectivityDebounce = Timer(delay, () {
      if (_closed ||
          !_applicationActive ||
          _networkValidated != true ||
          !captured.isCurrent ||
          auth.userId != captured.owner.userId) {
        return;
      }
      final client = OwnerDriveSyncClient(
        store: captured._store,
        requireCurrent: captured.requireCurrent,
      );
      final hasUploads = client.automaticPendingKeys().isNotEmpty;
      if (hasUploads || automaticAccountDownload) {
        _lastConnectivityRetryAt = DateTime.now();
        if (hasUploads) {
          scheduleOwnerSync(captured);
        }
        if (automaticAccountDownload) {
          scheduleOwnerDownload(captured);
        }
      }
    });
  }

  void onApplicationInactive() {
    _applicationActive = false;
    _connectivityDebounce?.cancel();
  }

  /// Reconcile under the local write barrier, then perform bounded network
  /// work outside it. Account/epoch guards remain active across every await.
  void scheduleOwnerSync(LocalOwnerLease captured) {
    if (!captured.isCurrent || captured.owner.kind != GpsOwnerKind.account) {
      return;
    }
    if (!_scheduledSyncEpochs.add(captured.epoch)) {
      // A finalization can complete while the startup pass is scanning. Ensure
      // that pass is followed by one more scan instead of missing the new row.
      _syncRescheduleEpochs.add(captured.epoch);
      return;
    }
    final client = OwnerDriveSyncClient(
      store: captured._store,
      requireCurrent: captured.requireCurrent,
    );
    _syncWork =
        _exclusive(() async {
              captured.requireCurrent();
              await client.reconcileFinalizedDrives();
              if (captured.isCurrent) _syncErrorCode = null;
            }, fromAuthEvent: true)
            .then((_) async {
              captured.requireCurrent();
              final accountRemote = automaticAccountSync
                  ? accountSyncAdapter?.call(captured)
                  : null;
              if (accountRemote != null) {
                if (_networkValidated == false) return;
                final worker = OwnerDriveSyncWorker(client: client);
                final pending = client.automaticPendingKeys().take(4).toList();
                if (pending.isEmpty) {
                  if (captured.isCurrent) _syncErrorCode = null;
                  return;
                }
                await accountRemote.verifyBackend();
                captured.requireCurrent();
                if (_networkValidated == false) return;
                final result = await worker.runStagedOnce(
                  accountRemote,
                  limit: 4,
                  automaticOnly: true,
                );
                captured.requireCurrent();
                // Continue bounded passes only after a fully successful pass
                // made progress. Failures wait for a later external trigger.
                if (result.acknowledged > 0 &&
                    result.notAcknowledged == 0 &&
                    client.automaticPendingKeys().isNotEmpty) {
                  _syncRescheduleEpochs.add(captured.epoch);
                }
                if (captured.isCurrent) {
                  _syncErrorCode = result.notAcknowledged == 0
                      ? null
                      : 'owner_sync_retry_pending';
                }
                return;
              }
              final fakeRemote = syncRemoteForTesting;
              if (fakeRemote != null) {
                final result = await OwnerDriveSyncWorker(
                  client: client,
                  remote: fakeRemote,
                ).runOnce(limit: 16);
                if (captured.isCurrent) {
                  _syncErrorCode = result.notAcknowledged == 0
                      ? null
                      : 'owner_sync_retry_pending';
                }
              }
            })
            .catchError((Object error, StackTrace stack) {
              // A failed outbox flush is recoverable by the same owner on next start.
              // Keep the successful drive finalization and expose a safe status code.
              if (captured.isCurrent) {
                _syncErrorCode = 'owner_sync_queue_pending';
              }
            })
            .whenComplete(() {
              _scheduledSyncEpochs.remove(captured.epoch);
              final rerun = _syncRescheduleEpochs.remove(captured.epoch);
              if (rerun && captured.isCurrent) scheduleOwnerSync(captured);
              if (captured.isCurrent) notifyListeners();
            });
  }

  /// Lifecycle hook for a resumed application. Each call is one bounded
  /// attempt; retryable rows are not spun on while offline.
  void onOwnerResumed() {
    _applicationActive = true;
    final current = _lease;
    if ((syncRemoteForTesting != null ||
            (automaticAccountSync && accountSyncAdapter != null)) &&
        current != null &&
        current.isCurrent) {
      scheduleOwnerSync(current);
      scheduleOwnerDownload(current);
    }
    if (current != null) _scheduleDeletionRetry(current);
  }

  void _scheduleDeletionRetry(LocalOwnerLease captured) {
    if (!automaticCloudDeletionRetry ||
        !captured.cloudDeletionEnabled ||
        !_deletionRetryEpochs.add(captured.epoch)) {
      return;
    }
    _deletionWork = captured
        .retryConsentedCloudDeletions()
        .catchError((Object _) {
          // Failure/revocation keeps durable pending evidence; never report ACK.
        })
        .whenComplete(() => _deletionRetryEpochs.remove(captured.epoch));
  }

  /// Save completion never awaits this worker. Jobs remain durable on error;
  /// a fresh owner lease on startup, resume or another save retries them.
  void scheduleWorldJobs(LocalOwnerLease captured) {
    final pendingFinalizations = captured.pendingDriveFinalizations();
    if (!captured.isCurrent ||
        pendingFinalizations.isNotEmpty ||
        !_scheduledWorldEpochs.add(captured.epoch)) {
      driveItReleaseAcceptanceDiagnostic(
        'world_worker_not_scheduled pendingFinalizations=${pendingFinalizations.length}',
        ownerEpoch: captured.epoch,
      );
      return;
    }
    driveItReleaseAcceptanceDiagnostic(
      'world_worker_started',
      ownerEpoch: captured.epoch,
    );
    // A ready notification can arrive inside the Auth transition's ticket.
    // Enqueue a distinct operation after that transition; never nest a lease run.
    _worldWork =
        _exclusive(() async {
              captured.requireCurrent();
              await captured._drainWorldJobs();
            }, fromAuthEvent: true)
            .then<void>((_) async {
              if (!captured.isCurrent) return;
              final pending = await captured._store
                  .worldSources(captured.owner)
                  .getPendingJobs();
              driveItReleaseAcceptanceDiagnostic(
                'world_worker_finished pending=${pending.length} '
                'states=${pending.map((job) => job.status.name).join(',')}',
                ownerEpoch: captured.epoch,
              );
              if (captured.isCurrent) {
                _worldErrorCode =
                    pending.any(
                      (job) =>
                          job.status == WorldJobStatus.pending ||
                          job.status == WorldJobStatus.running ||
                          job.status == WorldJobStatus.retryScheduled,
                    )
                    ? 'owner_world_retry_pending'
                    : null;
              }
            })
            .catchError((Object error, StackTrace stack) {
              driveItReleaseAcceptanceDiagnostic(
                'world_worker_failed',
                ownerEpoch: captured.epoch,
                error: error,
                stackTrace: stack,
              );
              if (captured.isCurrent) {
                _worldErrorCode = 'owner_world_retry_pending';
              }
            })
            .whenComplete(() {
              _scheduledWorldEpochs.remove(captured.epoch);
              if (captured.isCurrent) notifyListeners();
            });
  }

  String? get errorCode => _errorCode;
  LocalOwnerLease? _lease;
  OwnerScopedLocalStore? _store;
  StreamSubscription<String?>? _subscription;
  final Set<Future<void>> _writes = {};
  Future<void> _tail = Future<void>.value();
  Future<void> _operationTail = Future<void>.value();
  final Object _operationZoneKey = Object();
  bool _closed = false;
  GpsOwner? _requested;

  LocalOwnerLease get lease {
    final lease = _lease;
    if (lease == null) throw StateError('Owner context not ready');
    lease.requireCurrent();
    return lease;
  }

  Future<void> get settled => _tail;
  void _notifyWorldChange(LocalOwnerLease lease) {
    if (!lease.isCurrent) return;
    _worldRevision++;
    notifyListeners();
  }

  static GpsOwner ownerFor(String? id) =>
      id == null ? const GpsOwner.guest() : GpsOwner.account(id);

  GpsOwner _ownerForAuth(String? id) => id == null
      ? deviceGuestOwner ?? const GpsOwner.guest()
      : GpsOwner.account(id);

  Future<void> start() async {
    if (!gate.enabled || _closed || _subscription != null) return;
    _subscription = auth.changes.listen(
      _request,
      onError: (Object _) {
        _invalidate(LocalOwnerState.failed, 'auth_observation_failed');
      },
    );
    _request(auth.userId);
    await settled;
  }

  void _invalidate(LocalOwnerState next, [String? code]) {
    _lease?.stopCloudDriveLease();
    _downloadErrorCode = null;
    _downloadState = OwnerDownloadSyncState.idle;
    _downloadRescheduleEpochs.clear();
    _epoch++;
    _lease = null;
    _state = next;
    _errorCode = code;
    notifyListeners();
  }

  void _request(String? id) {
    if (_closed || !gate.enabled) return;
    final GpsOwner next;
    try {
      next = _ownerForAuth(id);
    } catch (_) {
      _requested = null;
      _invalidate(LocalOwnerState.failed, 'invalid_owner_identity');
      return;
    }
    // TOKEN_REFRESHED for the same UUID must not reset navigation/caches.
    if (_requested?.targetStore == next.targetStore &&
        (state == LocalOwnerState.ready ||
            state == LocalOwnerState.preparing)) {
      final current = _lease;
      if (state == LocalOwnerState.ready && current != null) {
        scheduleOwnerSync(current);
      }
      return;
    }
    _requested = next;
    _invalidate(LocalOwnerState.preparing);
    final requestEpoch = epoch;
    _tail = _tail.then(
      (_) => _exclusive(
        () => _transition(next, requestEpoch),
        fromAuthEvent: true,
      ),
    );
  }

  /// Shared fence for identity changes, GPS creation and import quiescence.
  /// A failed operation does not poison later recovery attempts. External Auth
  /// still revokes leases synchronously; a durable GPS owner never changes.
  Future<T> _exclusive<T>(
    Future<T> Function() action, {
    bool fromAuthEvent = false,
  }) {
    final parent = Zone.current[_operationZoneKey];
    if (!fromAuthEvent && parent is _OwnerOperationTicket && parent.active) {
      return Future.error(StateError('Nested owner operation would deadlock'));
    }
    final result = _operationTail.then((_) {
      final ticket = _OwnerOperationTicket();
      return runZoned(
        action,
        zoneValues: {_operationZoneKey: ticket},
      ).whenComplete(() => ticket.active = false);
    });
    _operationTail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return result;
  }

  Future<T> withOwnerOperation<T>(
    Future<T> Function(LocalOwnerLease lease) action,
  ) {
    if (!gate.enabled) throw StateError('Ownership disabled');
    final captured = lease;
    return _exclusive(() async {
      captured.requireCurrent();
      return action(captured);
    });
  }

  Future<void> _transition(GpsOwner next, int requestEpoch) async {
    if (_closed || epoch != requestEpoch) return;
    try {
      // External Auth changes cannot relabel an active/recoverable GPS session.
      // Hide personal views until it is safely completed under its fixed owner.
      if (await driveInProgress()) {
        final fixedOwner = await activeSessionOwner?.call();
        if (fixedOwner?.targetStore != next.targetStore) {
          if (!_closed && epoch == requestEpoch) {
            _invalidate(
              LocalOwnerState.blocked,
              'gps_owner_transition_blocked',
            );
          }
          return;
        }
      }
      await Future.wait(_writes.toList());
      final old = _store;
      _store = null;
      await old?.close();
      if (_closed || epoch != requestEpoch) return;
      final opened = await openStore(next);
      if (_closed || epoch != requestEpoch) {
        await opened.close();
        return;
      }
      try {
        opened.requireOwner(next);
      } catch (_) {
        await opened.close();
        rethrow;
      }
      _store = opened;
      _worldRevision = 0;
      _worldErrorCode = null;
      _lease = LocalOwnerLease._(this, opened, requestEpoch);
      _state = LocalOwnerState.ready;
      _errorCode = null;
      notifyListeners();
      // Startup repairs only records explicitly marked automatic at their
      // original account-owned finalization. Older rows remain untouched.
      scheduleOwnerSync(_lease!);
      scheduleOwnerDownload(_lease!);
      _scheduleDeletionRetry(_lease!);
    } catch (_) {
      if (!_closed && epoch == requestEpoch) {
        _invalidate(LocalOwnerState.failed, 'owner_context_unavailable');
      }
    }
  }

  /// Quiesce personal access before the SDK can replace its session. The
  /// current GPS/owner fence remains held until the Auth operation returns.
  Future<T> authorizeIdentityChange<T>(
    Future<T> Function() change, {
    bool revokeBeforeChange = false,
  }) async {
    if (!gate.enabled) {
      return change();
    }
    final result = await _exclusive(() async {
      if (_closed || await driveInProgress()) {
        throw StateError('GPS session must finish before account change');
      }
      if (!revokeBeforeChange) return change();
      // Recheck inside the serialized boundary, after waiting for GPS state.
      lease.requireCurrent();
      _requested = null;
      _invalidate(LocalOwnerState.preparing);
      try {
        return await change();
      } finally {
        // Auth events may be delivered later than the SDK session mutation.
        // Reconcile even on failure; no stored drive is rewritten or deleted.
        _request(auth.userId);
      }
    });
    await settled;
    return result;
  }

  Future<void> retry() async {
    if (!gate.enabled || _closed) return;
    _requested = null;
    _request(auth.userId);
    await settled;
  }

  /// A confirmed server deletion may finish inside authorizeIdentityChange's
  /// existing ticket or be resumed later, after Auth has revoked that account.
  Future<void> withDeletedOwnerClosed(String uid, Future<void> Function() action) {
    Future<void> closeAndRun() async {
      if (_closed || await driveInProgress()) throw StateError('GPS producer is busy');
      final old = _store;
      if (old != null && old.owner.userId == uid) {
        _invalidate(LocalOwnerState.preparing);
        await Future.wait(_writes.toList());
        await old.close();
        _store = null;
      }
      await action();
    }
    final ticket = Zone.current[_operationZoneKey];
    if (ticket is _OwnerOperationTicket && ticket.active) return closeAndRun();
    return _exclusive(closeAndRun);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _connectivityDebounce?.cancel();
    _invalidate(LocalOwnerState.closed);
    await _subscription?.cancel();
    await _tail;
    await _operationTail;
    await Future.wait(_writes.toList());
    await _store?.close();
    _store = null;
  }
}
