import '../services/route_service.dart';
import '../services/foreground_service.dart';
import '../models/route_point.dart';
import '../models/drive_telemetry_sample.dart';
import '../models/canonical_telemetry_point.dart';
import '../models/drive_session.dart';
import '../services/drive_storage_service.dart';
import 'drive_completion_screen.dart';
import '../services/drive_telemetry_analyzer.dart';
import '../theme/drive_map_visuals.dart';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import '../services/gps_failure.dart';
import '../services/drive_recovery_status.dart';
import '../widgets/gps_recovery_notice.dart';
import '../services/drive_time_analysis.dart';
import '../services/drive_route_projection.dart';
import '../services/local_owner_lifecycle.dart';

class MapScreen extends StatefulWidget {
  final bool resumeDrive;
  final bool finishOnOpen;
  final bool resumeIfServiceStopped;
  final LocalOwnerLease? ownerLease;
  final Widget? activeGroupAction;
  final ValueChanged<bool>? onRecordingChanged;
  const MapScreen({
    super.key,
    this.resumeDrive = false,
    this.finishOnOpen = false,
    this.resumeIfServiceStopped = false,
    this.ownerLease,
    this.activeGroupAction,
    this.onRecordingChanged,
  });

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  void _requireOwner() {
    final lease = widget.ownerLease;
    if (lease != null) ForegroundService.requireOwnerLease(lease);
  }

  final RouteService routeService = RouteService();

  GoogleMapController? mapController;

  StreamSubscription<Position>? positionStream;

  bool isDriving = false;
  bool isCountingDown = false;
  int countdownValue = 0;

  DateTime? driveStartTime;
  Duration driveDuration = Duration.zero;

  double maxSpeed = 0;
  double averageSpeed = 0;
  double currentSpeed = 0;
  int elapsedSeconds = 0;
  int stopCount = 0;
  int stoppedSeconds = 0;
  Timer? elapsedTimer;
  Timer? backgroundSyncTimer;
  String? _gpsSessionId;
  DateTime? _gpsStoppedAt;
  int _lastGpsSequence = 0;
  bool _syncBusy = false;
  bool _stopping = false;
  bool _allowPopOnce = false;
  bool _finishRequested = false;
  DriveSession? _pendingDrive;
  DriveSession? _verifiedDrive;
  Map<String, dynamic> _saveMetadata = const {};
  String? _gpsWarning;
  bool _gpsWaiting = false;
  GpsFailure? _recoveryFailure;
  bool _recovering = false;
  final List<DriveTelemetrySample> _telemetrySamples = [];
  final List<CanonicalTelemetryPoint> _canonicalTelemetry = [];

  Position? currentPosition;
  Set<Marker> locationMarkers = {};
  Set<Polyline> visiblePolylines = {};
  BitmapDescriptor? _arrowIcon;
  BitmapDescriptor? _stationaryIcon;
  BitmapDescriptor? _startIcon;
  BitmapDescriptor? _finishIcon;
  double _lastIconZoom = 14;
  LatLng? _lastMarkerPosition;
  LatLng? _driveOrigin;
  double _markerRotation = 0;
  bool _isCanonicalMoving = false;

  void _syncRouteOverlay() => visiblePolylines = routeService.polylines;
  void _onGpsTaskData(Object data) {
    if (data is Map && data['gpsRecordingError'] == false && mounted) {
      setState(() {
        _gpsWarning = null;
        _gpsWaiting = false;
      });
    }
    if (data is Map &&
        data['gpsRecordingError'] == true &&
        data['gpsErrorCode'] is String) {
      _warnGps(GpsFailure.fromId(data['gpsErrorCode'] as String));
    }
  }

  void _warnGps([
    Object? error,
    GpsErrorCode fallback = GpsErrorCode.recovery,
  ]) {
    if (!mounted) return;
    final failure = error == null
        ? GpsFailure(fallback)
        : GpsFailure.from(error, fallback);
    failure.report('map_ui');
    setState(() {
      _gpsWarning = '${failure.id}: ${failure.description}';
      _gpsWaiting = failure.code == GpsErrorCode.gpsUnavailable;
      if (_gpsWaiting) currentSpeed = 0;
    });
  }

