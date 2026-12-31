import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'player_sheets.dart';

class QualityOption {
  final String label;
  final String url;
  const QualityOption({required this.label, required this.url});
}

class SubtitleOption {
  final String label;
  final String url;
  const SubtitleOption({required this.label, required this.url});
}

class LaunchData {
  final String title;
  final String streamUrl;
  final bool startInPortrait;
  final List<QualityOption> qualities;
  final List<SubtitleOption> subtitles;

  const LaunchData({
    required this.title,
    required this.streamUrl,
    this.startInPortrait = true,
    this.qualities = const [],
    this.subtitles = const [],
  });
}

class NativePlayerScreen extends StatefulWidget {
  final LaunchData launchData;

  const NativePlayerScreen({super.key, required this.launchData});

  @override
  State<NativePlayerScreen> createState() => _NativePlayerScreenState();
}

class _NativePlayerScreenState extends State<NativePlayerScreen> {
  static const MethodChannel _channel =
      MethodChannel('com.animelife.app/external');

  late final Player _player;
  late final VideoController _controller;

  bool _isFullscreen = false;
  bool _isLocked = false;
  bool _showControls = true;
  bool _isLongPressSpeed = false;
  double _normalRate = 1.0;
  double _activeRate = 1.0;

  double _brightness = 0.6;
  double _volume = 0.6;
  String? _hudText;
  Timer? _hudTimer;
  Timer? _controlsTimer;

  // Session-scoped Anime Enhance / mpv settings
  String _enhancePreset = 'Off';
  double _sharpness = 0.0;
  bool _deband = false;
  late String _currentUrl;
  String? _selectedSubtitle;

  double? _dragStartY;
  double? _dragStartValue;
  int _dragSide = 0; // -1 left (brightness), 1 right (volume)

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.launchData.streamUrl;
    _player = Player();
    _controller = VideoController(_player);

