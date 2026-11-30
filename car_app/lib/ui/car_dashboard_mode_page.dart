import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/obd_telemetry.dart';
import '../services/built_in_player_service.dart';
import '../services/car_music_queue_controller.dart';
import '../services/car_obd_service.dart';
import '../services/navitime_guide_service.dart';
import 'yaris_car_theme.dart';

/// Full-screen "GR Precision Cockpit" Digital Instrument Cluster for OttoAibox P3 Pro
/// (2022 Toyota Yaris Hybrid Z / MXPH10).
class CarDashboardModePage extends StatefulWidget {
  const CarDashboardModePage({super.key});

  @override
  State<CarDashboardModePage> createState() => _CarDashboardModePageState();
}

class _CarDashboardModePageState extends State<CarDashboardModePage> {
  static const Color _bg = Color(0xFF080A0F);
  static const Color _cardBg = Color(0xFF10141D);
  static const Color _border = Color(0xFF1E2533);
  static const Color _ink = Color(0xFFF5F7FA);
  static const Color _muted = Color(0xFF7A8699);
  static const Color _crimson = Color(0xFFE82738);
  static const Color _emerald = Color(0xFF00D48A);
  static const Color _amber = Color(0xFFF59E0B);

  final BuiltInPlayerService _player = BuiltInPlayerService();
  double _prevSpeedKmh = 0;
  DateTime _prevTime = DateTime.now();
  double _longitudinalG = 0;
  late final VoidCallback _obdListener;
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _obdListener = _onTelemetryUpdate;
    CarObdService().telemetryNotifier.addListener(_obdListener);
    _clockTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  void _onTelemetryUpdate() {
    final t = CarObdService().currentTelemetry;
    final spd = t.speedKmh;
    if (spd == null) return;
    final now = DateTime.now();
    final dt = now.difference(_prevTime).inMilliseconds / 1000.0;
    if (dt >= 0.4 && dt <= 8.0) {
      final dvMs = (spd - _prevSpeedKmh) / 3.6;
      final g = (dvMs / dt) / 9.81;
      if (mounted) {
        setState(() {
          _longitudinalG = (_longitudinalG * 0.4 + g * 0.6).clamp(-1.0, 1.0);
        });
      }
    }
    _prevSpeedKmh = spd;
    _prevTime = now;
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    CarObdService().telemetryNotifier.removeListener(_obdListener);
    super.dispose();
  }

