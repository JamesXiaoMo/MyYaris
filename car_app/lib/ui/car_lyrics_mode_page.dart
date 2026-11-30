import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import '../services/built_in_player_service.dart';
import '../services/car_music_queue_controller.dart';
import '../services/car_music_sync_service.dart';
import '../services/music_cache_service.dart';
import '../services/storage_service.dart';
import 'yaris_car_theme.dart';

class LrcLine {
  final Duration time;
  final String text;
  final String? translation;

  const LrcLine({
    required this.time,
    required this.text,
    this.translation,
  });
}

/// Parses standard NetEase LRC (`[mm:ss.xx]text`) with optional bilingual `tlyric`.
List<LrcLine> parseSyncedLyrics(String rawLrc, {String? rawTlyric}) {
  final tsRegex = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');

  List<({Duration time, String text})> parseRaw(String src) {
    final result = <({Duration time, String text})>[];
    for (final rawLine in src.split('\n')) {
      final matches = tsRegex.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;
      final text = rawLine.replaceAll(tsRegex, '').trim();
      if (text.isEmpty) continue;
      for (final m in matches) {
        final mins = int.tryParse(m.group(1) ?? '0') ?? 0;
        final secs = int.tryParse(m.group(2) ?? '0') ?? 0;
        final fracRaw = m.group(3) ?? '0';
        int ms = 0;
        if (fracRaw.length == 1) {
          ms = (int.tryParse(fracRaw) ?? 0) * 100;
        } else if (fracRaw.length == 2) {
          ms = (int.tryParse(fracRaw) ?? 0) * 10;
        } else if (fracRaw.length >= 3) {
          ms = int.tryParse(fracRaw.substring(0, 3)) ?? 0;
        }
        result.add((
          time: Duration(minutes: mins, seconds: secs, milliseconds: ms),
          text: text,
        ));
      }
    }
    result.sort((a, b) => a.time.compareTo(b.time));
    return result;
  }

  final mainLines = parseRaw(rawLrc);
  if (mainLines.isEmpty) return const [];

  final transLines = (rawTlyric != null && rawTlyric.trim().isNotEmpty)
      ? parseRaw(rawTlyric)
      : const <({Duration time, String text})>[];

  return [
    for (final line in mainLines)
      LrcLine(
        time: line.time,
        text: line.text,
        translation: _matchTranslation(line.time, transLines),
      ),
  ];
}

String? _matchTranslation(
  Duration target,
  List<({Duration time, String text})> transLines,
) {
  if (transLines.isEmpty) return null;
  String? best;
  int bestDiff = 650; // match within ±650ms
  for (final t in transLines) {
    final diff = (t.time.inMilliseconds - target.inMilliseconds).abs();
    if (diff <= bestDiff) {
      bestDiff = diff;
      best = t.text;
    }
  }
  return best;
}

/// Full-screen pure-lyrics Karaoke / Sing Mode ("唱歌模式") mirroring CarDashboardModePage.
class CarLyricsModePage extends StatefulWidget {
  final IStorageService? storage;

  const CarLyricsModePage({super.key, this.storage});

  @override
  State<CarLyricsModePage> createState() => _CarLyricsModePageState();
}

class _CarLyricsModePageState extends State<CarLyricsModePage> {
  final BuiltInPlayerService _player = BuiltInPlayerService();
  final ScrollController _scrollController = ScrollController();

  int _loadedSongId = -1;
  bool _loading = false;
  bool _loadedFromCache = false;
  bool _showTranslation = true;
  double _fontScale = 1.0; // 0.85 | 1.0 | 1.18
  List<LrcLine> _lines = const [];
  List<GlobalKey> _lineKeys = const [];
  int _activeIndex = -1;
  bool _userDragging = false;
  Timer? _resumeAutoScrollTimer;
  StreamSubscription<Duration>? _posSub;

  @override
  void initState() {
    super.initState();
    _player.activeRemoteTrackNotifier.addListener(_onTrackChanged);
    CarMusicQueueController().currentTrackNotifier.addListener(_onTrackChanged);
    _posSub = _player.player.positionStream.listen(_onPositionUpdate);
    _onTrackChanged();
  }