  Future<void> _syncGps({bool finishing = false}) async {
    if (_syncBusy) return;
    _syncBusy = true;
    try {
      final id = _gpsSessionId;
      if (id == null) throw GpsFailure(GpsErrorCode.recovery);
      _requireOwner();
      if (widget.ownerLease != null) {
        await ForegroundService.verifyOwnerSession(widget.ownerLease!, id);
      }
      final saved = await ForegroundService.readPoints(id, _lastGpsSequence);
      if (!mounted) return;
      _requireOwner();
      final session = await ForegroundService.activeSession();
      if (!mounted) return;
      setState(() {
        if (session?.error != null) {
          final failure = GpsFailure.fromId(session!.error!);
          _gpsWarning = '${failure.id}: ${failure.description}';
          _gpsWaiting = failure.code == GpsErrorCode.gpsUnavailable;
        } else if (saved.isNotEmpty) {
          _gpsWarning = null;
        }
        for (final value in saved) {
          if (value['sessionId'] != id) {
            throw StateError('GPS session mismatch');
          }
          final seq = value['sequence'] as int;
          if (seq != _lastGpsSequence + 1) throw StateError('GPS sequence gap');
          final point = _recordBackgroundTelemetry(value);
          if (point == null) throw StateError('GPS journal point invalid');
          _consumeCanonicalPoint(point);
          _lastGpsSequence = seq;
          _driveOrigin ??= LatLng(point.latitude, point.longitude);
          _updateLocationMarker(
            point.latitude,
            point.longitude,
            heading: point.headingDegrees,
          );
        }
      });
    } catch (error) {
      _warnGps(error, GpsErrorCode.sqliteRead);
      if (mounted) {
        setState(
          () => _recoveryFailure = GpsFailure.from(
            error,
            GpsErrorCode.sqliteRead,
          ),
        );
      }
      if (finishing) rethrow;
    } finally {
      _syncBusy = false;
    }
  }

  CanonicalTelemetryPoint? _recordBackgroundTelemetry(
    Map<String, dynamic> value,
  ) {
    final point = CanonicalTelemetryPoint.fromMap(value);
    if (point == null) return null;
    if (_canonicalTelemetry.isNotEmpty &&
        !_canonicalTelemetry.last.timestamp.isBefore(point.timestamp)) {
      return null;
    }
    _canonicalTelemetry.add(point);
    _telemetrySamples.add(
      DriveTelemetrySample(
        latitude: point.latitude,
        longitude: point.longitude,
        speedMps: point.speedMps,
        accuracyMeters: point.accuracyMeters,
        heading: point.headingDegrees,
        altitudeMeters: point.altitudeMeters,
        timestamp: point.timestamp,
        canonicalAccelerationMps2: point.accelerationMps2,
        accelerationReliable: point.accelerationReliable,
        breakBefore: point.breakBefore,
      ),
    );
    return point;
  }

  void _consumeCanonicalPoint(CanonicalTelemetryPoint point) {
    routeService.addCanonicalPoint(point);
    currentSpeed = point.speedMps * 3.6;
    _isCanonicalMoving =
        point.speedMps >= 1.5 || point.distanceFromPreviousMeters > 0;
    if (currentSpeed > maxSpeed) maxSpeed = currentSpeed;
    _syncRouteOverlay();
  }

  bool get _hasStartMarker =>
      locationMarkers.any((marker) => marker.markerId.value == 'driveit_start');