  String _formatClock(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _formatThousands(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final rem = s.length - i;
      if (i > 0 && rem % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: ValueListenableBuilder<ObdTelemetry>(
          valueListenable: CarObdService().telemetryNotifier,
          builder: (context, t, _) {
            final speed = t.speedKmh ?? 0.0;
            final rpm = t.engineRpm ?? 0.0;
            final isEv = speed >= 1.0 && rpm < 100.0;
            final isHybridActive = rpm >= 100.0;
            final speedLimit = NavitimeGuideService().currentSpeedLimitKmh;
            final isOverspeed = speedLimit != null
                ? NavitimeGuideService.isOver150PercentSpeedLimit(speed, speedLimit)
                : speed >= 115.0;

            return Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: Column(
                children: [
                  _buildTopBar(t, isEv: isEv, isHybridActive: isHybridActive),
                  const SizedBox(height: 12),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Left Column (27%): Adaptive Hybrid/Load + Fuel & Range
                        Expanded(
                          flex: 27,
                          child: Column(
                            children: [
                              Expanded(
                                flex: 55,
                                child: _buildEnergyCard(t, isEv: isEv),
                              ),
                              const SizedBox(height: 10),
                              Expanded(
                                flex: 45,
                                child: _buildFuelCard(t),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),

                        // Center Hero (46%): Precision Dual-Arc Speedometer + RPM + Throttle Capsule
                        Expanded(
                          flex: 46,
                          child: _buildCenterSpeedStage(
                            t,
                            speed: speed,
                            rpm: rpm,
                            isEv: isEv,
                            speedLimit: speedLimit,
                            isOverspeed: isOverspeed,
                          ),
                        ),
                        const SizedBox(width: 14),

                        // Right Column (27%): G-Force Radar + 2x2 Vitals + Compact Now Playing
                        Expanded(
                          flex: 27,
                          child: Column(
                            children: [
                              Expanded(
                                flex: 38,
                                child: _buildGForceCard(),
                              ),
                              const SizedBox(height: 10),
                              Expanded(
                                flex: 38,
                                child: _buildVitalsCard(t),
                              ),
                              const SizedBox(height: 10),
                              Expanded(
                                flex: 24,
                                child: _buildCompactMusicCard(),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopBar(
    ObdTelemetry t, {
    required bool isEv,
    required bool isHybridActive,
  }) {
    final tripText = t.tripDistanceKm != null
        ? '本次 ${t.tripDistanceKm!.toStringAsFixed(1)} km'
        : '本次 -- km';
    final pillLabel = isEv
        ? 'EV DRIVE'
        : (isHybridActive ? 'HYBRID' : 'READY');
    final pillColor = isEv
        ? _emerald
        : (isHybridActive ? _crimson : const Color(0xFF64748B));

    return SizedBox(
      height: 36,
      child: Row(
        children: [
          const Text(
            'YARIS HYBRID Z',
            style: TextStyle(
              color: Color(0xFFB4BECA),
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.6,
            ),
          ),
          const SizedBox(width: 12),
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
            decoration: BoxDecoration(
              color: pillColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: pillColor.withValues(alpha: 0.8),
                width: 1.2,
              ),
              boxShadow: isEv
                  ? [
                      BoxShadow(
                        color: _emerald.withValues(alpha: 0.28),
                        blurRadius: 12,
                      ),
                    ]
                  : null,
            ),
            child: Text(
              pillLabel,
              style: TextStyle(
                color: pillColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
              ),
            ),
          ),
          const Spacer(),
          Text(
            '$tripText  ·  ${_formatClock(_now)}',
            style: const TextStyle(
              color: Color(0xFFD6DCE6),
              fontSize: 14,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const Spacer(),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFB4BECA),
              side: const BorderSide(color: Color(0xFF2B3548), width: 1.1),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              minimumSize: const Size(0, 32),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            onPressed: () => Navigator.pop(context),
            child: const Text(
              '退出仪表',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  /// Adaptive Left-Top Card:
  /// Shows HV Battery SOC + Power/Voltage when 7D2 reports SOC;
  /// seamlessly falls back to Engine Load + Fuel Rate/Consumed when HV SOC is absent.
  Widget _buildEnergyCard(ObdTelemetry t, {required bool isEv}) {
    final hasHvSoc = t.batterySoc != null;
    if (hasHvSoc) {
      final soc = t.batterySoc!.clamp(0.0, 100.0);
      final kw = t.batteryPowerKw;
      final hvV = t.batteryVoltage;
      return _GrCard(
        title: '混动能量',
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: RepaintBoundary(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: soc / 100.0),
                      duration: const Duration(milliseconds: 350),
                      curve: Curves.easeOutCubic,
                      builder: (context, animFrac, _) => CustomPaint(
                        painter: _GrSegmentedRingPainter(
                          fraction: animFrac,
                          activeColor: _emerald,
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'SOC',
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              Text(
                                '${(animFrac * 100).round()}%',
                                style: const TextStyle(
                                  color: _emerald,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w900,
                                  height: 1.08,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            _BidirectionalPowerBar(powerKw: kw ?? 0.0),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  kw != null
                      ? '${kw >= 0 ? "+" : ""}${kw.toStringAsFixed(1)} kW'
                      : '-- kW',
                  style: const TextStyle(
                    color: Color(0xFFD6DCE6),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  hvV != null ? '${hvV.round()} V' : '-- V',
                  style: const TextStyle(
                    color: Color(0xFFD6DCE6),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Graceful fallback using 100% live-verified Engine Load + Fuel Rate/Consumed
    final load = (t.engineLoad ?? 0.0).clamp(0.0, 100.0);
    final ringColor = isEv
        ? _emerald
        : (load >= 75 ? _crimson : (load >= 45 ? _amber : _emerald));
    final rateText = t.fuelRateLitersPerHour != null
        ? '${t.fuelRateLitersPerHour!.toStringAsFixed(1)} L/h'
        : '-- L/h';
    final usedText = t.totalFuelConsumedLiters != null
        ? '本趟 ${t.totalFuelConsumedLiters!.toStringAsFixed(2)} L'
        : '本趟 -- L';

    return _GrCard(
      title: '动力负荷',
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: RepaintBoundary(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: load / 100.0),
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    builder: (context, animFrac, _) => CustomPaint(
                      painter: _GrSegmentedRingPainter(
                        fraction: animFrac,
                        activeColor: ringColor,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isEv ? 'EV' : 'LOAD',
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                              ),
                            ),
                            Text(
                              '${(animFrac * 100).round()}%',
                              style: TextStyle(
                                color: ringColor,
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                                height: 1.08,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                rateText,
                style: const TextStyle(
                  color: Color(0xFFD6DCE6),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                usedText,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFuelCard(ObdTelemetry t) {
    final liters = t.fuelLevelLiters;
    final pct = t.fuelLevelPercent ??
        (liters != null ? (liters / 36.0 * 100.0).clamp(0.0, 100.0) : null);
    final estRangeKm = liters != null ? (liters * 22.5).round() : null;
    final odoKm = t.totalOdometerKm;
    final lowFuel = pct != null && pct < 20.0;

    return _GrCard(
      title: '油量与续航',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(
                Icons.local_gas_station_rounded,
                size: 16,
                color: lowFuel ? _crimson : _muted,
              ),
              const Spacer(),
              Text(
                pct != null
                    ? '${pct.round()}% · ${liters?.toStringAsFixed(1) ?? "--"} L'
                    : '--% · -- L',
                style: TextStyle(
                  color: lowFuel ? _crimson : _ink,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // 4-segment horizontal Toyota-style fuel bar
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: ((pct ?? 0.0) / 100.0).clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, frac, _) => SizedBox(
              height: 11,
              child: Row(
                children: List.generate(4, (i) {
                  final segFill = ((frac * 4.0) - i).clamp(0.0, 1.0);
                  return Expanded(
                    child: Container(
                      margin: EdgeInsets.only(right: i < 3 ? 4 : 0),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A2232),
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: const Color(0xFF2A3447),
                          width: 0.8,
                        ),
                      ),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: segFill,
                        child: Container(
                          decoration: BoxDecoration(
                            color: lowFuel ? _crimson : _ink,
                            borderRadius: BorderRadius.circular(2.2),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: RichText(
              text: TextSpan(
                children: [
                  TextSpan(
                    text: estRangeKm != null ? '$estRangeKm' : '--',
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      height: 1.05,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const TextSpan(
                    text: ' km',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Center(
            child: Text(
              odoKm != null
                  ? '总里程 ${_formatThousands(odoKm.round())} km'
                  : '总里程 -- km',
              style: const TextStyle(
                color: _muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCenterSpeedStage(
    ObdTelemetry t, {
    required double speed,
    required double rpm,
    required bool isEv,
    required int? speedLimit,
    required bool isOverspeed,
  }) {
    final throttle = (t.throttlePosition ?? 0.0).clamp(0.0, 100.0);
    final fuelRate = t.fuelRateLitersPerHour;

    return Column(
      children: [
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1.04,
              child: RepaintBoundary(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: speed),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  builder: (context, animSpeed, _) => TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: rpm),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    builder: (context, animRpm, _) => Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: Size.infinite,
                          painter: _GrDualArcGaugePainter(
                            speedKmh: animSpeed,
                            rpm: animRpm,
                            isEv: isEv,
                            isOverspeed: isOverspeed,
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 10),
                            Text(
                              animSpeed.round().toString(),
                              style: TextStyle(
                                color: isOverspeed ? _crimson : _ink,
                                fontSize: 84,
                                fontWeight: FontWeight.w900,
                                height: 0.94,
                                letterSpacing: -2,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'KM/H',
                              style: TextStyle(
                                color: _muted,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 2.2,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              animRpm > 50
                                  ? '${_formatThousands(animRpm.round())} RPM'
                                  : (isEv ? 'EV DRIVE' : '0 RPM'),
                              style: TextStyle(
                                color: isEv ? _emerald : const Color(0xFFD6DCE6),
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            if (speedLimit != null) ...[
                              const SizedBox(height: 10),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 250),
                                width: 38,
                                height: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: _crimson,
                                    width: 4,
                                  ),
                                  boxShadow: isOverspeed
                                      ? [
                                          BoxShadow(
                                            color: _crimson.withValues(alpha: 0.65),
                                            blurRadius: 16,
                                            spreadRadius: 2,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Text(
                                  '$speedLimit',
                                  style: const TextStyle(
                                    color: Color(0xFF111827),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Sleek bottom throttle + instant fuel capsule
        Container(
          padding: const EdgeInsets.fromLTRB(18, 9, 18, 8),
          decoration: BoxDecoration(
            color: const Color(0xFF0D111A),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: _border, width: 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '节气门 ${throttle.round()}%  ·  瞬时油耗 ${fuelRate != null ? fuelRate.toStringAsFixed(1) : "0.0"} L/h',
                style: const TextStyle(
                  color: Color(0xFFD6DCE6),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 6),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: (throttle / 100.0).clamp(0.0, 1.0)),
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                builder: (context, frac, _) => ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 3.5,
                    width: 220,
                    child: Stack(
                      children: [
                        Container(color: const Color(0xFF1E2533)),
                        FractionallySizedBox(
                          widthFactor: frac,
                          child: Container(color: _crimson),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGForceCard() {
    return _GrCard(
      title: 'G-FORCE',
      child: Row(
        children: [
          Expanded(
            flex: 56,
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: RepaintBoundary(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: _longitudinalG),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    builder: (context, animG, _) => CustomPaint(
                      painter: _GrGForcePainter(animG),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 44,
            child: Text(
              '${_longitudinalG >= 0 ? "+" : ""}${_longitudinalG.toStringAsFixed(2)} G',
              style: const TextStyle(
                color: _ink,
                fontSize: 17,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVitalsCard(ObdTelemetry t) {
    final thirdLabel = t.cabinTemp != null ? '车内' : '进气';
    final thirdVal = t.cabinTemp != null
        ? '${t.cabinTemp!.round()}°C'
        : (t.intakeAirTemp != null ? '${t.intakeAirTemp!.round()}°C' : '--');

    return _GrCard(
      title: '车况温度',
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: _VitalCell(
                    label: '水温',
                    value: t.coolantTemp != null ? '${t.coolantTemp!.round()}°C' : '--',
                  ),
                ),
                Container(width: 1, color: _border),
                Expanded(
                  child: _VitalCell(
                    label: '12V',
                    value: t.aux12vVoltage != null
                        ? '${t.aux12vVoltage!.toStringAsFixed(1)}V'
                        : '--',
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: _border),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: _VitalCell(label: thirdLabel, value: thirdVal),
                ),
                Container(width: 1, color: _border),
                Expanded(
                  child: _VitalCell(
                    label: '车外',
                    value: t.ambientAirTemp != null
                        ? '${t.ambientAirTemp!.round()}°C'
                        : '--',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactMusicCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border, width: 1),
      ),
      child: ValueListenableBuilder(
        valueListenable: CarMusicQueueController().currentTrackNotifier,
        builder: (context, _, _) => StreamBuilder<bool>(
          stream: _player.player.playingStream,
          initialData: _player.player.playing,
          builder: (context, snap) {
            final playing = snap.data ?? false;
            final track = _player.currentTrack;
            final hasTrack = track.id.isNotEmpty && track.title != '无播放曲目';
            final songId = int.tryParse(
              RegExp(r'(\d+)').firstMatch(track.id)?.group(1) ?? '',
            );

            return Row(
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: YarisMusicArtwork(
                    key: ValueKey('dash-art-$songId-${track.coverUrl ?? ""}'),
                    size: 46,
                    borderRadius: 10,
                    songId: songId,
                    coverUrl: hasTrack ? track.coverUrl : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasTrack ? track.title : '暂无播放',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _MiniCtrlBtn(
                            icon: Icons.skip_previous_rounded,
                            onTap: _player.skipToPrevious,
                          ),
                          _MiniCtrlBtn(
                            icon: playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 22,
                            onTap: () => playing ? _player.pause() : _player.play(),
                          ),
                          _MiniCtrlBtn(
                            icon: Icons.skip_next_rounded,
                            onTap: _player.skipToNext,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _GrCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _GrCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF10141D),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF1E2533), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFF8C98AB),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 6),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _VitalCell extends StatelessWidget {
  final String label;
  final String value;

  const _VitalCell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF7A8699),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: Color(0xFFF5F7FA),
              fontSize: 18,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniCtrlBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final double size;

  const _MiniCtrlBtn({
    required this.icon,
    required this.onTap,
    this.size = 19,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(icon, color: const Color(0xFFE2E8F0), size: size),
      ),
    );
  }
}

class _BidirectionalPowerBar extends StatelessWidget {
  final double powerKw;

  const _BidirectionalPowerBar({required this.powerKw});

  @override
  Widget build(BuildContext context) {
    // Clamp to -25..+25 kW range
    final norm = (powerKw / 25.0).clamp(-1.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: norm),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (context, anim, _) => SizedBox(
        height: 12,
        child: LayoutBuilder(
          builder: (context, c) {
            final half = c.maxWidth / 2;
            final fillW = anim.abs() * half;
            return Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  height: 7,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A2232),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                if (anim < 0)
                  Positioned(
                    right: half,
                    width: fillW,
                    height: 7,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF00D48A),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  )
                else if (anim > 0)
                  Positioned(
                    left: half,
                    width: fillW,
                    height: 7,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF38BDF8),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                Container(
                  width: 2,
                  height: 12,
                  color: const Color(0xFFD6DCE6),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _GrSegmentedRingPainter extends CustomPainter {
  final double fraction;
  final Color activeColor;

  _GrSegmentedRingPainter({required this.fraction, required this.activeColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 7;
    const totalSegs = 36;
    const startAngle = -math.pi / 2;
    const step = (2 * math.pi) / totalSegs;
    final activeSegs = (fraction.clamp(0.0, 1.0) * totalSegs).round();

    for (var i = 0; i < totalSegs; i++) {
      final a = startAngle + i * step;
      final isOn = i < activeSegs;
      final p = Paint()
        ..color = isOn ? activeColor : const Color(0xFF232C3D)
        ..strokeWidth = isOn ? 6.0 : 5.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        a,
        step * 0.62,
        false,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GrSegmentedRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction || oldDelegate.activeColor != activeColor;
}

class _GrDualArcGaugePainter extends CustomPainter {
  final double speedKmh;
  final double rpm;
  final bool isEv;
  final bool isOverspeed;

  _GrDualArcGaugePainter({
    required this.speedKmh,
    required this.rpm,
    required this.isEv,
    required this.isOverspeed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 + 8);
    final outerR = math.min(size.width, size.height) / 2 - 14;
    final innerR = outerR - 22;

    const startAngle = 135 * math.pi / 180;
    const sweepTotal = 270 * math.pi / 180;

    // Subtle radial ambient glow
    final glowColor = isOverspeed
        ? const Color(0xFFE82738).withValues(alpha: 0.14)
        : (isEv
            ? const Color(0xFF00D48A).withValues(alpha: 0.08)
            : const Color(0xFFE82738).withValues(alpha: 0.07));
    canvas.drawCircle(
      center,
      outerR + 8,
      Paint()
        ..shader = RadialGradient(
          colors: [glowColor, Colors.transparent],
          stops: const [0.35, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: outerR + 8)),
    );

    // Outer track
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: outerR),
      startAngle,
      sweepTotal,
      false,
      Paint()
        ..color = const Color(0xFF1B2230)
        ..strokeWidth = 7
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    // Fine precision radial ticks inside outer arc
    const tickCount = 54;
    for (var i = 0; i <= tickCount; i++) {
      final frac = i / tickCount;
      final angle = startAngle + sweepTotal * frac;
      final isMajor = i % 9 == 0;
      final isRedZone = frac >= 0.65;
      final r1 = outerR - 8;
      final r2 = outerR - (isMajor ? 18 : 13);
      canvas.drawLine(
        Offset(center.dx + r1 * math.cos(angle), center.dy + r1 * math.sin(angle)),
        Offset(center.dx + r2 * math.cos(angle), center.dy + r2 * math.sin(angle)),
        Paint()
          ..color = isRedZone
              ? const Color(0xFFE82738).withValues(alpha: isMajor ? 0.85 : 0.45)
              : const Color(0xFF94A3B8).withValues(alpha: isMajor ? 0.75 : 0.28)
          ..strokeWidth = isMajor ? 1.8 : 1.0,
      );
    }

    // Active speed arc (white -> GR crimson gradient sweep)
    final speedFrac = (speedKmh / 180.0).clamp(0.0, 1.0);
    if (speedFrac > 0.005) {
      final rect = Rect.fromCircle(center: center, radius: outerR);
      final sweep = sweepTotal * speedFrac;
      // Soft glow pass
      canvas.drawArc(
        rect,
        startAngle,
        sweep,
        false,
        Paint()
          ..shader = const SweepGradient(
            startAngle: 0,
            endAngle: math.pi * 2,
            colors: [
              Color(0xFFF5F7FA),
              Color(0xFFF5F7FA),
              Color(0xFFE82738),
              Color(0xFFE82738),
            ],
            stops: [0.0, 0.35, 0.68, 1.0],
            transform: GradientRotation(startAngle),
          ).createShader(rect)
          ..strokeWidth = 11
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      // Crisp core arc
      canvas.drawArc(
        rect,
        startAngle,
        sweep,
        false,
        Paint()
          ..shader = const SweepGradient(
            startAngle: 0,
            endAngle: math.pi * 2,
            colors: [
              Color(0xFFF5F7FA),
              Color(0xFFF5F7FA),
              Color(0xFFE82738),
              Color(0xFFE82738),
            ],
            stops: [0.0, 0.35, 0.68, 1.0],
            transform: GradientRotation(startAngle),
          ).createShader(rect)
          ..strokeWidth = 6.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }

    // Inner thin RPM / EV arc
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: innerR),
      startAngle,
      sweepTotal,
      false,
      Paint()
        ..color = const Color(0xFF182030)
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke,
    );
    final rpmFrac = (rpm / 6000.0).clamp(0.0, 1.0);
    if (rpmFrac > 0.01) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: innerR),
        startAngle,
        sweepTotal * rpmFrac,
        false,
        Paint()
          ..color = const Color(0xFFE82738)
          ..strokeWidth = 3.2
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    } else if (isEv) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: innerR),
        startAngle,
        sweepTotal * 0.25,
        false,
        Paint()
          ..color = const Color(0xFF00D48A).withValues(alpha: 0.7)
          ..strokeWidth = 2.8
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GrDualArcGaugePainter oldDelegate) =>
      oldDelegate.speedKmh != speedKmh ||
      oldDelegate.rpm != rpm ||
      oldDelegate.isEv != isEv ||
      oldDelegate.isOverspeed != isOverspeed;
}

class _GrGForcePainter extends CustomPainter {
  final double longitudinalG;

  _GrGForcePainter(this.longitudinalG);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) / 2 - 4;

    final ringPaint = Paint()
      ..color = const Color(0xFF283244)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (final factor in [0.33, 0.66, 1.0]) {
      canvas.drawCircle(center, r * factor, ringPaint);
    }
    canvas.drawLine(
      Offset(center.dx - r, center.dy),
      Offset(center.dx + r, center.dy),
      ringPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - r),
      Offset(center.dx, center.dy + r),
      ringPaint,
    );

    final dy = (-longitudinalG.clamp(-1.0, 1.0)) * r * 0.85;
    final dot = Offset(center.dx, center.dy + dy);
    // Glow
    canvas.drawCircle(
      dot,
      11,
      Paint()
        ..color = const Color(0xFFE82738).withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    canvas.drawCircle(dot, 5.5, Paint()..color = const Color(0xFFE82738));
    canvas.drawCircle(dot, 2.8, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _GrGForcePainter oldDelegate) =>
      oldDelegate.longitudinalG != longitudinalG;
}
