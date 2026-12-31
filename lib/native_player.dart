import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class QualityOption {
  final String label, url;
  const QualityOption(this.label, this.url);
}

class SubtitleOption {
  final String label, url;
  final String? lang;
  const SubtitleOption(this.label, this.url, this.lang);
}

class LaunchData {
  final String url, title;
  final String? episodeId;
  final List<QualityOption> qualities;
  final List<SubtitleOption> subtitles;
  final int startSeconds;
  final Map<String, String> headers;
  const LaunchData({
    required this.url,
    required this.title,
    this.episodeId,
    this.qualities = const [],
    this.subtitles = const [],
    this.startSeconds = 0,
    this.headers = const {},
  });
}

class NativePlayerHandle {
  Future<void> Function()? exitFullscreen;
  VoidCallback? close;
  VoidCallback? flashUnlock;
  bool isLocked = false;
}

class NativePlayerScreen extends StatefulWidget {
  final LaunchData data;
  final bool inline;
  final NativePlayerHandle? handle;
  final ValueChanged<bool>? onFullscreenChanged;
  final ValueChanged<Map<String, dynamic>>? onClose;

  const NativePlayerScreen({
    super.key,
    required this.data,
    this.inline = false,
    this.handle,
    this.onFullscreenChanged,
    this.onClose,
  });

  @override
  State<NativePlayerScreen> createState() => _NativePlayerScreenState();
}

class _NativePlayerScreenState extends State<NativePlayerScreen> {
  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  static const _holdSpeeds = [1.5, 2.0, 2.5];
  static const _decLabels = {'auto-safe': 'HW+', 'mediacodec': 'HW', 'no': 'SW'};
  static const _ch = MethodChannel('com.animelife.app/external');
  static const _accent = Color(0xFFFF8A2B);
  static const _accentTint = Color(0x59FF8A2B);
  static const _sheetBg = Color(0xFF16161F);

  late final Player _player;
  late final VideoController _vc;
  StreamSubscription<bool>? _sPlay, _sBufing;
  StreamSubscription<Duration>? _sPos, _sDur, _sBuf;
  StreamSubscription<double>? _sRate;
  StreamSubscription<String>? _sErr;
  StreamSubscription<PlayerLog>? _sLog;
  StreamSubscription<Tracks>? _sTrks;
  StreamSubscription<Track>? _sTrk;
  Timer? _hide, _hudTimer, _unlockTimer;
  late String _url;
  Duration? _pendingSeek;
  bool _closing = false, _playing = true, _buffering = true, _drag = false, _ctrl = true, _autoSwTried = false;
  bool _isFullscreen = false, _isLocked = false, _showUnlock = false, _holdingSpeed = false;
  String _decMode = 'auto-safe';
  double _dragMs = 0, _rate = 1.0, _preHoldRate = 1.0, _holdSpeed = 2.0;
  Duration _pos = Duration.zero, _dur = Duration.zero, _buf = Duration.zero, _errPos = Duration.zero;
  String? _err, _extSubUrl;
  final List<String> _logs = [];
  BoxFit _fit = BoxFit.contain;
  List<AudioTrack> _aTracks = const [];
  List<SubtitleTrack> _subTracks = const [];
  AudioTrack? _aCur;
  SubtitleTrack? _subCur;

  double _brightness = 0.6, _volume = 0.6, _lastSentVol = -1.0;
  int _dragSide = 0;
  double? _dragStartY, _dragStartVal, _doubleTapX;
  IconData? _hudIcon;
  String? _hudText;
  double? _hudProgress;

  // Session-scoped Anime Enhance (mpv properties)
  String _enhancePreset = 'Off';
  bool _deband = false;
  double _sharpen = 0.0, _contrast = 0.0, _saturation = 0.0, _gamma = 0.0;

  void _bindHandle(NativePlayerHandle? h) {
    if (h == null) return;
    h.exitFullscreen = _exitFullscreen;
    h.close = _close;
    h.flashUnlock = _flashUnlock;
    h.isLocked = _isLocked;
  }

  void _unbindHandle(NativePlayerHandle? h) {
    if (h == null) return;
    h.exitFullscreen = null;
    h.close = null;
    h.flashUnlock = null;
    h.isLocked = false;
  }