  @override
  void dispose() {
    _resumeAutoScrollTimer?.cancel();
    _posSub?.cancel();
    _player.activeRemoteTrackNotifier.removeListener(_onTrackChanged);
    CarMusicQueueController().currentTrackNotifier.removeListener(_onTrackChanged);
    _scrollController.dispose();
    super.dispose();
  }

  int _currentSongId() {
    final qTrack = CarMusicQueueController().currentTrack;
    if (qTrack != null && qTrack.songId > 0) return qTrack.songId;
    final match = RegExp(r'(\d+)').firstMatch(_player.currentTrack.id);
    return match != null ? (int.tryParse(match.group(1)!) ?? 0) : 0;
  }

  void _onTrackChanged() {
    final sid = _currentSongId();
    if (sid == _loadedSongId) return;
    _loadedSongId = sid;
    unawaited(_loadLyricsForSong(sid));
  }

  Future<void> _loadLyricsForSong(int songId) async {
    if (!mounted) return;
    if (songId <= 0) {
      setState(() {
        _loading = false;
        _loadedFromCache = false;
        _lines = const [];
        _lineKeys = const [];
        _activeIndex = -1;
      });
      return;
    }

    // 1. Instant 0ms local SD-card cache lookup
    final cached = MusicCacheService().getCachedLyrics(songId);
    if (cached != null) {
      final parsed = parseSyncedLyrics(cached.lrc, rawTlyric: cached.tlyric);
      if (!mounted || songId != _loadedSongId) return;
      setState(() {
        _loading = false;
        _loadedFromCache = true;
        _lines = parsed;
        _lineKeys = List.generate(parsed.length, (_) => GlobalKey());
        _activeIndex = -1;
      });
      _syncActiveLine(_player.player.position, forceScroll: true);
      return;
    }

    // 2. Fetch from backend and cache onto SD card for future offline use
    setState(() {
      _loading = true;
      _loadedFromCache = false;
      _lines = const [];
      _lineKeys = const [];
      _activeIndex = -1;
    });

    final storage = widget.storage;
    final fetched = storage != null
        ? await MusicCacheService().fetchAndCacheLyrics(
            songId: songId,
            baseUrl: storage.backendUrl,
            token: storage.carToken,
            fallbackDns: storage.fallbackDns,
          )
        : null;
    if (!mounted || songId != _loadedSongId) return;

    final parsed = fetched != null
        ? parseSyncedLyrics(fetched.lrc, rawTlyric: fetched.tlyric)
        : const <LrcLine>[];
    setState(() {
      _loading = false;
      _loadedFromCache = false;
      _lines = parsed;
      _lineKeys = List.generate(parsed.length, (_) => GlobalKey());
      _activeIndex = -1;
    });
    _syncActiveLine(_player.player.position, forceScroll: true);
  }

  void _onPositionUpdate(Duration pos) {
    _syncActiveLine(pos, forceScroll: false);
  }

