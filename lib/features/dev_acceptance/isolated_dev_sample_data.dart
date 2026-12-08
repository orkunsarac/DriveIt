import 'package:hive/hive.dart';

import '../../features/my_world/models/validated_road.dart';
import '../../features/my_world/models/world_pending_job.dart';
import '../../features/my_world/models/world_processing.dart';
import '../../features/my_world/persistence/my_world_hive.dart';
import '../../models/canonical_telemetry_point.dart';
import '../../models/drive_score_record.dart';
import '../../models/drive_session.dart';
import '../../models/route_point.dart';
import '../../services/career_contribution_repository.dart';
import '../../services/drive_score_storage_service.dart';
import '../../services/drive_storage_service.dart';
import '../../services/drive_telemetry_storage_service.dart';
import '../../services/install_onboarding_store.dart';
import '../../services/local_lifecycle_journal.dart';

/// Seeds one local-only synthetic trip for an empty isolated debug install.
/// Any existing drive, score, telemetry, career, or My World data blocks seeding.
abstract final class IsolatedDevSampleData {
  static const _attemptKey = 'isolated_dev_sample_data_v1';
  static const driveId = 'isolated-dev-synthetic-drive-v1';

  static bool maySeed({
    required bool attempted,
    required bool hasExistingLocalData,
  }) => !attempted && !hasExistingLocalData;

  static Future<void> seedIfEmpty(Box<dynamic> preferences) async {
    if (!maySeed(
      attempted: preferences.get(_attemptKey) != null,
      hasExistingLocalData: _hasExistingLocalData(),
    )) {
      if (preferences.get(_attemptKey) == null) {
        await preferences.put(_attemptKey, 'skipped_existing_local_data');
      }
      return;
    }

    final startedAt = DateTime.utc(2026, 12, 1, 12);
    const sampleCount = 25;
    final points = List<CanonicalTelemetryPoint>.generate(sampleCount, (i) {
      return CanonicalTelemetryPoint(
        latitude: 41.0,
        longitude: 29.0 + i * 0.0005,
        timestamp: startedAt.add(Duration(seconds: i * 5)),
        speedMps: 8.4,
        headingDegrees: 90,
        altitudeMeters: 20,
        accuracyMeters: 4,
        distanceFromPreviousMeters: i == 0 ? 0 : 42,
        accelerationMps2: 0,
        speedSource: 'synthetic_test',
      );
    });
    final drive = DriveSession(
      id: driveId,
      date: startedAt,
      distance: 1008,
      durationSeconds: 120,
      averageSpeed: 30.24,
      maxSpeed: 30.24,
      mapImagePath: '',
      route: points
          .map(
            (point) => RoutePoint(
              latitude: point.latitude,
              longitude: point.longitude,
            ),
          )
          .toList(growable: false),
    );

    try {
      await DriveStorageService.saveDrive(
        drive,
        telemetry: points,
        acquisitionMetadata: const <String, dynamic>{
          'syntheticTestFixture': true,
        },
      );
      await DriveStorageService.saveDriveName(
        driveId,
        'İZOLASYON TESTİ · Sentetik sürüş',
      );
      await preferences.put(_attemptKey, 'seeded');
    } catch (_) {
      // Keep local app access available if a synthetic analytics write fails.
      await preferences.put(_attemptKey, 'attempted_failed');
    }
  }

  static bool _hasExistingLocalData() {
    if (Hive.box<DriveSession>('drives').isNotEmpty ||
        Hive.box<DriveScoreRecord>(DriveScoreHive.boxName).isNotEmpty ||
        Hive.box<DriveTelemetryRecord>(DriveTelemetryHive.boxName).isNotEmpty ||
        Hive.box<dynamic>(CareerContributionRepository.boxName).isNotEmpty ||
        Hive.box<dynamic>('drive_names').isNotEmpty ||
        Hive.box<ValidatedRoad>(MyWorldHive.validatedRoadsBoxName).isNotEmpty ||
        Hive.box<WorldDriveProcessingRecord>(
          MyWorldHive.processingBoxName,
        ).isNotEmpty ||
        Hive.box<WorldPendingJob>(MyWorldHive.pendingJobsBoxName).isNotEmpty ||
        Hive.box<dynamic>(LocalLifecycleJournal.boxName).isNotEmpty) {
      return true;
    }
    return false;
  }
}