  @override
  void initState() {
    super.initState();
    _bindHandle(widget.handle);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _setKeepScreenOn(true);
    _syncDeviceLevels();
    _url = widget.data.url;
    _player = Player(configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn));
    _vc = VideoController(_player);
    _sPlay = _player.stream.playing.listen((v) {
      if (!mounted) return;
      setState(() => _playing = v);
      if (v) {
        _armHide();
      } else {
        _hide?.cancel();
      }
    });
    _sPos = _player.stream.position.listen((v) {
      if (!mounted || _drag) return;
      bool clear = false;
      if (_err != null && _playing) {
        if (v < _errPos) {
          _errPos = v;
        } else if ((v - _errPos).inMilliseconds >= 1000) {
          clear = true;
        }
      }
      setState(() {
        _pos = v;
        if (clear) _err = null;
      });
      if (clear) _armHide();
    });
    _sDur = _player.stream.duration.listen((v) {
      if (!mounted) return;
      setState(() => _dur = v);
      if (v > Duration.zero && _pendingSeek != null) {
        final t = _pendingSeek!;
        _pendingSeek = null;
        if (t < v) _player.seek(t);
      }
    });
    _sBuf = _player.stream.buffer.listen((v) { if (mounted) setState(() => _buf = v); });
    _sBufing = _player.stream.buffering.listen((v) { if (mounted) setState(() => _buffering = v); });
    _sRate = _player.stream.rate.listen((v) { if (mounted && !_holdingSpeed) setState(() => _rate = v); });
    _sLog = _player.stream.log.listen((l) {
      final lv = l.level.toLowerCase();
      if (lv != 'error' && lv != 'fatal' && lv != 'warn') return;
      final msg = '[${l.prefix}] ${l.text.trim()}';
      final cut = msg.length > 120 ? msg.substring(0, 120) : msg;
      if (_logs.isNotEmpty && _logs.last == cut) return;
      _logs.add(cut);
      if (_logs.length > 3) _logs.removeAt(0);
      if (mounted && _err != null) setState(() {});
    });
    _sErr = _player.stream.error.listen((m) {
      if (!mounted) return;
      if (m.toLowerCase().contains('codec') && _decMode != 'no' && !_autoSwTried) {
        _autoSwTried = true;
        _setDec('no', startAt: _pos > const Duration(seconds: 2) ? _pos : _pendingSeek);
        return;
      }
      setState(() {
        _err = m;
        _errPos = _pos;
        _buffering = false;
        _ctrl = true;
      });
    });
    _sTrks = _player.stream.tracks.listen((t) {
      if (!mounted) return;
      setState(() {
        _aTracks = t.audio.where((a) => a.id != 'auto' && a.id != 'no').toList();
        _subTracks = t.subtitle.where((s) => s.id != 'auto' && s.id != 'no').toList();
      });
    });
    _sTrk = _player.stream.track.listen((t) {
      if (mounted) {
        setState(() {
          _aCur = t.audio;
          _subCur = t.subtitle;
        });
      }
    });
    _open(_url, startAt: widget.data.startSeconds > 0 ? Duration(seconds: widget.data.startSeconds) : null, isInit: true);
    _armHide();
  }

  @override
  void didUpdateWidget(covariant NativePlayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.handle != widget.handle) {
      _unbindHandle(oldWidget.handle);
      _bindHandle(widget.handle);
    }
    if (widget.data.url != oldWidget.data.url || widget.data.episodeId != oldWidget.data.episodeId) {
      _closing = false;
      _open(
        widget.data.url,
        startAt: widget.data.startSeconds > 0 ? Duration(seconds: widget.data.startSeconds) : null,
      );
      _armHide();
    }
  }

  @override
  void dispose() {
    _unbindHandle(widget.handle);
    _hide?.cancel();
    _hudTimer?.cancel();
    _unlockTimer?.cancel();
    _sPlay?.cancel();
    _sBufing?.cancel();
    _sPos?.cancel();
    _sDur?.cancel();
    _sBuf?.cancel();
    _sRate?.cancel();
    _sErr?.cancel();
    _sLog?.cancel();
    _sTrks?.cancel();
    _sTrk?.cancel();
    _player.dispose();
    _resetBrightness();
    _setKeepScreenOn(false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  Future<void> _setKeepScreenOn(bool enabled) async {
    try { await _ch.invokeMethod('setKeepScreenOn', {'enabled': enabled}); } catch (_) {}
  }

  Future<void> _resetBrightness() async {
    try { await _ch.invokeMethod('resetBrightness'); } catch (_) {}
  }

  Future<void> _syncDeviceLevels() async {
    try {
      final b = await _ch.invokeMethod<num>('getBrightness');
      if (b != null && mounted) _brightness = b.toDouble().clamp(0.01, 1.0);
    } catch (_) {}
    try {
      final v = await _ch.invokeMethod<num>('getVolume');
      if (v != null && mounted) {
        _volume = v.toDouble().clamp(0.0, 1.0);
        _lastSentVol = _volume;
      }
    } catch (_) {}
  }

  bool _enhanceActive() =>
      _enhancePreset != 'Off' || _deband || _sharpen > 0.01 || _contrast.abs() >= 1 || _saturation.abs() >= 1 || _gamma.abs() >= 1;

  Future<void> _applyEnhanceTo(NativePlayer p) async {
    try { await p.setProperty('deband', _deband ? 'yes' : 'no'); } catch (_) {}
    if (_deband) {
      try { await p.setProperty('deband-iterations', '2'); } catch (_) {}
    }
    try { await p.setProperty('contrast', _contrast.round().toString()); } catch (_) {}
    try { await p.setProperty('saturation', _saturation.round().toString()); } catch (_) {}
    try { await p.setProperty('gamma', _gamma.round().toString()); } catch (_) {}
    try { await p.setProperty('sharpen', _sharpen.toStringAsFixed(2)); } catch (_) {}
  }

  Future<void> _applyEnhance() async {
    final p = _player.platform;
    if (p is NativePlayer) await _applyEnhanceTo(p);
  }

  Future<void> _applyPreset(String preset) async {
    setState(() {
      _enhancePreset = preset;
      switch (preset) {
        case 'Anime Crisp':
          _deband = true;
          _sharpen = 0.35;
          _contrast = 6;
          _saturation = 8;
          _gamma = 2;
          break;
        case 'Vivid':
          _deband = true;
          _sharpen = 0.20;
          _contrast = 10;
          _saturation = 20;
          _gamma = 4;
          break;
        case 'Soft Night':
          _deband = true;
          _sharpen = 0.0;
          _contrast = -4;
          _saturation = -4;
          _gamma = -6;
          break;
        default:
          _deband = false;
          _sharpen = 0.0;
          _contrast = 0;
          _saturation = 0;
          _gamma = 0;
      }
    });
    await _applyEnhance();
  }

  Future<void> _enterFullscreen() async {
    if (_isFullscreen) return;
    setState(() {
      _isFullscreen = true;
      _ctrl = true;
    });
    widget.onFullscreenChanged?.call(true);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _syncDeviceLevels();
    _armHide();
  }

  Future<void> _exitFullscreen() async {
    if (!_isFullscreen) return;
    _unlockTimer?.cancel();
    setState(() {
      _isFullscreen = false;
      _isLocked = false;
      _showUnlock = false;
      _ctrl = true;
    });
    widget.handle?.isLocked = false;
    widget.onFullscreenChanged?.call(false);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _resetBrightness();
    _armHide();
  }

  void _lockScreen() {
    _hide?.cancel();
    if (_holdingSpeed) _endLongPressSpeed();
    setState(() {
      _isLocked = true;
      _ctrl = false;
      _showUnlock = true;
    });
    widget.handle?.isLocked = true;
    _armUnlockHide();
  }

  void _unlockScreen() {
    _unlockTimer?.cancel();
    setState(() {
      _isLocked = false;
      _showUnlock = false;
      _ctrl = true;
    });
    widget.handle?.isLocked = false;
    _armHide();
  }

  void _flashUnlock() {
    setState(() => _showUnlock = !_showUnlock);
    if (_showUnlock) {
      _armUnlockHide();
    } else {
      _unlockTimer?.cancel();
    }
  }

  void _armUnlockHide() {
    _unlockTimer?.cancel();
    _unlockTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _isLocked) setState(() => _showUnlock = false);
    });
  }

  void _showHud(
    IconData icon,
    String text, {
    double? progress,
    Duration hold = const Duration(milliseconds: 900),
  }) {
    _hudTimer?.cancel();
    setState(() {
      _hudIcon = icon;
      _hudText = text;
      _hudProgress = progress;
    });
    _hudTimer = Timer(hold, () {
      if (mounted) {
        setState(() {
          _hudIcon = null;
          _hudText = null;
          _hudProgress = null;
        });
      }
    });
  }
  Future<void> _setDec(String mode, {Duration? startAt}) async {
    if (!mounted) return;
    setState(() {
      _decMode = mode;
      _err = null;
      _buffering = true;
    });
    await _open(_url, startAt: startAt ?? _pos, keepLog: true);
  }

  Future<void> _open(String url, {Duration? startAt, bool keepLog = false, bool isInit = false}) async {
    if (url != _url) _autoSwTried = false;
    void applyState() {
      _url = url;
      _err = null;
      _buffering = true;
      _extSubUrl = null;
      _pos = Duration.zero;
      _dur = Duration.zero;
      _buf = Duration.zero;
      _errPos = Duration.zero;
      _aTracks = const [];
      _subTracks = const [];
      if (!keepLog) _logs.clear();
    }
    if (isInit) {
      applyState();
    } else {
      setState(applyState);
    }
    _pendingSeek = (startAt != null && startAt > const Duration(seconds: 2)) ? startAt : null;
    final p = _player.platform;
    if (p is NativePlayer) {
      try { await p.setProperty('hwdec', _decMode); } catch (_) {}
      try { await p.setProperty('stream-lavf-o', 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5'); } catch (_) {}
      if (_enhanceActive()) await _applyEnhanceTo(p);
    }
    if (!mounted) return;
    await _player.open(Media(url, httpHeaders: widget.data.headers.isEmpty ? null : widget.data.headers));
  }

  void _armHide() {
    _hide?.cancel();
    if (!_playing || _drag || _err != null || _isLocked) return;
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && _playing && !_drag && _err == null && !_isLocked) {
        setState(() => _ctrl = false);
      }
    });
  }

  void _seekRel(int sec) {
    if (_dur <= Duration.zero) return;
    final t = Duration(milliseconds: (_pos.inMilliseconds + sec * 1000).clamp(0, _dur.inMilliseconds).toInt());
    setState(() {
      _err = null;
      _errPos = t;
    });
    _player.seek(t);
    _armHide();
  }

  void _onDoubleTap(double boxW) {
    if (_isLocked || _doubleTapX == null) return;
    if (_doubleTapX! < boxW * 0.36) {
      _seekRel(-10);
      _showHud(Icons.replay_10, '-10s');
    } else if (_doubleTapX! > boxW * 0.64) {
      _seekRel(10);
      _showHud(Icons.forward_10, '+10s');
    } else {
      final willPlay = !_playing;
      _player.playOrPause();
      _showHud(willPlay ? Icons.play_arrow : Icons.pause, willPlay ? 'Playing' : 'Paused');
      _armHide();
    }
    _doubleTapX = null;
  }

  void _startLongPressSpeed() {
    if (_isLocked || !_playing || _holdingSpeed) return;
    _preHoldRate = _rate;
    _holdingSpeed = true;
    _player.setRate(_holdSpeed);
    setState(() {});
  }

  void _endLongPressSpeed() {
    if (!_holdingSpeed) return;
    _holdingSpeed = false;
    _player.setRate(_preHoldRate);
    if (mounted) setState(() {});
  }

  void _onVerticalDragStart(DragStartDetails d, double boxW, double boxH) {
    if (!_isFullscreen || _isLocked) return;
    if (d.localPosition.dy < 28 || d.localPosition.dy > boxH - 28) return;
    _dragSide = d.localPosition.dx < boxW * 0.5 ? -1 : 1;
    _dragStartY = d.localPosition.dy;
    _dragStartVal = _dragSide == -1 ? _brightness : _volume;
  }

  void _onVerticalDragUpdate(DragUpdateDetails d, double boxH) {
    if (!_isFullscreen || _isLocked || _dragSide == 0 || _dragStartY == null || _dragStartVal == null) return;
    final delta = (_dragStartY! - d.localPosition.dy) / (boxH * 0.55);
    if (_dragSide == -1) {
      final v = (_dragStartVal! + delta).clamp(0.01, 1.0).toDouble();
      _brightness = v;
      _showHud(Icons.brightness_6, '${(v * 100).round()}%', progress: v, hold: const Duration(milliseconds: 700));
      _ch.invokeMethod('setBrightness', {'value': v}).catchError((_) {});
    } else {
      final v = (_dragStartVal! + delta).clamp(0.0, 1.0).toDouble();
      _volume = v;
      _showHud(v <= 0.01 ? Icons.volume_off : Icons.volume_up, '${(v * 100).round()}%', progress: v, hold: const Duration(milliseconds: 700));
      if ((v - _lastSentVol).abs() >= 0.02 || v == 0.0 || v == 1.0) {
        _lastSentVol = v;
        _ch.invokeMethod('setVolume', {'value': v}).catchError((_) {});
      }
    }
  }

  void _resetDrag() {
    _dragSide = 0;
    _dragStartY = null;
    _dragStartVal = null;
  }

  void _cycleFit() {
    setState(() => _fit = _fit == BoxFit.contain ? BoxFit.cover : (_fit == BoxFit.cover ? BoxFit.fill : BoxFit.contain));
    _armHide();
  }

  String _fitLbl() => _fit == BoxFit.cover ? 'Crop' : (_fit == BoxFit.fill ? 'Stretch' : 'Fit');
  String _decLbl() => _decLabels[_decMode] ?? 'HW+';

  String? _qLbl() {
    for (final q in widget.data.qualities) {
      if (q.url == _url) return q.label;
    }
    return null;
  }

  String _fmt(Duration d) {
    final t = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = t ~/ 3600, m = (t % 3600) ~/ 60, s = t % 60;
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}' : '$m:${s.toString().padLeft(2, '0')}';
  }

  String _spd(double r) => '${r == r.roundToDouble() ? r.toInt() : r}x';

  String _trk(String? t, String? l, String fb) {
    final p = [t, l].where((e) => e != null && e.trim().isNotEmpty).map((e) => e!.trim()).toList();
    return p.isEmpty ? fb : p.join(' - ');
  }

  void _close() {
    if (!mounted || _closing) return;
    _closing = true;
    _resetBrightness();
    _setKeepScreenOn(false);
    final res = <String, dynamic>{
      'id': widget.data.episodeId,
      'url': _url,
      'position': _player.state.position.inSeconds,
      'duration': _player.state.duration.inSeconds,
    };
    if (widget.inline && widget.onClose != null) {
      widget.onClose!(res);
    } else {
      Navigator.pop(context, res);
    }
  }

  Future<void> _sheet(String title, List<Widget> items) async {
    _hide?.cancel();
    await showModalBottomSheet(
      context: context,
      backgroundColor: _sheetBg,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),
            const Divider(height: 1),
            Flexible(child: ListView(shrinkWrap: true, children: items)),
          ]),
        ),
      ),
    );
    _armHide();
  }

  void _decSheet() => _sheet('Decoder', [
    for (final e in [
      ['auto-safe', 'HW+', 'Recommended hardware decoder'],
      ['mediacodec', 'HW', 'Direct Android hardware decoder'],
      ['no', 'SW', 'Software decoder (fixes codec errors)'],
    ])
      ListTile(
        title: Text(e[1]),
        subtitle: Text(e[2]),
        trailing: _decMode == e[0] ? const Icon(Icons.check, color: _accent) : null,
        onTap: () {
          Navigator.pop(context);
          if (_decMode != e[0]) _setDec(e[0]);
        },
      ),
  ]);

  void _audioSheet() => _sheet(
    'Audio Track',
    _aTracks.isEmpty
        ? [const ListTile(title: Text('Extra audio tracks levu'))]
        : _aTracks.map((t) => ListTile(
              title: Text(_trk(t.title, t.language, 'Audio ${t.id}')),
              trailing: _aCur?.id == t.id ? const Icon(Icons.check, color: _accent) : null,
              onTap: () {
                _player.setAudioTrack(t);
                Navigator.pop(context);
              },
            )).toList(),
  );

  void _subSheet() {
    final off = _extSubUrl == null && (_subCur == null || _subCur?.id == 'no');
    _sheet('Subtitles', [
      ListTile(
        title: const Text('Off'),
        trailing: off ? const Icon(Icons.check, color: _accent) : null,
        onTap: () {
          setState(() => _extSubUrl = null);
          _player.setSubtitleTrack(SubtitleTrack.no());
          Navigator.pop(context);
        },
      ),
      ..._subTracks.map((t) => ListTile(
        title: Text(_trk(t.title, t.language, 'Sub ${t.id}')),
        trailing: (_extSubUrl == null && _subCur?.id == t.id) ? const Icon(Icons.check, color: _accent) : null,
        onTap: () {
          setState(() => _extSubUrl = null);
          _player.setSubtitleTrack(t);
          Navigator.pop(context);
        },
      )),
      ...widget.data.subtitles.map((s) => ListTile(
        title: Text(s.label),
        subtitle: s.lang != null ? Text(s.lang!.toUpperCase()) : null,
        trailing: _extSubUrl == s.url ? const Icon(Icons.check, color: _accent) : null,
        onTap: () {
          setState(() => _extSubUrl = s.url);
          _player.setSubtitleTrack(SubtitleTrack.uri(s.url, title: s.label, language: s.lang));
          Navigator.pop(context);
        },
      )),
    ]);
  }

  void _qualSheet() => _sheet(
    'Quality',
    widget.data.qualities.map((q) {
      final sel = q.url == _url;
      return ListTile(
        title: Text(q.label),
        trailing: sel ? const Icon(Icons.check, color: _accent) : null,
        onTap: () {
          Navigator.pop(context);
          if (!sel) _open(q.url, startAt: _pos);
        },
      );
    }).toList(),
  );

  void _spdSheet() => _sheet('Playback Speed', [
    ..._speeds.map((s) => ListTile(
      title: Text(_spd(s)),
      trailing: (_rate - s).abs() < 0.01 ? const Icon(Icons.check, color: _accent) : null,
      onTap: () {
        _player.setRate(s);
        setState(() => _rate = s);
        Navigator.pop(context);
      },
    )),
    const Divider(height: 1),
    const Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          'Hold-to-Speed (Long Press)',
          style: TextStyle(fontSize: 12, color: Colors.white60),
        ),
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Wrap(
        spacing: 8,
        children: _holdSpeeds.map((hs) => ChoiceChip(
          label: Text(_spd(hs)),
          selected: (_holdSpeed - hs).abs() < 0.01,
          selectedColor: _accentTint,
          onSelected: (_) {
            setState(() => _holdSpeed = hs);
            Navigator.pop(context);
          },
        )).toList(),
      ),
    ),
  ]);

  Future<void> _enhanceSheet() async {
    _hide?.cancel();
    await showModalBottomSheet(
      context: context,
      backgroundColor: _sheetBg,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Anime Enhance (mpv)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      TextButton(
                        onPressed: () async {
                          await _applyPreset('Off');
                          setS(() {});
                        },
                        child: const Text('Reset', style: TextStyle(color: _accent)),
                      ),
                    ],
                  ),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: ['Off', 'Anime Crisp', 'Vivid', 'Soft Night'].map((p) => ChoiceChip(
                      label: Text(p),
                      selected: _enhancePreset == p,
                      selectedColor: _accentTint,
                      onSelected: (_) async {
                        await _applyPreset(p);
                        setS(() {});
                      },
                    )).toList(),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _deband,
                    activeTrackColor: _accent,
                    title: const Text('Deband (reduce color banding)'),
                    onChanged: (v) async {
                      setState(() {
                        _deband = v;
                        _enhancePreset = 'Custom';
                      });
                      setS(() {});
                      await _applyEnhance();
                    },
                  ),
                  _eSlider('Sharpness', _sharpen, 0, 1, _sharpen.toStringAsFixed(2), (v) async {
                    setState(() {
                      _sharpen = v;
                      _enhancePreset = 'Custom';
                    });
                    setS(() {});
                    await _applyEnhance();
                  }),
                  _eSlider('Contrast', _contrast, -25, 25, _contrast.round().toString(), (v) async {
                    setState(() {
                      _contrast = v;
                      _enhancePreset = 'Custom';
                    });
                    setS(() {});
                    await _applyEnhance();
                  }),
                  _eSlider('Saturation', _saturation, -25, 35, _saturation.round().toString(), (v) async {
                    setState(() {
                      _saturation = v;
                      _enhancePreset = 'Custom';
                    });
                    setS(() {});
                    await _applyEnhance();
                  }),
                  _eSlider('Gamma', _gamma, -20, 20, _gamma.round().toString(), (v) async {
                    setState(() {
                      _gamma = v;
                      _enhancePreset = 'Custom';
                    });
                    setS(() {});
                    await _applyEnhance();
                  }),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    _armHide();
  }
  Widget _eSlider(String lbl, double val, double min, double max, String disp, ValueChanged<double> fn) => Row(
    children: [
      SizedBox(width: 78, child: Text(lbl, style: const TextStyle(fontSize: 12, color: Colors.white70))),
      Expanded(
        child: Slider(
          value: val.clamp(min, max).toDouble(),
          min: min,
          max: max,
          activeColor: _accent,
          onChanged: fn,
        ),
      ),
      SizedBox(width: 34, child: Text(disp, textAlign: TextAlign.end, style: const TextStyle(fontSize: 11, color: Colors.white70))),
    ],
  );

  Widget _chip(IconData ic, String lbl, VoidCallback fn, {bool compact = false}) => InkWell(
    onTap: fn,
    borderRadius: BorderRadius.circular(16),
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 3 : 6),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ic, size: compact ? 13 : 16, color: Colors.white),
          const SizedBox(width: 4),
          Text(lbl, style: TextStyle(fontSize: compact ? 11 : 12, color: Colors.white)),
        ],
      ),
    ),
  );

  Widget _portraitMenu({bool compact = false}) => PopupMenuButton<String>(
    padding: EdgeInsets.zero,
    icon: Icon(Icons.more_vert, color: Colors.white, size: compact ? 20 : 24),
    color: _sheetBg,
    onSelected: (v) {
      if (v == 'dec') {
        _decSheet();
      } else if (v == 'fit') {
        _cycleFit();
      } else if (v == 'spd') {
        _spdSheet();
      } else if (v == 'enh') {
        _enhanceSheet();
      } else if (v == 'lock') {
        _lockScreen();
      }
    },
    itemBuilder: (_) => [
      PopupMenuItem(value: 'dec', child: Text('Decoder (${_decLbl()})')),
      PopupMenuItem(value: 'fit', child: Text('Screen Fit (${_fitLbl()})')),
      PopupMenuItem(value: 'spd', child: Text('Speed (${_spd(_rate)})')),
      PopupMenuItem(value: 'enh', child: Text('Anime Enhance ($_enhancePreset)')),
      const PopupMenuItem(value: 'lock', child: Text('Lock Screen')),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final maxMs = _dur.inMilliseconds > 0 ? _dur.inMilliseconds.toDouble() : 1.0;
    final val = (_drag ? _dragMs : _pos.inMilliseconds.toDouble()).clamp(0.0, maxMs).toDouble();
    final bVal = _buf.inMilliseconds.toDouble().clamp(0.0, maxMs).toDouble();
    final posDisp = _drag ? Duration(milliseconds: _dragMs.round()) : _pos;
    final ql = _qLbl();
    final titleText = ql != null ? '${widget.data.title} ($ql)' : widget.data.title;
    final compact = !_isFullscreen;

    final playerScaffold = Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final boxW = constraints.maxWidth;
          final boxH = constraints.maxHeight;
          final canSwipe = _isFullscreen && !_isLocked;

          return Stack(children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (_isLocked) {
                    _flashUnlock();
                    return;
                  }
                  setState(() => _ctrl = !_ctrl);
                  if (_ctrl) {
                    _armHide();
                  } else {
                    _hide?.cancel();
                  }
                },
                onDoubleTapDown: (d) { if (!_isLocked) _doubleTapX = d.localPosition.dx; },
                onDoubleTap: () => _onDoubleTap(boxW),
                onLongPressStart: (_) => _startLongPressSpeed(),
                onLongPressEnd: (_) => _endLongPressSpeed(),
                onLongPressCancel: _endLongPressSpeed,
                onVerticalDragStart: canSwipe ? (d) => _onVerticalDragStart(d, boxW, boxH) : null,
                onVerticalDragUpdate: canSwipe ? (d) => _onVerticalDragUpdate(d, boxH) : null,
                onVerticalDragEnd: canSwipe ? (_) => _resetDrag() : null,
                onVerticalDragCancel: canSwipe ? _resetDrag : null,
                child: Center(child: Video(controller: _vc, fit: _fit, controls: NoVideoControls)),
              ),
            ),
            if (!_ctrl && _buffering && _err == null)
              const Center(child: CircularProgressIndicator(color: _accent)),
            if (_ctrl && !_isLocked) ...[
              Positioned.fill(child: IgnorePointer(child: Container(color: Colors.black45))),
              Positioned.fill(
                child: SafeArea(
                  top: _isFullscreen,
                  bottom: _isFullscreen,
                  left: _isFullscreen,
                  right: _isFullscreen,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 8, vertical: compact ? 2 : 4),
                            child: Row(
                              children: [
                                IconButton(
                                  visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
                                  padding: EdgeInsets.all(compact ? 6 : 8),
                                  constraints: compact ? const BoxConstraints() : null,
                                  icon: Icon(
                                    _isFullscreen ? Icons.arrow_back : Icons.close,
                                    size: compact ? 18 : 24,
                                    color: Colors.white,
                                  ),
                                  onPressed: _isFullscreen ? _exitFullscreen : _close,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    titleText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: compact ? 12 : 15, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                if (_isFullscreen) ...[
                                  const SizedBox(width: 6),
                                  _chip(Icons.memory, _decLbl(), _decSheet),
                                  const SizedBox(width: 5),
                                  _chip(Icons.aspect_ratio, _fitLbl(), _cycleFit),
                                  const SizedBox(width: 5),
                                  _chip(Icons.speed, _spd(_rate), _spdSheet),
                                  const SizedBox(width: 5),
                                  _chip(Icons.auto_awesome, _enhancePreset == 'Off' ? 'Enhance' : _enhancePreset, _enhanceSheet),
                                ] else ...[
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.all(6),
                                    constraints: const BoxConstraints(),
                                    icon: Icon(Icons.auto_awesome, size: 18, color: _enhanceActive() ? _accent : Colors.white),
                                    onPressed: _enhanceSheet,
                                  ),
                                  _portraitMenu(compact: true),
                                ],
                              ],
                            ),
                          ),
                          if (_err != null)
                            Container(
                              margin: EdgeInsets.symmetric(horizontal: compact ? 8 : 12),
                              padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 2 : 4),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.white24),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text('${_decLbl()}: $_err', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 10 : 11)),
                                        if (!_playing && _logs.isNotEmpty)
                                          Text(_logs.last, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9, color: Colors.white60)),
                                      ],
                                    ),
                                  ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      minimumSize: Size.zero,
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                    ),
                                    onPressed: () => _open(_url, startAt: _pos),
                                    child: const Text('Retry', style: TextStyle(fontSize: 11)),
                                  ),
                                  if (_decMode != 'no')
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        minimumSize: Size.zero,
                                        padding: const EdgeInsets.symmetric(horizontal: 6),
                                      ),
                                      onPressed: () => _setDec('no', startAt: _pos),
                                      child: const Text('SW', style: TextStyle(fontSize: 11)),
                                    ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    icon: const Icon(Icons.close, size: 14),
                                    onPressed: () {
                                      setState(() => _err = null);
                                      _armHide();
                                    },
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                                            Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            iconSize: compact ? 26 : 36,
                            padding: EdgeInsets.all(compact ? 4 : 8),
                            constraints: compact ? const BoxConstraints() : null,
                            icon: const Icon(Icons.replay_10),
                            onPressed: () => _seekRel(-10),
                          ),
                          SizedBox(width: compact ? 14 : 28),
                          _buffering
                              ? SizedBox(
                                  width: compact ? 38 : 56,
                                  height: compact ? 38 : 56,
                                  child: const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: CircularProgressIndicator(color: _accent, strokeWidth: 3),
                                  ),
                                )
                              : IconButton(
                                  iconSize: compact ? 42 : 56,
                                  color: _accent,
                                  padding: EdgeInsets.zero,
                                  constraints: compact ? const BoxConstraints() : null,
                                  icon: Icon(_playing ? Icons.pause_circle_filled : Icons.play_circle_filled),
                                  onPressed: () {
                                    _player.playOrPause();
                                    _armHide();
                                  },
                                ),
                          SizedBox(width: compact ? 14 : 28),
                          IconButton(
                            iconSize: compact ? 26 : 36,
                            padding: EdgeInsets.all(compact ? 4 : 8),
                            constraints: compact ? const BoxConstraints() : null,
                            icon: const Icon(Icons.forward_10),
                            onPressed: () => _seekRel(10),
                          ),
                        ],
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(compact ? 10 : 14, 0, compact ? 6 : 14, compact ? 4 : 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Text(_fmt(posDisp), style: TextStyle(fontSize: compact ? 10 : 12)),
                                Expanded(
                                  child: SizedBox(
                                    height: compact ? 28 : 40,
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: compact ? 2.5 : 3.5,
                                        thumbShape: RoundSliderThumbShape(enabledThumbRadius: compact ? 5.5 : 7),
                                        overlayShape: RoundSliderOverlayShape(overlayRadius: compact ? 10 : 14),
                                      ),
                                      child: Slider(
                                        value: val,
                                        secondaryTrackValue: bVal,
                                        min: 0,
                                        max: maxMs,
                                        activeColor: _accent,
                                        onChanged: _dur > Duration.zero
                                            ? (v) {
                                                _hide?.cancel();
                                                setState(() {
                                                  _drag = true;
                                                  _dragMs = v;
                                                });
                                              }
                                            : null,
                                        onChangeEnd: _dur > Duration.zero
                                            ? (v) {
                                                final t = Duration(milliseconds: v.round());
                                                _player.seek(t);
                                                setState(() {
                                                  _drag = false;
                                                  _pos = t;
                                                  _err = null;
                                                  _errPos = t;
                                                });
                                                _armHide();
                                              }
                                            : null,
                                      ),
                                    ),
                                  ),
                                ),
                                Text(_fmt(_dur), style: TextStyle(fontSize: compact ? 10 : 12)),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.all(compact ? 4 : 6),
                                  constraints: const BoxConstraints(),
                                  icon: Icon(
                                    _isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                                    size: compact ? 20 : 24,
                                    color: Colors.white,
                                  ),
                                  onPressed: _isFullscreen ? _exitFullscreen : _enterFullscreen,
                                ),
                              ],
                            ),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _chip(Icons.audiotrack, 'Audio', _audioSheet, compact: compact),
                                  SizedBox(width: compact ? 6 : 8),
                                  _chip(Icons.subtitles, 'CC', _subSheet, compact: compact),
                                  if (widget.data.qualities.isNotEmpty) ...[
                                    SizedBox(width: compact ? 6 : 8),
                                    _chip(Icons.tune, ql ?? 'Quality', _qualSheet, compact: compact),
                                  ],
                                  SizedBox(width: compact ? 6 : 8),
                                  _chip(Icons.lock_open, 'Lock', _lockScreen, compact: compact),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_holdingSpeed)
              Positioned(
                top: compact ? 10 : 22,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: _accent),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.fast_forward, size: 14, color: _accent),
                          const SizedBox(width: 4),
                          Text(_spd(_holdSpeed), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (_hudText != null)
              Center(
                child: IgnorePointer(
                  child: Container(
                    width: _hudProgress != null ? 136 : null,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_hudIcon != null) ...[
                              Icon(_hudIcon, size: 16, color: _accent),
                              const SizedBox(width: 6),
                            ],
                            Text(_hudText!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
                          ],
                        ),
                        if (_hudProgress != null) ...[
                          const SizedBox(height: 6),
                          LinearProgressIndicator(value: _hudProgress, minHeight: 3, backgroundColor: Colors.white24, color: _accent),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            if (_isLocked && _showUnlock)
              Positioned(
                bottom: compact ? 14 : 32,
                left: 0,
                right: 0,
                child: Center(
                  child: InkWell(
                    onTap: _unlockScreen,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _accent),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock, size: 15, color: _accent),
                          SizedBox(width: 6),
                          Text('Tap to unlock', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ]);
        },
      ),
    );

    if (widget.inline) return playerScaffold;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isLocked) {
          _flashUnlock();
          return;
        }
        if (_isFullscreen) {
          _exitFullscreen();
          return;
        }
        _close();
      },
      child: playerScaffold,
    );
  }
}
// END PLAYER