  void _syncActiveLine(Duration pos, {required bool forceScroll}) {
    if (_lines.isEmpty || !mounted) return;
    // Slight 200ms look-ahead makes singing along feel spot-on
    final targetMs = pos.inMilliseconds + 200;
    int idx = -1;
    for (int i = 0; i < _lines.length; i++) {
      if (_lines[i].time.inMilliseconds <= targetMs) {
        idx = i;
      } else {
        break;
      }
    }
    if (idx != _activeIndex || forceScroll) {
      if (idx != _activeIndex) {
        setState(() => _activeIndex = idx);
      }
      if (!_userDragging && idx >= 0 && idx < _lineKeys.length) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _userDragging) return;
          final ctx = _lineKeys[idx].currentContext;
          if (ctx != null) {
            Scrollable.ensureVisible(
              ctx,
              alignment: 0.42,
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeOutCubic,
            );
          }
        });
      }
    }
  }

  void _onUserScrollStart() {
    _userDragging = true;
    _resumeAutoScrollTimer?.cancel();
  }

  void _onUserScrollEnd() {
    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = Timer(const Duration(seconds: 4), () {
      _userDragging = false;
      _syncActiveLine(_player.player.position, forceScroll: true);
    });
  }

  String _formatDuration(Duration d) {
    final sec = d.inSeconds < 0 ? 0 : d.inSeconds;
    final m = (sec ~/ 60).toString();
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  bool get _hasAnyTranslation =>
      _lines.any((l) => l.translation != null && l.translation!.isNotEmpty);

  void _cycleFontScale() {
    setState(() {
      if (_fontScale < 0.95) {
        _fontScale = 1.0;
      } else if (_fontScale < 1.1) {
        _fontScale = 1.18;
      } else {
        _fontScale = 0.85;
      }
    });
  }

  Widget _buildBackdrop(int songId, String? coverUrl) {
    final File? localCover =
        songId > 0 ? MusicCacheService().getCachedCoverFile(songId) : null;
    String? netUrl = coverUrl?.trim();
    if (netUrl != null &&
        netUrl.startsWith('http://') &&
        netUrl.contains('music.126.net')) {
      netUrl = 'https://${netUrl.substring('http://'.length)}';
    }

    Widget? img;
    if (localCover != null) {
      img = Image.file(
        localCover,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    } else if (netUrl != null && netUrl.isNotEmpty) {
      img = Image.network(
        netUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF080B14)),
        if (img != null)
          Opacity(
            opacity: 0.34,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 42, sigmaY: 42),
              child: img,
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xFF080B14).withValues(alpha: 0.72),
                const Color(0xFF080B14).withValues(alpha: 0.48),
                const Color(0xFF080B14).withValues(alpha: 0.88),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080B14),
      body: ValueListenableBuilder(
        valueListenable: _player.activeRemoteTrackNotifier,
        builder: (context, _, _) {
          final track = _player.currentTrack;
          final songId = _currentSongId();
          final hasTrack = track.id.isNotEmpty && track.title != '无播放曲目';

          return Stack(
            fit: StackFit.expand,
            children: [
              ValueListenableBuilder<int>(
                valueListenable: MusicCacheService().coverCacheVersionNotifier,
                builder: (context, _, _) => _buildBackdrop(
                  songId,
                  hasTrack ? track.coverUrl : null,
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
                  child: Column(
                    children: [
                      // Compact top bar
                      Row(
                        children: [
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 360),
                            child: YarisMusicArtwork(
                              key: ValueKey('lyrics-art-$songId-${track.coverUrl ?? ""}'),
                              size: 46,
                              borderRadius: 12,
                              songId: songId,
                              coverUrl: hasTrack ? track.coverUrl : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  hasTrack ? track.title : '暂无播放曲目',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        hasTrack && track.artist.isNotEmpty
                                            ? track.artist
                                            : '唱歌模式 · 纯歌词显示',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.65),
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    if (_lines.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          _loadedFromCache ? '离线歌词' : '已缓存',
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.78),
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_hasAnyTranslation) ...[
                            _TopPillButton(
                              label: '译',
                              active: _showTranslation,
                              onTap: () =>
                                  setState(() => _showTranslation = !_showTranslation),
                            ),
                            const SizedBox(width: 8),
                          ],
                          _TopPillButton(
                            label: _fontScale > 1.1
                                ? '特大'
                                : (_fontScale < 0.95 ? '标准' : '大字'),
                            active: false,
                            onTap: _cycleFontScale,
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white.withValues(alpha: 0.88),
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.24),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close_fullscreen_rounded, size: 16),
                            label: const Text('退出唱歌'),
                          ),
                        ],
                      ),

                      // Pure lyrics centerpiece
                      Expanded(
                        child: _buildLyricsBody(hasTrack),
                      ),

                      // Minimal bottom transport bar
                      _buildBottomControls(),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLyricsBody(bool hasTrack) {
    if (!hasTrack) {
      return Center(
        child: Text(
          '播放一首歌，即可同步显示全屏歌词',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.55),
            fontSize: 22,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 30,
          height: 30,
          child: CircularProgressIndicator(
            strokeWidth: 2.6,
            color: Colors.white70,
          ),
        ),
      );
    }
    if (_lines.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.music_note_rounded,
              size: 46,
              color: Colors.white.withValues(alpha: 0.35),
            ),
            const SizedBox(height: 12),
            Text(
              '纯音乐或暂无同步歌词，请尽情欣赏',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.62),
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is ScrollStartNotification && n.dragDetails != null) {
          _onUserScrollStart();
        } else if (n is ScrollEndNotification) {
          _onUserScrollEnd();
        }
        return false;
      },
      child: ShaderMask(
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0.0, 0.14, 0.84, 1.0],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(vertical: 130, horizontal: 28),
          itemCount: _lines.length,
          itemBuilder: (context, index) {
            final line = _lines[index];
            final isActive = index == _activeIndex;
            final isNear = (_activeIndex >= 0 && (index - _activeIndex).abs() == 1);
            final mainSize = (isActive ? 34.0 : 21.0) * _fontScale;
            final transSize = (isActive ? 18.0 : 13.5) * _fontScale;

            return GestureDetector(
              key: _lineKeys[index],
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _userDragging = false;
                _player.seek(line.time);
              },
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: isActive ? 16 : 11),
                child: AnimatedScale(
                  scale: isActive ? 1.04 : 0.96,
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        style: TextStyle(
                          color: isActive
                              ? Colors.white
                              : Colors.white.withValues(alpha: isNear ? 0.48 : 0.28),
                          fontSize: mainSize,
                          fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                        height: 1.32,
                        shadows: isActive
                            ? [
                                Shadow(
                                  color: Colors.white.withValues(alpha: 0.32),
                                  blurRadius: 18,
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        line.text,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    if (_showTranslation &&
                        line.translation != null &&
                        line.translation!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 240),
                        style: TextStyle(
                          color: isActive
                              ? const Color(0xFFFFD6A5)
                              : Colors.white.withValues(alpha: isNear ? 0.34 : 0.18),
                          fontSize: transSize,
                          fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                          height: 1.28,
                        ),
                        child: Text(
                          line.translation!,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ],
                ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBottomControls() {
    return Row(
      children: [
        Expanded(
          child: StreamBuilder<Duration>(
            stream: _player.player.positionStream,
            builder: (context, posSnap) {
              final pos = posSnap.data ?? Duration.zero;
              final total = _player.effectiveDuration;
              final hasDur = total.inMilliseconds > 0;
              final maxMs = hasDur ? total.inMilliseconds.toDouble() : 1.0;
              final curMs =
                  hasDur ? pos.inMilliseconds.toDouble().clamp(0.0, maxMs) : 0.0;
              return Row(
                children: [
                  SizedBox(
                    width: 42,
                    child: Text(
                      _formatDuration(pos),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3.5,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                        activeTrackColor: Colors.white,
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.2),
                        thumbColor: Colors.white,
                        overlayColor: Colors.white.withValues(alpha: 0.18),
                      ),
                      child: Slider(
                        value: curMs,
                        min: 0.0,
                        max: maxMs,
                        onChanged: hasDur
                            ? (v) => _player.seek(Duration(milliseconds: v.toInt()))
                            : null,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 42,
                    child: Text(
                      hasDur ? _formatDuration(total) : '--:--',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.55),
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(width: 18),
        IconButton(
          onPressed: () => CarMusicSyncService().requestLocalCommand('prev'),
          icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 28),
        ),
        const SizedBox(width: 6),
        StreamBuilder<PlayerState>(
          stream: _player.player.playerStateStream,
          builder: (context, snap) {
            final playing = snap.data?.playing ?? false;
            return SizedBox(
              width: 46,
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  padding: EdgeInsets.zero,
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF080B14),
                ),
                onPressed: () => CarMusicSyncService()
                    .requestLocalCommand(playing ? 'pause' : 'resume'),
                child: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 26,
                ),
              ),
            );
          },
        ),
        const SizedBox(width: 6),
        IconButton(
          onPressed: () => CarMusicSyncService().requestLocalCommand('next'),
          icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 28),
        ),
      ],
    );
  }
}

class _TopPillButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _TopPillButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? Colors.white.withValues(alpha: 0.24)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active
                ? Colors.white.withValues(alpha: 0.6)
                : Colors.white.withValues(alpha: 0.2),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: active ? 1.0 : 0.78),
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