    _applyInitialOrientation();
    _initNativeChannelState();
    _openMedia(_currentUrl);
  }

  Future<void> _applyInitialOrientation() async {
    if (widget.launchData.startInPortrait) {
      _isFullscreen = false;
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } else {
      await _enterFullscreen();
    }
  }

  Future<void> _initNativeChannelState() async {
    try {
      final b = await _channel.invokeMethod<double>('getBrightness');
      final v = await _channel.invokeMethod<double>('getVolume');
      if (!mounted) return;
      setState(() {
        if (b != null) _brightness = b.clamp(0.05, 1.0);
        if (v != null) _volume = v.clamp(0.0, 1.0);
      });
    } catch (_) {}
  }

  Future<void> _openMedia(String url) async {
    await _player.open(Media(url), play: true);
    await _applyMpvEnhance();
  }

  Future<void> _applyMpvEnhance() async {
    final platform = _player.platform;
    if (platform == null) return;
    try {
      final dynamic native = platform;
      await native.setProperty(
        'deband',
        _deband ? 'yes' : 'no',
      );
      final sharpVal = switch (_enhancePreset) {
        'Crisp HD' => 0.45,
        'Vivid' => 0.30,
        'Sharpness' => (0.2 + _sharpness * 0.8).clamp(0.0, 1.0),
        _ => _sharpness.clamp(0.0, 1.0),
      };
      await native.setProperty('scale-sharpening', sharpVal.toStringAsFixed(2));
      if (_enhancePreset == 'Vivid') {
        await native.setProperty('saturation', '14');
      } else {
        await native.setProperty('saturation', '0');
      }
    } catch (_) {}
  }

  Future<void> _enterFullscreen() async {
    setState(() => _isFullscreen = true);
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    try {
      await _channel.invokeMethod('setKeepScreenOn', {'enabled': true});
    } catch (_) {}
    _scheduleHideControls();
  }

  Future<void> _exitFullscreen() async {
    setState(() {
      _isFullscreen = false;
      _isLocked = false;
      _showControls = true;
    });
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    try {
      await _channel.invokeMethod('resetBrightness');
      await _channel.invokeMethod('setKeepScreenOn', {'enabled': false});
    } catch (_) {}
  }

  void _showHud(String text) {
    _hudTimer?.cancel();
    setState(() => _hudText = text);
    _hudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _hudText = null);
    });
  }

  void _scheduleHideControls() {
    _controlsTimer?.cancel();
    _controlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && !_isLocked) {
        setState(() => _showControls = false);
      }
    });
  }

  Future<void> _seekBy(int seconds) async {
    final pos = _player.state.position;
    final target = pos + Duration(seconds: seconds);
    await _player.seek(target < Duration.zero ? Duration.zero : target);
    _showHud(seconds > 0 ? '+${seconds}s' : '${seconds}s');
  }

  Future<void> _setBrightness(double value) async {
    final clamped = value.clamp(0.05, 1.0);
    setState(() => _brightness = clamped);
    _showHud('Brightness ${(clamped * 100).round()}%');
    try {
      await _channel.invokeMethod('setBrightness', {'value': clamped});
    } catch (_) {}
  }

  Future<void> _setVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    setState(() => _volume = clamped);
    _showHud('Volume ${(clamped * 100).round()}%');
    try {
      await _channel.invokeMethod('setVolume', {'value': clamped});
    } catch (_) {}
  }

  void _onHorizontalDragStart(DragStartDetails d) {
    if (!_isFullscreen || _isLocked) return;
    final width = MediaQuery.of(context).size.width;
    _dragSide = d.globalPosition.dx < width * 0.5 ? -1 : 1;
    _dragStartY = d.globalPosition.dy;
    _dragStartValue = _dragSide == -1 ? _brightness : _volume;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails d) {
    if (!_isFullscreen || _isLocked || _dragStartY == null || _dragStartValue == null) {
      return;
    }
    final deltaY = (_dragStartY! - d.globalPosition.dy) / 180.0;
    if (_dragSide == -1) {
      _setBrightness(_dragStartValue! + deltaY);
    } else {
      _setVolume(_dragStartValue! + deltaY);
    }
  }

  void _onHorizontalDragEnd(DragEndDetails _) {
    _dragStartY = null;
    _dragStartValue = null;
    _dragSide = 0;
  }

  Future<void> _startLongPressSpeed() async {
    if (!_isFullscreen || _isLocked) return;
    _normalRate = _player.state.rate;
    _isLongPressSpeed = true;
    _activeRate = 2.0;
    await _player.setRate(_activeRate);
    _showHud('2.0x Speed');
  }

  Future<void> _stopLongPressSpeed() async {
    if (!_isLongPressSpeed) return;
    _isLongPressSpeed = false;
    _activeRate = _normalRate;
    await _player.setRate(_normalRate);
    _showHud('${_normalRate}x');
  }

  Future<void> _openSettingsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF141418),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Player & Anime Enhance',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: ['Off', 'Crisp HD', 'Vivid', 'Sharpness'].map((preset) {
                      final selected = _enhancePreset == preset;
                      return ChoiceChip(
                        label: Text(preset),
                        selected: selected,
                        onSelected: (_) async {
                          setState(() => _enhancePreset = preset);
                          setSheetState(() {});
                          await _applyMpvEnhance();
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    value: _deband,
                    title: const Text('Deband (mpv)', style: TextStyle(color: Colors.white)),
                    onChanged: (val) async {
                      setState(() => _deband = val);
                      setSheetState(() {});
                      await _applyMpvEnhance();
                    },
                  ),
                  Row(
                    children: [
                      const Text('Sharpness', style: TextStyle(color: Colors.white70)),
                      Expanded(
                        child: Slider(
                          value: _sharpness,
                          onChanged: (val) async {
                            setState(() => _sharpness = val);
                            setSheetState(() {});
                            await _applyMpvEnhance();
                          },
                        ),
                      ),
                    ],
                  ),
                  if (widget.launchData.qualities.isNotEmpty)
                    ListTile(
                      title: const Text('Quality', style: TextStyle(color: Colors.white)),
                      subtitle: Text(_currentUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () {
                        Navigator.pop(ctx);
                        showQualitySheet(
                          context,
                          widget.launchData.qualities,
                          (q) => _openMedia(q.url),
                        );
                      },
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    _controlsTimer?.cancel();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
      DeviceOrientation.portraitDown,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _channel.invokeMethod('resetBrightness').catchError((_) {});
    _channel.invokeMethod('setKeepScreenOn', {'enabled': false}).catchError((_) {});
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isFullscreen && !_isLocked,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isLocked) {
          setState(() => _isLocked = false);
        } else if (_isFullscreen) {
          _exitFullscreen();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: _isFullscreen
            ? null
            : AppBar(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                title: Text(
                  widget.launchData.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.tune),
                    onPressed: _openSettingsSheet,
                  ),
                  IconButton(
                    icon: const Icon(Icons.fullscreen),
                    onPressed: _enterFullscreen,
                  ),
                ],
              ),
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_isLocked) {
              _showHud('Locked — tap lock icon to unlock');
              return;
            }
            setState(() => _showControls = !_showControls);
            if (_showControls && _isFullscreen) _scheduleHideControls();
          },
          onDoubleTapDown: (details) {
            if (!_isFullscreen || _isLocked) return;
            final width = MediaQuery.of(context).size.width;
            if (details.globalPosition.dx < width * 0.4) {
              _seekBy(-10);
            } else if (details.globalPosition.dx > width * 0.6) {
              _seekBy(10);
            }
          },
          onLongPressStart: (_) => _startLongPressSpeed(),
          onLongPressEnd: (_) => _stopLongPressSpeed(),
          onVerticalDragStart: _onHorizontalDragStart,
          onVerticalDragUpdate: _onHorizontalDragUpdate,
          onVerticalDragEnd: _onHorizontalDragEnd,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Center(
                child: AspectRatio(
                  aspectRatio: _isFullscreen ? 16 / 9 : 16 / 9,
                  child: Video(controller: _controller),
                ),
              ),
              if (_hudText != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _hudText!,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
              if (_isFullscreen)
                Positioned(
                  top: 16,
                  right: 16,
                  child: Row(
                    children: [
                      if (!_isLocked)
                        IconButton(
                          icon: const Icon(Icons.tune, color: Colors.white),
                          onPressed: _openSettingsSheet,
                        ),
                      IconButton(
                        icon: Icon(
                          _isLocked ? Icons.lock : Icons.lock_open,
                          color: Colors.white,
                        ),
                        onPressed: () {
                          setState(() {
                            _isLocked = !_isLocked;
                            _showControls = !_isLocked;
                          });
                        },
                      ),
                      if (!_isLocked)
                        IconButton(
                          icon: const Icon(Icons.fullscreen_exit, color: Colors.white),
                          onPressed: _exitFullscreen,
                        ),
                    ],
                  ),
                ),
              if (_showControls && !_isLocked)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: StreamBuilder<bool>(
                    stream: _player.stream.playing,
                    initialData: _player.state.playing,
                    builder: (context, snap) {
                      final playing = snap.data ?? false;
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.replay_10, color: Colors.white),
                            onPressed: () => _seekBy(-10),
                          ),
                          IconButton(
                            iconSize: 40,
                            icon: Icon(
                              playing ? Icons.pause_circle : Icons.play_circle,
                              color: Colors.white,
                            ),
                            onPressed: () => _player.playOrPause(),
                          ),
                          IconButton(
                            icon: const Icon(Icons.forward_10, color: Colors.white),
                            onPressed: () => _seekBy(10),
                          ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