  void _setStartMarker(LatLng position) {
    locationMarkers = {
      ...locationMarkers.where(
        (marker) => marker.markerId.value != 'driveit_start',
      ),
      Marker(
        markerId: const MarkerId('driveit_start'),
        position: position,
        icon:
            _startIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueCyan),
        anchor: const Offset(.5, .5),
        flat: true,
        infoWindow: const InfoWindow(title: 'Başlangıç noktası'),
      ),
    };
  }

  void _maybeSetStartMarker(double latitude, double longitude) {
    if (_hasStartMarker || !_isCanonicalMoving || _driveOrigin == null) {
      return;
    }
    final distanceFromOrigin = Geolocator.distanceBetween(
      _driveOrigin!.latitude,
      _driveOrigin!.longitude,
      latitude,
      longitude,
    );
    final elapsed = driveStartTime == null
        ? 0
        : DateTime.now().difference(driveStartTime!).inSeconds;
    // Keep the live arrow unobstructed at the beginning. Once movement is
    // confirmed, retain the true first point after 15 seconds or 1 km.
    if (distanceFromOrigin >= 1000 || elapsed >= 15) {
      _setStartMarker(_driveOrigin!);
    }
  }

  void _setFinishMarker(List<RoutePoint> route) {
    if (route.isEmpty) return;
    final end = route.last;
    final finish = Marker(
      markerId: const MarkerId('driveit_finish'),
      position: LatLng(end.latitude, end.longitude),
      icon:
          _finishIcon ??
          BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueMagenta),
      anchor: const Offset(.5, .5),
      flat: true,
      infoWindow: const InfoWindow(title: 'Bitiş noktası'),
    );
    locationMarkers = {
      ...locationMarkers.where(
        (marker) => marker.markerId.value != 'driveit_finish',
      ),
      finish,
    };
  }

  Future<void> _createEndpointIcons() async {
    _startIcon = await _createRaceEndpointIcon(
      const ui.Color(0xff31e6ff),
      isFinish: false,
    );
    _finishIcon = await _createRaceEndpointIcon(
      const ui.Color(0xffff3d8d),
      isFinish: true,
    );
  }

  Future<BitmapDescriptor> _createRaceEndpointIcon(
    ui.Color color, {
    required bool isFinish,
  }) async {
    const size = 30.0;
    const pixelRatio = 4.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.scale(pixelRatio);
    const center = ui.Offset(15, 15);
    canvas.drawCircle(
      center,
      10,
      ui.Paint()
        ..color = color.withAlpha(120)
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 6),
    );
    canvas.drawCircle(
      center,
      7,
      ui.Paint()..color = const ui.Color(0xff071426),
    );
    canvas.drawCircle(
      center,
      7,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = color,
    );
    canvas.drawCircle(
      center,
      isFinish ? 3.2 : 2.7,
      ui.Paint()..color = isFinish ? const ui.Color(0xffffffff) : color,
    );
    final image = await recorder.endRecording().toImage(
      (size * pixelRatio).toInt(),
      (size * pixelRatio).toInt(),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.bytes(
      Uint8List.view(bytes!.buffer),
      imagePixelRatio: pixelRatio,
    );
  }

  Future<bool> _handleBack() async {
    if (_stopping) return false;
    if (_recoveryFailure != null) return true; // Leaving never stops service.
    if (isCountingDown) return false;
    if (!isDriving) return true;
    if (!mounted) return false;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Devam eden sürüş'),
        content: const Text(
          'Sürüşün hâlâ kaydediliyor. Sürüşü bitirmeden bu ekrandan çıkamazsın.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'continue'),
            child: const Text('Sürüşe dön'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'finish'),
            child: const Text('Sürüşü bitir ve kaydet'),
          ),
        ],
      ),
    );
    if (action == 'finish' && mounted) {
      await stopDriving();
    }
    return false;
  }

  Future<void> _createArrowIcon([double scale = 1]) async {
    final icon = await DriveMapVisuals.createNavigationArrow(scale: scale);
    if (mounted) {
      setState(() {
        _arrowIcon = icon;
        if (_lastMarkerPosition != null) {
          locationMarkers = {
            ...locationMarkers.where(
              (marker) => marker.markerId.value != 'driveit_current_location',
            ),
            Marker(
              markerId: const MarkerId('driveit_current_location'),
              position: _lastMarkerPosition!,
              icon: _isCanonicalMoving ? icon : (_stationaryIcon ?? icon),
              anchor: _isCanonicalMoving
                  ? const Offset(.5, .72)
                  : const Offset(.5, .5),
              flat: true,
              rotation: _markerRotation,
            ),
          };
        }
      });
    }
  }

  void _updateLocationMarker(
    double latitude,
    double longitude, {
    double? heading,
  }) {
    final next = LatLng(latitude, longitude);
    final moving = _isCanonicalMoving;
    if (moving &&
        heading != null &&
        heading.isFinite &&
        heading >= 0 &&
        heading < 360) {
      _markerRotation = heading;
    } else if (moving && _lastMarkerPosition != null) {
      final distance = Geolocator.distanceBetween(
        _lastMarkerPosition!.latitude,
        _lastMarkerPosition!.longitude,
        latitude,
        longitude,
      );
      if (distance > 1) {
        _markerRotation = Geolocator.bearingBetween(
          _lastMarkerPosition!.latitude,
          _lastMarkerPosition!.longitude,
          latitude,
          longitude,
        );
      }
    }
    _lastMarkerPosition = next;
    locationMarkers = {
      ...locationMarkers.where(
        (marker) => marker.markerId.value != 'driveit_current_location',
      ),
      Marker(
        markerId: const MarkerId('driveit_current_location'),
        position: next,
        icon: moving
            ? (_arrowIcon ??
                  BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueRed,
                  ))
            : (_stationaryIcon ??
                  BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueRed,
                  )),
        anchor: moving ? const Offset(.5, .72) : const Offset(.5, .5),
        flat: true,
        rotation: _markerRotation,
      ),
    };
  }

  Future<void> _createStationaryIcon() async {
    const logicalSize = 24.0;
    const pixelRatio = 4.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..scale(pixelRatio);
    final center = const ui.Offset(logicalSize / 2, logicalSize / 2);
    canvas.drawCircle(
      center,
      7,
      ui.Paint()
        ..color = const ui.Color(0x8834d8ff)
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 5),
    );
    canvas.drawCircle(
      center,
      5,
      ui.Paint()..color = const ui.Color(0xff071426),
    );
    canvas.drawCircle(
      center,
      5,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const ui.Color(0xff48dfff),
    );
    final image = await recorder.endRecording().toImage(
      (logicalSize * pixelRatio).toInt(),
      (logicalSize * pixelRatio).toInt(),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data != null && mounted) {
      setState(
        () => _stationaryIcon = BitmapDescriptor.bytes(
          Uint8List.view(data.buffer),
          imagePixelRatio: pixelRatio,
        ),
      );
    }
  }

  Future<void> requestPermissions() async {
    await Permission.notification.request();
  }

  Future<void> getCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      throw GpsFailure(GpsErrorCode.gpsUnavailable);
    }

    LocationPermission permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.deniedForever) {
      throw GpsFailure(GpsErrorCode.gpsUnavailable);
    }

    currentPosition = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        timeLimit: Duration(seconds: 15),
      ),
    );
    if (mounted) {
      setState(
        () => _updateLocationMarker(
          currentPosition!.latitude,
          currentPosition!.longitude,
        ),
      );
    }

    mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(
        LatLng(currentPosition!.latitude, currentPosition!.longitude),
        17,
      ),
    );
  }

  Future<void> startDriving() async {
    if (isDriving || isCountingDown || _recovering) return;
    _requireOwner();
    final status = await ForegroundService.inspectRecovery();
    if (!mounted) return;
    if (!status.canStartNewDrive) {
      setState(
        () => _recoveryFailure =
            status.failure ?? GpsFailure(GpsErrorCode.recovery),
      );
      return;
    }
    setState(() {
      isCountingDown = true;
      countdownValue = 3;
    });
    for (var value = 3; value >= 1; value--) {
      if (!mounted) return;
      setState(() => countdownValue = value);
      await Future<void>.delayed(const Duration(milliseconds: 800));
    }
    if (!mounted) return;
    setState(() {
      isCountingDown = false;
      countdownValue = 0;
    });
    try {
      await _startDrivingSession();
    } catch (error) {
      _warnGps(error);
      if (mounted) {
        setState(
          () =>
              _recoveryFailure = GpsFailure.from(error, GpsErrorCode.recovery),
        );
      }
    }
  }

  Future<void> _startDrivingSession() async {
    if (isDriving) return;
    _requireOwner();
    final session = await ForegroundService.start();
    if (!mounted) return;
    _requireOwner();

    setState(() {
      routeService.reset();
      visiblePolylines = {};
      _gpsSessionId = session.id;
      _gpsStoppedAt = null;
      _lastGpsSequence = 0;
      _gpsWarning = null;
      _telemetrySamples.clear();
      _canonicalTelemetry.clear();
      locationMarkers = locationMarkers
          .where(
            (marker) =>
                marker.markerId.value != 'driveit_start' &&
                marker.markerId.value != 'driveit_finish',
          )
          .toSet();

      isDriving = true;

      averageSpeed = 0;
      maxSpeed = 0;

      driveStartTime = session.startedAt;
      _driveOrigin = null;
      elapsedSeconds = 0;
      stopCount = 0;
      stoppedSeconds = 0;
      _isCanonicalMoving = false;
    });
    widget.onRecordingChanged?.call(true);
    elapsedTimer?.cancel();
    elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !isDriving) return;
      setState(() => elapsedSeconds++);
    });
    backgroundSyncTimer?.cancel();
    backgroundSyncTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted || !isDriving) return;
      await _syncGps();
    });

    positionStream =
        Geolocator.getPositionStream(
          locationSettings: AndroidSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 0,
            intervalDuration: Duration(milliseconds: 500),
          ),
        ).listen(
          (Position position) {
            if (!mounted) return;
            setState(() {
              _driveOrigin ??= LatLng(position.latitude, position.longitude);
              _updateLocationMarker(
                position.latitude,
                position.longitude,
                heading: position.heading,
              );
              _maybeSetStartMarker(position.latitude, position.longitude);
            });

            mapController?.animateCamera(
              CameraUpdate.newLatLng(
                LatLng(position.latitude, position.longitude),
              ),
            );
          },
          onError: (Object error) =>
              _warnGps(error, GpsErrorCode.gpsUnavailable),
        );
  }

  Future<void> stopDriving() async {
    if (_stopping || _verifiedDrive != null) return;
    _finishRequested = true;
    setState(() => _stopping = true);
    try {
      await _stopDrivingSession();
    } catch (error) {
      final code = _pendingDrive == null
          ? GpsErrorCode.serviceStop
          : GpsErrorCode.recovery;
      _warnGps(error, code);
      if (mounted) {
        setState(() => _recoveryFailure = GpsFailure.from(error, code));
      }
    } finally {
      if (mounted) setState(() => _stopping = false);
    }
  }

  Future<void> _stopDrivingSession() async {
    _requireOwner();
    if (_pendingDrive != null) {
      await _saveStoppedDrive();
      return;
    }
    // Capture foreground points before stopping; service shutdown persistence
    // is asynchronous and must not race with the final session snapshot.
    final routeBeforeStop = routeService.getRouteForSave();
    await ForegroundService.stop();
    elapsedTimer?.cancel();
    backgroundSyncTimer?.cancel();

    stopCount = await ForegroundService.readStopCount();
    stoppedSeconds = await ForegroundService.readStoppedSeconds();
    while (_syncBusy) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await _syncGps(finishing: true);
    _syncRouteOverlay();

    await positionStream?.cancel();

    if (mounted) setState(() => isDriving = false);
    widget.onRecordingChanged?.call(false);

    _gpsStoppedAt = (await ForegroundService.activeSession())?.stoppedAt;
    final journal = await ForegroundService.journal;
    final session = _gpsSessionId == null
        ? null
        : await journal.session(_gpsSessionId!);
    final events = _gpsSessionId == null
        ? const <Map<String, Object?>>[]
        : await journal.events(_gpsSessionId!);
    driveDuration = (_gpsStoppedAt ?? DateTime.now()).difference(
      driveStartTime!,
    );

    final timing = DriveTimeAnalysis.analyze(
      _canonicalTelemetry,
      metadata: {
        'startedAtMicros': session?.startedAt.microsecondsSinceEpoch,
        'stopRequestedAtMicros': session?.stoppedAt?.microsecondsSinceEpoch,
      },
    );
    averageSpeed = timing.averageSpeedKmh;
    stoppedSeconds = timing.stationaryMicros ~/ 1000000;
    stopCount = timing.stopCount;

    final projection = DriveRouteProjection(_canonicalTelemetry);
    final route = projection.route;
    if (route.isEmpty && routeBeforeStop.isNotEmpty) {
      route.addAll(routeBeforeStop);
    }
    if (mounted) {
      setState(() => _setFinishMarker(route));
    }

    final metrics = const DriveTelemetryAnalyzer().analyze(_telemetrySamples);

    final sessionId = _gpsSessionId;
    if (sessionId == null || session == null) {
      throw GpsFailure(GpsErrorCode.recovery);
    }
    _pendingDrive = DriveSession(
      id: sessionId,
      date: session.startedAt,
      distance: projection.distanceMeters,
      durationSeconds: driveDuration.inSeconds,
      averageSpeed: averageSpeed,
      maxSpeed: maxSpeed,
      mapImagePath: "",
      route: route,
      stopCount: stopCount,
      stoppedSeconds: stoppedSeconds,
      hardBrakeCount: metrics.hardBrakeCount,
      hardAccelerationCount: metrics.hardAccelerationCount,
      sharpTurnCount: metrics.sharpTurnCount,
      maxAccelerationG: metrics.maxAccelerationG,
      maxBrakingG: metrics.maxBrakingG,
      maxCorneringSpeed: metrics.maxCorneringSpeed,
      cornerCount: metrics.cornerCount,
      maxAltitude: metrics.maxAltitude,
      altitudeGain: metrics.altitudeGain,
      altitudeLoss: metrics.altitudeLoss,
      bestZeroToHundredSeconds: metrics.bestZeroToHundredSeconds,
      bestSixtyToHundredSeconds: metrics.bestSixtyToHundredSeconds,
    );
    _saveMetadata = {
      'sessionId': sessionId,
      'reliabilityPolicyVersion': 1,
      'startedAtMicros': session.startedAt.microsecondsSinceEpoch,
      'stopRequestedAtMicros': session.stoppedAt?.microsecondsSinceEpoch,
      'finalSequence': _lastGpsSequence,
      'events': events,
    };
    await _saveStoppedDrive();
  }

  Future<void> _saveStoppedDrive() async {
    _requireOwner();
    // Keep this exact draft/identity for retries, including after partial Hive
    // writes. The existing transfer owns durable intent and read-back checks.
    final drive = _pendingDrive!;
    await DriveStorageService.saveDrive(
      drive,
      telemetry: _canonicalTelemetry,
      acquisitionMetadata: _saveMetadata,
    );
    _requireOwner();
    await ForegroundService.acknowledgeSaved(drive.id, drive.id);
    if (await (await ForegroundService.journal).lifecycle(drive.id) !=
        'VERIFIED') {
      throw GpsFailure(GpsErrorCode.recovery);
    }
    _requireOwner();
    final saved = widget.ownerLease == null
        ? DriveStorageService.getDrive(drive.id)
        : widget.ownerLease!.requireDrive(drive.id);
    if (saved == null) throw GpsFailure(GpsErrorCode.recovery);
    _verifiedDrive = saved;
    if (mounted) {
      setState(() => _recoveryFailure = null);
    }
  }

  static const CameraPosition initialPosition = CameraPosition(
    target: LatLng(41.0082, 28.9784),
    zoom: 14,
  );

  @override
  void initState() {
    super.initState();
    FlutterForegroundTask.addTaskDataCallback(_onGpsTaskData);
    _recovering = widget.resumeDrive;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        _requireOwner();
        if (!widget.finishOnOpen) await requestPermissions();
        await _createArrowIcon();
        await _createStationaryIcon();
        await _createEndpointIcons();
        if (widget.resumeDrive) await _restoreSession();
        if (!mounted || _recoveryFailure != null) return;
        if (!widget.finishOnOpen) await getCurrentLocation();
      } catch (error) {
        _warnGps(error, GpsErrorCode.gpsUnavailable);
        if (widget.resumeDrive && mounted && _recovering) {
          setState(() {
            _recovering = false;
            _recoveryFailure = GpsFailure.from(error, GpsErrorCode.recovery);
          });
        }
      }
    });
  }

  Future<void> _restoreSession() async {
    final finish = widget.finishOnOpen || _finishRequested;
    if (!mounted) return;
    setState(() {
      _recovering = true;
      _recoveryFailure = null;
    });
    try {
      final status = await ForegroundService.inspectRecovery();
      if (!status.hasVerifiedSession) {
        if (status.kind == DriveRecoveryKind.none) {
          if (mounted) {
            setState(() {
              isDriving = false;
              _recovering = false;
            });
          }
          return;
        }
        throw status.failure ?? GpsFailure(GpsErrorCode.recovery);
      }
      final session = status.session!;
      _requireOwner();
      if (widget.ownerLease != null) {
        await ForegroundService.verifyOwnerSession(
          widget.ownerLease!,
          session.id,
        );
      }
      if (status.requiresDecision &&
          !widget.resumeIfServiceStopped &&
          !finish) {
        throw GpsFailure(GpsErrorCode.recovery);
      }
      elapsedTimer?.cancel();
      backgroundSyncTimer?.cancel();
      await positionStream?.cancel();
      while (_syncBusy) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      if (!mounted) return;
      // Rebuild UI only from immutable journal, never re-filter or update Hive.
      routeService.reset();
      _canonicalTelemetry.clear();
      _telemetrySamples.clear();
      maxSpeed = 0;
      currentSpeed = 0;
      _lastGpsSequence = 0;
      _gpsSessionId = session.id;
      _gpsStoppedAt = session.stoppedAt;
      driveStartTime = session.startedAt;
      await _syncGps(finishing: true);
      if (!mounted) return;
      setState(() {
        isDriving = true; // Only after verified session AND successful replay.
        elapsedSeconds = (_gpsStoppedAt ?? DateTime.now())
            .difference(driveStartTime!)
            .inSeconds;
      });
      widget.onRecordingChanged?.call(true);
      if (!finish) await ForegroundService.resumeRecording();
      elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && isDriving) {
          setState(
            () => elapsedSeconds = (_gpsStoppedAt ?? DateTime.now())
                .difference(driveStartTime!)
                .inSeconds,
          );
        }
      });
      if (session.state == 'recording' && !finish) {
        positionStream =
            Geolocator.getPositionStream(
              locationSettings: AndroidSettings(
                accuracy: LocationAccuracy.bestForNavigation,
                distanceFilter: 0,
                intervalDuration: const Duration(milliseconds: 500),
              ),
            ).listen(
              (position) {
                if (!mounted) return;
                setState(
                  () => _updateLocationMarker(
                    position.latitude,
                    position.longitude,
                    heading: position.heading,
                  ),
                );
              },
              onError: (Object error) =>
                  _warnGps(error, GpsErrorCode.gpsUnavailable),
            );
      }
      backgroundSyncTimer = Timer.periodic(const Duration(seconds: 1), (
        _,
      ) async {
        if (mounted && isDriving) await _syncGps();
      });
      if (mounted) setState(() => _recovering = false);
      if (finish && mounted) await stopDriving();
    } catch (error) {
      final failure = GpsFailure.from(error, GpsErrorCode.recovery);
      failure.report('restore');
      // Do not stop a verified background recorder or alter its session.
      if (mounted) {
        setState(() {
          _recovering = false;
          _recoveryFailure = failure;
        });
      }
    }
  }

  @override
  void dispose() {
    widget.onRecordingChanged?.call(false);
    FlutterForegroundTask.removeTaskDataCallback(_onGpsTaskData);
    elapsedTimer?.cancel();
    backgroundSyncTimer?.cancel();
    positionStream?.cancel();
    mapController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final verified = _verifiedDrive;
    if (verified != null) {
      return DriveCompletionScreen(
        driveId: verified.id,
        ownerLease: widget.ownerLease,
      );
    }
    if (_recovering) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_recoveryFailure != null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            _finishRequested ? 'Sürüş kaydı doğrulanamadı' : 'Sürüş kurtarma',
          ),
        ),
        body: GpsRecoveryNotice(
          failure: _recoveryFailure!,
          onRetry: _pendingDrive == null ? _restoreSession : stopDriving,
          busy: _stopping,
          onLeave: () => Navigator.maybePop(context),
        ),
      );
    }
    return PopScope<void>(
      canPop: _allowPopOnce || (!isDriving && !isCountingDown && !_stopping),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          if (_allowPopOnce && mounted) {
            setState(() => _allowPopOnce = false);
          }
          return;
        }
        final navigator = Navigator.of(context);
        _handleBack().then((allowed) {
          if (!allowed || !mounted || !navigator.mounted) return;
          setState(() => _allowPopOnce = true);
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted || !navigator.mounted) return;
            await navigator.maybePop();
            if (mounted && _allowPopOnce) {
              setState(() => _allowPopOnce = false);
            }
          });
        });
      },
      child: Scaffold(
        backgroundColor: const Color(0xff071225),
        body: Stack(
          children: [
            GoogleMap(
              initialCameraPosition: initialPosition,
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              markers: locationMarkers,
              onCameraMove: (camera) {
                if ((camera.zoom - _lastIconZoom).abs() > .8) {
                  _lastIconZoom = camera.zoom;
                  final scale = (camera.zoom / 14).clamp(.55, 1.0).toDouble();
                  _createArrowIcon(scale);
                }
              },
              polylines: visiblePolylines,
              style: DriveMapVisuals.darkMapStyle,
              onMapCreated: (controller) {
                mapController = controller;
                final position = currentPosition;
                if (position != null) {
                  controller.animateCamera(
                    CameraUpdate.newLatLngZoom(
                      LatLng(position.latitude, position.longitude),
                      16,
                    ),
                  );
                }
              },
            ),

            Positioned(
              left: 16,
              bottom: 16,
              child: AnimatedOpacity(
                opacity: 0,
                duration: const Duration(milliseconds: 300),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.speed, color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        "${currentSpeed.toStringAsFixed(0)} km/h",
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Row(
                  children: [
                    _control(
                      Icons.arrow_back,
                      () => Navigator.maybePop(context),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(
                        height: 58,
                        decoration: BoxDecoration(
                          color: const Color(0xee101c32),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isDriving
                                    ? const Color(0xff48e8cb)
                                    : Colors.blueGrey.shade300,
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'SÜRÜŞ MERKEZİ',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _formatElapsed(),
                              style: const TextStyle(
                                color: Color(0xff4de3c8),
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    _control(Icons.my_location, getCurrentLocation),
                  ],
                ),
              ),
            ),
            Positioned(left: 16, right: 16, bottom: 16, child: _drivePanel()),
            if (isCountingDown) _countdownOverlay(),
            if (_gpsWarning != null)
              Positioned(
                top: MediaQuery.paddingOf(context).top + 12,
                left: 16,
                right: 16,
                child: Material(
                  color: _gpsWaiting
                      ? Colors.orange.shade900
                      : Colors.red.shade900,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      _gpsWarning!,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ),
          ],
        ),
        floatingActionButton: null /* FloatingActionButton.extended(
        onPressed: () {
          if (isDriving) {
            stopDriving();
          } else {
            startDriving();
          }
        },
        icon: Icon(isDriving ? Icons.stop : Icons.play_arrow),
        label: Text(isDriving ? "Sürüşü Bitir" : "Sürüşü Başlat"),
      ), */,
      ),
    );
  }

  Widget _control(IconData icon, VoidCallback onTap) => Material(
    color: const Color(0xee101c32),
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        width: 58,
        height: 58,
        child: Icon(icon, color: Colors.white, size: 31),
      ),
    ),
  );

  Widget _countdownOverlay() => Positioned.fill(
    child: IgnorePointer(
      child: Container(
        color: const Color(0x99030b1b),
        alignment: Alignment.center,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 420),
          transitionBuilder: (child, animation) => ScaleTransition(
            scale: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutBack,
            ),
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: Text(
            '$countdownValue',
            key: ValueKey(countdownValue),
            style: const TextStyle(
              color: Color(0xff72b7ff),
              fontSize: 132,
              fontWeight: FontWeight.w900,
              shadows: [
                Shadow(color: Color(0xff1688ff), blurRadius: 28),
                Shadow(color: Color(0xff54d9ff), blurRadius: 8),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  Widget _drivePanel() => Container(
    padding: const EdgeInsets.fromLTRB(28, 22, 28, 22),
    decoration: BoxDecoration(
      color: const Color(0xf20e182b),
      borderRadius: BorderRadius.circular(28),
      border: Border.all(color: Colors.white12),
      boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 22)],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            _stat(
              currentSpeed.toStringAsFixed(0),
              'KM/SA',
              const Color(0xff50e4cb),
            ),
            _divider(),
            _stat(
              (routeService.distance / 1000).toStringAsFixed(2),
              'KM',
              Colors.white,
            ),
            _divider(),
            _stat(maxSpeed.toStringAsFixed(0), 'MAKS.', Colors.white),
          ],
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          height: 62,
          child: ElevatedButton.icon(
            onPressed: _stopping
                ? null
                : isDriving
                ? stopDriving
                : startDriving,
            icon: Icon(
              isDriving ? Icons.stop : Icons.play_arrow,
              color: Colors.black,
              size: 26,
            ),
            label: Text(
              _stopping
                  ? 'KAYDEDİLİYOR…'
                  : isDriving
                  ? 'SÜRÜŞÜ BİTİR'
                  : 'SÜRÜŞE BAŞLA',
              style: const TextStyle(
                color: Colors.black,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: isDriving
                  ? const Color(0xffe53955)
                  : const Color(0xff72a6ff),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              elevation: 0,
            ),
          ),
        ),
        if (isDriving && widget.activeGroupAction != null)
          widget.activeGroupAction!,
      ],
    ),
  );
  Widget _stat(String value, String label, Color color) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 31,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
          ),
        ),
      ],
    ),
  );
  String _formatElapsed() =>
      '${(elapsedSeconds ~/ 60).toString().padLeft(2, '0')}:${(elapsedSeconds % 60).toString().padLeft(2, '0')}';
  Widget _divider() => Container(width: 1, height: 58, color: Colors.white24);
} //
