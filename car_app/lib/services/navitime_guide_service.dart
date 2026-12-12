import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'car_obd_service.dart';
import 'car_voice_assistant_service.dart';
import 'storage_service.dart';

enum NavitimeBroadcastMode {
  muted,
  laneAndTraffic,
  full;

  String get storageValue => switch (this) {
        NavitimeBroadcastMode.muted => 'muted',
        NavitimeBroadcastMode.laneAndTraffic => 'lane_and_traffic',
        NavitimeBroadcastMode.full => 'full',
      };

  String get label => switch (this) {
        NavitimeBroadcastMode.muted => '静音',
        NavitimeBroadcastMode.laneAndTraffic => '车道与拥堵',
        NavitimeBroadcastMode.full => '完整播报',
      };

  static NavitimeBroadcastMode fromStorage(String? raw) => switch (raw) {
        'muted' => NavitimeBroadcastMode.muted,
        'lane_and_traffic' => NavitimeBroadcastMode.laneAndTraffic,
        _ => NavitimeBroadcastMode.full,
      };
}

/// Bridges native [NavitimeAccessibilityService] snapshots into Flutter,
/// provides live CAR NAVITIME context + screenshot for AI Voice Assistant,
/// and proactively speaks speed-adaptive Chinese lane, turn, speed-limit,
/// congestion, and rest-area alerts.
class NavitimeGuideService extends ChangeNotifier {
  static final NavitimeGuideService _instance =
      NavitimeGuideService._internal();
  factory NavitimeGuideService() => _instance;
  NavitimeGuideService._internal();

  static const MethodChannel _channel =
      MethodChannel('com.myyaris.my_yaris/navitime_guide');
  static const String _prefBroadcastModeKey = 'navitime_broadcast_mode';

  static final RegExp _restAreaPattern = RegExp(
    r'(SA|PA|サービスエリア|パーキング|道の駅|神明の里|休憩)',
    caseSensitive: false,
  );

  bool _initialized = false;
  bool _serviceRunning = false;
  NavitimeBroadcastMode _broadcastMode = NavitimeBroadcastMode.full;
  Map<String, dynamic>? _latestSnapshot;
  IStorageService? _storage;

  final Set<String> _announcedKeys = <String>{};
  DateTime? _lastAnnounceAt;
  DateTime? _driveStartedAt;
  DateTime? _lastSnapshotAt;
  String _lastAnnouncementText = '';

  int? _confirmedSpeedLimit;
  int? _candidateSpeedLimit;
  int _candidateSpeedLimitHits = 0;
  int _missingSpeedLimitFrames = 0;
  DateTime? _lastSpeedLimitSeenAt;
  DateTime? _lastOverspeedAlertAt;
  String? _activeManeuverId;
  int? _lastNextDestMeters;
  int _maneuverEpoch = 0;

  bool get serviceRunning => _serviceRunning;
  NavitimeBroadcastMode get broadcastMode => _broadcastMode;
  bool get autoAnnounceEnabled => _broadcastMode != NavitimeBroadcastMode.muted;
  Map<String, dynamic>? get latestSnapshot => _latestSnapshot;
  String get lastAnnouncementText => _lastAnnouncementText;
  int? get currentSpeedLimitKmh => _confirmedSpeedLimit;

