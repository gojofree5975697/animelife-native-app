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

class NativePlayerScreen extends StatefulWidget {
  final LaunchData data;
  const NativePlayerScreen({super.key, required this.data});
  @override
  State<NativePlayerScreen> createState() => _NativePlayerScreenState();
}

class _NativePlayerScreenState extends State<NativePlayerScreen> {
  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  static const _decLabels = {'auto-safe': 'HW+', 'mediacodec': 'HW', 'no': 'SW'};
  late final Player _player;
  late final VideoController _vc;
  StreamSubscription<bool>? _sPlay, _sBufing;
  StreamSubscription<Duration>? _sPos, _sDur, _sBuf;
  StreamSubscription<double>? _sRate;
  StreamSubscription<String>? _sErr;
  StreamSubscription<PlayerLog>? _sLog;
  StreamSubscription<Tracks>? _sTrks;
  StreamSubscription<Track>? _sTrk;
  Timer? _hide;
  late String _url;
  Duration? _pendingSeek;
  bool _closing = false, _playing = true, _buffering = true, _drag = false, _ctrl = true, _autoSwTried = false;
  String _decMode = 'auto-safe';
  double _dragMs = 0, _rate = 1.0;
  Duration _pos = Duration.zero, _dur = Duration.zero, _buf = Duration.zero, _errPos = Duration.zero;
  String? _err, _extSubUrl;
  final List<String> _logs = [];
  BoxFit _fit = BoxFit.contain;
  List<AudioTrack> _aTracks = const [];
  List<SubtitleTrack> _subTracks = const [];
  AudioTrack? _aCur;
  SubtitleTrack? _subCur;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    _url = widget.data.url;
    _player = Player(configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn));
    _vc = VideoController(_player);
    _sPlay = _player.stream.playing.listen((v) { if (!mounted) return; setState(() => _playing = v); if (v) _armHide(); else _hide?.cancel(); });
    _sPos = _player.stream.position.listen((v) {
      if (!mounted || _drag) return;
      bool clear = false;
      if (_err != null && _playing) {
        if (v < _errPos) { _errPos = v; } else if ((v - _errPos).inMilliseconds >= 1000) { clear = true; }
      }
      setState(() { _pos = v; if (clear) _err = null; });
      if (clear) _armHide();
    });
    _sDur = _player.stream.duration.listen((v) {
      if (!mounted) return;
      setState(() => _dur = v);
      if (v > Duration.zero && _pendingSeek != null) { final t = _pendingSeek!; _pendingSeek = null; if (t < v) _player.seek(t); }
    });
    _sBuf = _player.stream.buffer.listen((v) { if (mounted) setState(() => _buf = v); });
    _sBufing = _player.stream.buffering.listen((v) { if (mounted) setState(() => _buffering = v); });
    _sRate = _player.stream.rate.listen((v) { if (mounted) setState(() => _rate = v); });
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
      setState(() { _err = m; _errPos = _pos; _buffering = false; _ctrl = true; });
    });
    _sTrks = _player.stream.tracks.listen((t) {
      if (!mounted) return;
      setState(() {
        _aTracks = t.audio.where((a) => a.id != 'auto' && a.id != 'no').toList();
        _subTracks = t.subtitle.where((s) => s.id != 'auto' && s.id != 'no').toList();
      });
    });
    _sTrk = _player.stream.track.listen((t) { if (mounted) setState(() { _aCur = t.audio; _subCur = t.subtitle; }); });
    _open(_url, startAt: widget.data.startSeconds > 0 ? Duration(seconds: widget.data.startSeconds) : null, isInit: true);
    _armHide();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _sPlay?.cancel(); _sBufing?.cancel(); _sPos?.cancel(); _sDur?.cancel();
    _sBuf?.cancel(); _sRate?.cancel(); _sErr?.cancel(); _sLog?.cancel(); _sTrks?.cancel(); _sTrk?.cancel();
    _player.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  Future<void> _setDec(String mode, {Duration? startAt}) async {
    if (!mounted) return;
    setState(() { _decMode = mode; _err = null; _buffering = true; });
    await _open(_url, startAt: startAt ?? _pos, keepLog: true);
  }

  Future<void> _open(String url, {Duration? startAt, bool keepLog = false, bool isInit = false}) async {
    if (url != _url) _autoSwTried = false;
    void applyState() {
      _url = url; _err = null; _buffering = true; _extSubUrl = null;
      _pos = Duration.zero; _dur = Duration.zero; _buf = Duration.zero; _errPos = Duration.zero;
      _aTracks = const []; _subTracks = const [];
      if (!keepLog) _logs.clear();
    }
    if (isInit) { applyState(); } else { setState(applyState); }
    _pendingSeek = (startAt != null && startAt > const Duration(seconds: 2)) ? startAt : null;
    final p = _player.platform;
    if (p is NativePlayer) {
      try { await p.setProperty('hwdec', _decMode); } catch (_) {}
      try { await p.setProperty('stream-lavf-o', 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5'); } catch (_) {}
    }
    if (!mounted) return;
    await _player.open(Media(url, httpHeaders: widget.data.headers.isEmpty ? null : widget.data.headers));
  }

  void _armHide() {
    _hide?.cancel();
    if (!_playing || _drag || _err != null) return;
    _hide = Timer(const Duration(seconds: 4), () { if (mounted && _playing && !_drag && _err == null) setState(() => _ctrl = false); });
  }

  void _seekRel(int sec) {
    if (_dur <= Duration.zero) return;
    final t = Duration(milliseconds: (_pos.inMilliseconds + sec * 1000).clamp(0, _dur.inMilliseconds).toInt());
    setState(() { _err = null; _errPos = t; });
    _player.seek(t);
    _armHide();
  }

  void _cycleFit() { setState(() => _fit = _fit == BoxFit.contain ? BoxFit.cover : (_fit == BoxFit.cover ? BoxFit.fill : BoxFit.contain)); _armHide(); }
  String _fitLbl() => _fit == BoxFit.cover ? 'Crop' : (_fit == BoxFit.fill ? 'Stretch' : 'Fit');
  String _decLbl() => _decLabels[_decMode] ?? 'HW+';
  String? _qLbl() { for (final q in widget.data.qualities) { if (q.url == _url) return q.label; } return null; }
  String _fmt(Duration d) { final t = d.inSeconds < 0 ? 0 : d.inSeconds; final h = t ~/ 3600, m = (t % 3600) ~/ 60, s = t % 60; return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}' : '$m:${s.toString().padLeft(2, '0')}'; }
  String _spd(double r) => '${r == r.roundToDouble() ? r.toInt() : r}x';
  String _trk(String? t, String? l, String fb) { final p = [t, l].where((e) => e != null && e.trim().isNotEmpty).map((e) => e!.trim()).toList(); return p.isEmpty ? fb : p.join(' - '); }

  void _close() {
    if (!mounted || _closing) return;
    _closing = true;
    Navigator.pop(context, {'id': widget.data.episodeId, 'url': _url, 'position': _player.state.position.inSeconds, 'duration': _player.state.duration.inSeconds});
  }

  Future<void> _sheet(String title, List<Widget> items) async {
    _hide?.cancel();
    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161F),
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 8), child: Align(alignment: Alignment.centerLeft, child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)))),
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
        trailing: _decMode == e[0] ? const Icon(Icons.check, color: Color(0xFFFF8A2B)) : null,
        onTap: () { Navigator.pop(context); if (_decMode != e[0]) _setDec(e[0]); },
      ),
  ]);

  void _audioSheet() => _sheet('Audio Track', _aTracks.isEmpty
      ? [const ListTile(title: Text('Extra audio tracks levu'))]
      : _aTracks.map((t) => ListTile(
          title: Text(_trk(t.title, t.language, 'Audio ${t.id}')),
          trailing: _aCur?.id == t.id ? const Icon(Icons.check, color: Color(0xFFFF8A2B)) : null,
          onTap: () { _player.setAudioTrack(t); Navigator.pop(context); },
        )).toList());

  void _subSheet() {
    final off = _extSubUrl == null && (_subCur == null || _subCur?.id == 'no');
    _sheet('Subtitles', [
      ListTile(title: const Text('Off'), trailing: off ? const Icon(Icons.check, color: Color(0xFFFF8A2B)) : null, onTap: () { setState(() => _extSubUrl = null); _player.setSubtitleTrack(SubtitleTrack.no()); Navigator.pop(context); }),
      ..._subTracks.map((t) => ListTile(
        title: Text(_trk(t.title, t.language, 'Sub ${t.id}')),
        trailing: (_extSubUrl == null && _subCur?.id == t.id) ? const Icon(Icons.check, color: Color(0xFFFF8A2B)) : null,
        onTap: () { setState(() => _extSubUrl = null); _player.setSubtitleTrack(t); Navigator.pop(context); },
      )),
      ...widget.data.subtitles.map((s) => ListTile(
        title: Text(s.label),
        subtitle: s.lang != null ? Text(s.lang!.toUpperCase()) : null,
        trailing: _extSubUrl == s.url ? const Icon(Icons.check, color: Color(0xFFFF8A2B)) : null,
        onTap: () { setState(() => _extSubUrl = s.url); _player.setSubtitleTrack(SubtitleTrack.uri(s.url, title: s.label, language: s.lang)); Navigator.pop(context); },
      )),
    ]);
  }

  void _qualSheet() => _sheet('Quality', widget.data.qualities.map((q) {
    final sel = q.url == _url;
    return ListTile(title: Text(q.label), trailing: sel ? const Icon(Icons.check, color: Color(0xFFFF8A2B)) : null, onTap: () { Navigator.pop(context); if (!sel) _open(q.url, startAt: _pos); });
  }).toList());

  void _spdSheet() => _sheet('Playback Speed', _speeds.map((s) => ListTile(
    title: Text(_spd(s)),
    trailing: (_rate - s).abs() < 0.01 ? const Icon(Icons.check, color: Color(0xFFFF8A2B)) : null,
    onTap: () { _player.setRate(s); Navigator.pop(context); },
  )).toList());

  Widget _chip(IconData ic, String lbl, VoidCallback fn) => InkWell(
    onTap: fn,
    borderRadius: BorderRadius.circular(18),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white24)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(ic, size: 16, color: Colors.white), const SizedBox(width: 5), Text(lbl, style: const TextStyle(fontSize: 12, color: Colors.white))]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final maxMs = _dur.inMilliseconds > 0 ? _dur.inMilliseconds.toDouble() : 1.0;
    final val = (_drag ? _dragMs : _pos.inMilliseconds.toDouble()).clamp(0.0, maxMs);
    final bVal = _buf.inMilliseconds.toDouble().clamp(0.0, maxMs);
    final posDisp = _drag ? Duration(milliseconds: _dragMs.round()) : _pos;
    final ql = _qLbl();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) { if (!didPop) _close(); },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () { setState(() => _ctrl = !_ctrl); if (_ctrl) _armHide(); else _hide?.cancel(); }, child: Center(child: Video(controller: _vc, fit: _fit, controls: NoVideoControls)))),
          if (!_ctrl && _buffering && _err == null) const Center(child: CircularProgressIndicator(color: Color(0xFFFF8A2B))),
          if (_ctrl)
            Positioned.fill(child: Container(color: Colors.black45, child: SafeArea(child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Row(children: [
                  IconButton(icon: const Icon(Icons.arrow_back), onPressed: _close),
                  Expanded(child: Text(ql != null ? '${widget.data.title} ($ql)' : widget.data.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                  const SizedBox(width: 6),
                  _chip(Icons.memory, _decLbl(), _decSheet),
                  const SizedBox(width: 6),
                  _chip(Icons.aspect_ratio, _fitLbl(), _cycleFit),
                  const SizedBox(width: 6),
                  _chip(Icons.speed, _spd(_rate), _spdSheet),
                ])),
                if (_err != null)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white24)),
                    child: Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text('${_decLbl()}: $_err', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                        if (!_playing && _logs.isNotEmpty) Text(_logs.last, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Colors.white60)),
                      ])),
                      TextButton(onPressed: () => _open(_url, startAt: _pos), child: const Text('Retry')),
                      if (_decMode != 'no') TextButton(onPressed: () => _setDec('no', startAt: _pos), child: const Text('SW')),
                      IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 16), onPressed: () { setState(() => _err = null); _armHide(); }),
                    ]),
                  ),
              ]),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(iconSize: 36, icon: const Icon(Icons.replay_10), onPressed: () => _seekRel(-10)),
                const SizedBox(width: 28),
                _buffering
                    ? const SizedBox(width: 56, height: 56, child: Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator(color: Color(0xFFFF8A2B))))
                    : IconButton(iconSize: 56, color: const Color(0xFFFF8A2B), icon: Icon(_playing ? Icons.pause_circle_filled : Icons.play_circle_filled), onPressed: () { _player.playOrPause(); _armHide(); }),
                const SizedBox(width: 28),
                IconButton(iconSize: 36, icon: const Icon(Icons.forward_10), onPressed: () => _seekRel(10)),
              ]),
              Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 8), child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Text(_fmt(posDisp), style: const TextStyle(fontSize: 12)),
                  Expanded(child: Slider(
                    value: val,
                    secondaryTrackValue: bVal,
                    min: 0,
                    max: maxMs,
                    activeColor: const Color(0xFFFF8A2B),
                    onChanged: _dur > Duration.zero ? (v) { _hide?.cancel(); setState(() { _drag = true; _dragMs = v; }); } : null,
                    onChangeEnd: _dur > Duration.zero ? (v) { final t = Duration(milliseconds: v.round()); _player.seek(t); setState(() { _drag = false; _pos = t; _err = null; _errPos = t; }); _armHide(); } : null,
                  )),
                  Text(_fmt(_dur), style: const TextStyle(fontSize: 12)),
                ]),
                Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.center, children: [
                  _chip(Icons.audiotrack, 'Audio', _audioSheet),
                  _chip(Icons.subtitles, 'CC', _subSheet),
                  if (widget.data.qualities.isNotEmpty) _chip(Icons.tune, ql ?? 'Quality', _qualSheet),
                ]),
              ])),
            ])))),
        ]),
      ),
    );
  }
}
// END PLAYER