  Future<void> init(IStorageService storage) async {
    _storage = storage;
    if (_initialized) return;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      _broadcastMode =
          NavitimeBroadcastMode.fromStorage(prefs.getString(_prefBroadcastModeKey));
    } catch (_) {}

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNavitimeSnapshot' && call.arguments is Map) {
        _handleSnapshot(Map<String, dynamic>.from(call.arguments as Map));
      }
    });

    await refreshStatus();
  }

  Future<void> refreshStatus() async {
    try {
      final status = await _channel.invokeMapMethod<String, dynamic>('getStatus');
      if (status != null) {
        _serviceRunning = status['running'] == true;
        final snap = status['snapshot'];
        if (snap is Map) {
          _latestSnapshot = Map<String, dynamic>.from(snap);
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> openAccessibilitySettings() async {
    try {
      await _channel.invokeMethod<bool>('openAccessibilitySettings');
    } catch (_) {}
  }

  Future<Uint8List?> getLatestScreenshotJpeg() async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('getLatestScreenshotJpeg');
      return (bytes != null && bytes.isNotEmpty) ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> setBroadcastMode(NavitimeBroadcastMode mode) async {
    _broadcastMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefBroadcastModeKey, mode.storageValue);
    } catch (_) {}
  }

  Future<void> setAutoAnnounceEnabled(bool enabled) async {
    await setBroadcastMode(
      enabled ? NavitimeBroadcastMode.full : NavitimeBroadcastMode.muted,
    );
  }

  /// Returns a fresh snapshot (within last 30s) suitable for attaching to AI voice prompts.
  Map<String, dynamic>? buildVoiceContext() {
    final snap = _latestSnapshot;
    if (snap == null) return null;
    final ts = snap['timestamp_ms'];
    if (ts is num) {
      final ageMs = DateTime.now().millisecondsSinceEpoch - ts.toInt();
      if (ageMs > 30000) return null;
    }
    return snap;
  }

  void _handleSnapshot(Map<String, dynamic> raw) {
    final now = DateTime.now();
    // Reset fatigue timer & stale speed limit after a >= 15-minute driving break
    if (_lastSnapshotAt != null &&
        now.difference(_lastSnapshotAt!) >= const Duration(minutes: 15)) {
      _driveStartedAt = now;
      _confirmedSpeedLimit = null;
      _announcedKeys.clear();
    } else {
      _driveStartedAt ??= now;
    }
    _lastSnapshotAt = now;
    _serviceRunning = true;
    _latestSnapshot = raw;
    _updateSpeedLimitTracker(raw, now);
    notifyListeners();

    if (_broadcastMode != NavitimeBroadcastMode.muted) {
      _evaluateProactiveAnnouncement(raw);
    }
  }

  double _currentSpeedKmh() {
    final spd = CarObdService().telemetryNotifier.value.speedKmh;
    if (spd != null && spd.isFinite && spd >= 0) return spd.toDouble();
    return 45.0;
  }

  void _updateSpeedLimitTracker(Map<String, dynamic> snap, DateTime now) {
    final rawLimit = snap['speed_limit_kmh'];
    if (rawLimit is! num) {
      _missingSpeedLimitFrames++;
      if (_missingSpeedLimitFrames >= 6 ||
          (_lastSpeedLimitSeenAt != null &&
              now.difference(_lastSpeedLimitSeenAt!) >=
                  const Duration(seconds: 90))) {
        _confirmedSpeedLimit = null;
        _candidateSpeedLimit = null;
        _candidateSpeedLimitHits = 0;
      }
      return;
    }
    final limit = rawLimit.toInt();
    if (limit < 20 || limit > 120) return;

    _missingSpeedLimitFrames = 0;
    _lastSpeedLimitSeenAt = now;

    if (limit == _candidateSpeedLimit) {
      _candidateSpeedLimitHits++;
    } else {
      _candidateSpeedLimit = limit;
      _candidateSpeedLimitHits = 1;
    }

    // Require 2 consecutive matching frames to eliminate sign-transition noise
    if (_candidateSpeedLimitHits >= 2 && limit != _confirmedSpeedLimit) {
      _confirmedSpeedLimit = limit;
    }
  }

  bool _canAnnounceNow({Duration minGap = const Duration(seconds: 12)}) {
    if (CarVoiceAssistantService().isBusy || CarVoiceAssistantService().isRecording) {
      return false;
    }
    final now = DateTime.now();
    if (_lastAnnounceAt != null && now.difference(_lastAnnounceAt!) < minGap) {
      return false;
    }
    return true;
  }

  /// Formats recommended lane guidance naturally WITHOUT saying "第几车道".
  static String formatNaturalLaneGuidance(
    int? laneCount,
    List<dynamic>? recLanes, {
    String fallbackSummary = '',
  }) {
    if (laneCount != null && laneCount > 0 && recLanes != null && recLanes.isNotEmpty) {
      final lanes = recLanes
          .whereType<num>()
          .map((e) => e.toInt())
          .where((e) => e >= 1 && e <= laneCount)
          .toList()
        ..sort();
      if (lanes.isNotEmpty) {
        if (lanes.length >= laneCount) return '各车道均可通行';
        if (lanes.length == 1) {
          final lane = lanes.first;
          if (lane == 1) return '请走最左侧车道';
          if (lane == laneCount) return '请走最右侧车道';
          if (lane == 2 && laneCount >= 4) return '请走偏左中间车道';
          if (lane == laneCount - 1 && laneCount >= 4) return '请走偏右中间车道';
          return '请走中间车道';
        }
        final countWord = lanes.length == 2 ? '两' : '${lanes.length}条';
        if (lanes.first == 1) return '请走左侧$countWord车道';
        if (lanes.last == laneCount) return '请走右侧$countWord车道';
        return '请走中间车道';
      }
    }
    // Strip any legacy "共X条车道" or "第X车道" phrasing from fallback text
    final cleaned = fallbackSummary
        .replaceAll(RegExp(r'共\d+条车道[，,]?\s*'), '')
        .replaceAll(RegExp(r'第[\d、]+'), '')
        .trim();
    return cleaned;
  }

  /// Detects whether the immediate next guidance point is actually the final destination
  /// or a waypoint, so we NEVER say "到目的地直行".
  static String? detectArrivalKind({
    required String nextDestName,
    required int? nextDestMeters,
    required int? remainingMeters,
    required String twoAheadDistText,
    required String twoAheadDir,
  }) {
    if (nextDestName.contains('経由地') || nextDestName.contains('途经点')) {
      return 'waypoint';
    }
    if (nextDestName.contains('目的地') ||
        nextDestName.contains('到着') ||
        nextDestName.contains('ゴール')) {
      return 'destination';
    }
    final hasTwoAhead = twoAheadDistText.trim().isNotEmpty || twoAheadDir.trim().isNotEmpty;
    if (!hasTwoAhead &&
        remainingMeters != null &&
        nextDestMeters != null &&
        remainingMeters > 0 &&
        remainingMeters <= 1500) {
      final tolerance = (remainingMeters * 0.15).round().clamp(80, 250);
      if ((remainingMeters - nextDestMeters).abs() <= tolerance) {
        return 'destination';
      }
    }
    return null;
  }

  /// Pure helper to build a concise Chinese prompt for ONLY the next intersection + two-ahead,
  /// with dedicated destination/waypoint phrasing that never appends "直行".
  static String buildNextManeuverPrompt({
    required String nextDestName,
    required int? nextDestMeters,
    required String nextTurnDir,
    required String laneText,
    required int? twoAheadMeters,
    required String twoAheadDir,
    required String traffic,
    required bool isPassedNewIntersection,
    String? arrivalKind,
    bool isCloseApproach = false,
  }) {
    if (arrivalKind == 'destination') {
      if (isCloseApproach || (nextDestMeters != null && nextDestMeters <= 250)) {
        return '即将到达目的地，请注意靠边。';
      }
      final distCn =
          nextDestMeters != null ? '前方${formatDistanceChinese(nextDestMeters)}' : '前方';
      return '$distCn到达目的地。';
    }
    if (arrivalKind == 'waypoint') {
      if (isCloseApproach || (nextDestMeters != null && nextDestMeters <= 250)) {
        return '即将到达途经点。';
      }
      final distCn =
          nextDestMeters != null ? '前方${formatDistanceChinese(nextDestMeters)}' : '前方';
      return '$distCn到达途经点。';
    }

    final parts = <String>[];
    final prefix = isPassedNewIntersection ? '下一路口，' : '';
    final distCn =
        nextDestMeters != null ? '前方${formatDistanceChinese(nextDestMeters)}' : '前方';
    final place = nextDestName.isNotEmpty ? '在$nextDestName' : '';
    final action = nextTurnDir.isNotEmpty ? nextTurnDir : '请留意导航指示';

    if (nextTurnDir.isEmpty && nextDestName.isNotEmpty) {
      parts.add('$prefix$distCn是$nextDestName，$action');
    } else if (place.isNotEmpty) {
      parts.add('$prefix$distCn$place$action');
    } else {
      parts.add('$prefix$distCn$action');
    }

    if (laneText.isNotEmpty) {
      parts.add(laneText);
    }

    if (twoAheadDir.isNotEmpty && twoAheadDir != '直行') {
      final twoDist = twoAheadMeters != null
          ? '${formatDistanceChinese(twoAheadMeters)}后'
          : '紧接着';
      parts.add('之后$twoDist$twoAheadDir');
    }

    if (traffic == 'congested') {
      parts.add('前方拥堵请提前并线');
    }

    return '${parts.join('，')}。';
  }

  /// Returns true when [speedKmh] strictly exceeds 150% of [speedLimitKmh].
  static bool isOver150PercentSpeedLimit(double speedKmh, int speedLimitKmh) {
    if (speedLimitKmh <= 0) return false;
    return speedKmh > speedLimitKmh * 1.5;
  }

  void _evaluateProactiveAnnouncement(Map<String, dynamic> snap) {
    final storage = _storage;
    if (storage == null) return;

    final obdSpeed = CarObdService().telemetryNotifier.value.speedKmh;
    final speedKmh = _currentSpeedKmh();
    final isHighwaySpeed = speedKmh >= 65.0;
    final finalMeters = isHighwaySpeed ? 500 : 280;

    // 1. High-priority safety check: Overspeed > 150% of current speed limit (45s cooldown)
    final limit = _confirmedSpeedLimit;
    if (limit != null &&
        obdSpeed != null &&
        isOver150PercentSpeedLimit(obdSpeed, limit)) {
      final now = DateTime.now();
      if ((_lastOverspeedAlertAt == null ||
              now.difference(_lastOverspeedAlertAt!) >= const Duration(seconds: 45)) &&
          _canAnnounceNow(minGap: const Duration(seconds: 4))) {
        _lastOverspeedAlertAt = now;
        _speak(storage, '注意安全，当前限速$limit，车速已超过限速百分之一百五十，请减速。');
        return;
      }
    }

    final nextDestName = (snap['next_destination_name'] ?? '').toString().trim();
    final nextDestDistText = (snap['next_destination_distance'] ?? '').toString().trim();
    final nextDestMeters = parseDistanceMeters(nextDestDistText);
    final nextTurnDir = (snap['next_turn_direction'] ?? '').toString().trim();
    final twoAheadDistText = (snap['two_ahead_distance'] ?? '').toString().trim();
    final twoAheadMeters = parseDistanceMeters(twoAheadDistText);
    final twoAheadDir = (snap['two_ahead_direction'] ?? '').toString().trim();
    final remainingDistText = (snap['remaining_distance_km'] ?? '').toString().trim();
    final remainingMeters = parseDistanceMeters(remainingDistText);

    final arrivalKind = detectArrivalKind(
      nextDestName: nextDestName,
      nextDestMeters: nextDestMeters,
      remainingMeters: remainingMeters,
      twoAheadDistText: twoAheadDistText,
      twoAheadDir: twoAheadDir,
    );

    // Only inspect the immediate next intersection item (never read 2nd/3rd/4th intersections ahead)
    final rawItems = snap['upcoming_intersections'];
    final items = rawItems is List ? rawItems : const [];
    Map<dynamic, dynamic>? nextItem;
    if (items.isNotEmpty) {
      for (final item in items) {
        if (item is Map &&
            nextDestName.isNotEmpty &&
            (item['inter_name'] ?? '').toString().trim() == nextDestName) {
          nextItem = item;
          break;
        }
      }
      if (nextItem == null && items.first is Map) {
        final first = items.first as Map;
        final firstMeters =
            parseDistanceMeters((first['distance_text'] ?? '').toString());
        if (nextDestMeters == null ||
            firstMeters == null ||
            (firstMeters - nextDestMeters).abs() <= 250) {
          nextItem = first;
        }
      }
    }

    final laneText = nextItem != null
        ? formatNaturalLaneGuidance(
            (nextItem['lane_count'] as num?)?.toInt(),
            nextItem['recommended_lanes'] as List<dynamic>?,
            fallbackSummary: (nextItem['lane_summary'] ?? '').toString(),
          )
        : '';
    final traffic = (nextItem?['traffic'] ?? 'unknown').toString();

    final hasNextInfo = arrivalKind != null ||
        nextDestName.isNotEmpty ||
        nextTurnDir.isNotEmpty ||
        laneText.isNotEmpty;

    if (hasNextInfo) {
      // Do NOT include nextTurnDir in maneuverId so arrow classifier jitter between
      // left/slight-left never falsely triggers "下一路口" repeatedly.
      final maneuverId = arrivalKind != null
          ? 'arrival:$arrivalKind'
          : (nextDestName.isNotEmpty ? nextDestName : 'unnamed_turn');
      final distanceResetUpward = _lastNextDestMeters != null &&
          nextDestMeters != null &&
          _lastNextDestMeters! <= 350 &&
          nextDestMeters > _lastNextDestMeters! + 200;
      final isNewIntersection =
          (_activeManeuverId != null && maneuverId != _activeManeuverId) ||
              distanceResetUpward;
      final isFirstManeuver = _activeManeuverId == null;

      if (isNewIntersection || isFirstManeuver) {
        _maneuverEpoch++;
        _activeManeuverId = maneuverId;
      }
      if (nextDestMeters != null) {
        _lastNextDestMeters = nextDestMeters;
      }

      // 2. Passed previous intersection -> immediately announce how to go at the new next intersection
      // (plus lane guidance and two-ahead turn if available)
      final newKey = 'next_start:$_maneuverEpoch:$maneuverId';
      final hasManeuver = arrivalKind != null || nextTurnDir.isNotEmpty;
      if (hasManeuver && !_announcedKeys.contains(newKey)) {
        if (_canAnnounceNow(minGap: const Duration(seconds: 5))) {
          _rememberKey(newKey);
          final text = buildNextManeuverPrompt(
            nextDestName: nextDestName,
            nextDestMeters: nextDestMeters,
            nextTurnDir: nextTurnDir,
            laneText: laneText,
            twoAheadMeters: twoAheadMeters,
            twoAheadDir: twoAheadDir,
            traffic: traffic,
            isPassedNewIntersection: isNewIntersection,
            arrivalKind: arrivalKind,
            isCloseApproach: false,
          );
          _speak(storage, text);
          return;
        }
      }

      // 3. Close-approach reminder right before the turn (or arrival)
      if (nextDestMeters != null && nextDestMeters <= finalMeters) {
        final nearKey = arrivalKind != null
            ? 'next_near:$_maneuverEpoch:$maneuverId'
            : 'next_near:$_maneuverEpoch:$maneuverId:${hasManeuver ? 'turn' : 'lane'}:$laneText';
        if ((hasManeuver || laneText.isNotEmpty) && !_announcedKeys.contains(nearKey) &&
            _canAnnounceNow(minGap: const Duration(seconds: 10))) {
          _rememberKey(nearKey);
          final text = buildNextManeuverPrompt(
            nextDestName: nextDestName,
            nextDestMeters: nextDestMeters,
            nextTurnDir: nextTurnDir,
            laneText: laneText,
            twoAheadMeters: twoAheadMeters,
            twoAheadDir: twoAheadDir,
            traffic: traffic,
            isPassedNewIntersection: false,
            arrivalKind: arrivalKind,
            isCloseApproach: true,
          );
          _speak(storage, text);
          return;
        }
      }
    }

    // 4. Low fuel (<20%) or fatigue (>=2h) + immediate upcoming SA/PA/道の駅 alert
    final fuelPct = CarObdService().telemetryNotifier.value.fuelLevelPercent;
    final lowFuel = fuelPct != null && fuelPct < 20.0;
    final fatigue = _driveStartedAt != null &&
        DateTime.now().difference(_driveStartedAt!) >= const Duration(hours: 2);
    if ((lowFuel || fatigue) && _canAnnounceNow()) {
      for (final item in items) {
        if (item is! Map) continue;
        final name = (item['inter_name'] ?? '').toString().trim();
        final distText = (item['distance_text'] ?? '').toString().trim();
        final meters = parseDistanceMeters(distText);
        if (name.isNotEmpty &&
            _restAreaPattern.hasMatch(name) &&
            meters != null &&
            meters <= 5000) {
          final reason = lowFuel ? 'fuel' : 'fatigue';
          final key = 'rest:$name:$reason';
          if (!_announcedKeys.contains(key)) {
            _rememberKey(key);
            final distCn = formatDistanceChinese(meters);
            final msg = lowFuel
                ? '当前油量偏低，前方$distCn有$name，建议顺路补油休息。'
                : '您已连续驾驶超过两小时，前方$distCn有$name，建议进站休息一下。';
            _speak(storage, msg);
            return;
          }
        }
      }
    }
  }

  void _rememberKey(String key) {
    if (_announcedKeys.length > 80) {
      _announcedKeys.clear();
    }
    _announcedKeys.add(key);
  }

  void _speak(IStorageService storage, String text) {
    _lastAnnounceAt = DateTime.now();
    _lastAnnouncementText = text;
    notifyListeners();
    debugPrint('[NavitimeGuide] Proactive Chinese alert: $text');
    unawaited(CarVoiceAssistantService().speakAnnouncement(storage, text));
  }

  static int? parseDistanceMeters(String raw) {
    final s = raw.trim().toLowerCase().replaceAll(',', '');
    if (s.isEmpty) return null;
    final kmMatch = RegExp(r'(\d+(?:\.\d+)?)\s*km').firstMatch(s);
    if (kmMatch != null) {
      final v = double.tryParse(kmMatch.group(1)!);
      return v != null ? (v * 1000).round() : null;
    }
    final mMatch = RegExp(r'(\d+(?:\.\d+)?)\s*m(?![a-z])').firstMatch(s);
    if (mMatch != null) {
      final v = double.tryParse(mMatch.group(1)!);
      return v?.round();
    }
    return null;
  }

  static String formatDistanceChinese(int meters) {
    if (meters >= 1000) {
      final km = (meters / 1000.0);
      return km >= 10 ? '${km.round()}公里' : '${km.toStringAsFixed(1)}公里';
    }
    final rounded = ((meters + 25) ~/ 50) * 50;
    return '${rounded < 50 ? meters : rounded}米';
  }
}
