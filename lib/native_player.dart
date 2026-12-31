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
  late final Player _player;
  late final VideoController _vc;
  StreamSubscription<bool>? _sPlay, _sBufing;
  StreamSubscription<Duration>? _sPos, _sDur, _sBuf;
  StreamSubscription<double>? _sRate;
  StreamSubscription<String>? _sErr;
  StreamSubscription<Tracks>? _sTrks;
  StreamSubscription<Track>? _sTrk;
  Timer? _hide;
  late String _url;
  Duration? _pendingSeek;
  bool _closing = false, _playing = true, _buffering = true, _drag = false, _ctrl = true;
  double _dragMs = 0, _rate = 1.0;
  Duration _pos = Duration.zero, _dur = Duration.zero, _buf = Duration.zero;
  String? _err, _extSubUrl;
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
    _player = Player();
    _vc = VideoController(_player);
    _sPlay = _player.stream.playing.listen((v) { if (!mounted) return; setState(() => _playing = v); if (v) _armHide(); else _hide?.cancel(); });
    _sPos = _player.stream.position.listen((v) { if (mounted && !_drag) setState(() => _pos = v); });
    _sDur = _player.stream.duration.listen((v) {
      if (!mounted) return;
      setState(() => _dur = v);
      if (v > Duration.zero && _pendingSeek != null) { final t = _pendingSeek!; _pendingSeek = null; if (t < v) _player.seek(t); }
    });
    _sBuf = _player.stream.buffer.listen((v) { if (mounted) setState(() => _buf = v); });
    _sBufing = _player.stream.buffering.listen((v) { if (mounted) setState(() => _buffering = v); });
    _sRate = _player.stream.rate.listen((v) { if (mounted) setState(() => _rate = v); });
    _sErr = _player.stream.error.listen((m) { if (mounted) setState(() { _err = m; _buffering = false; _ctrl = true; }); });
    _sTrks = _player.stream.tracks.listen((t) {
      if (!mounted) return;
      setState(() {
        _aTracks = t.audio.where((a) => a.id != 'auto' && a.id != 'no').toList();
        _subTracks = t.subtitle.where((s) => s.id != 'auto' && s.id != 'no').toList();
      });
    });
    _sTrk = _player.stream.track.listen((t) { if (mounted) setState(() { _aCur = t.audio; _subCur = t.subtitle; }); });
    _open(_url, startAt: widget.data.startSeconds > 0 ? Duration(seconds: widget.data.startSeconds) : null);
    _armHide();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _sPlay?.cancel(); _sBufing?.cancel(); _sPos?.cancel(); _sDur?.cancel();
    _sBuf?.cancel(); _sRate?.cancel(); _sErr?.cancel(); _sTrks?.cancel(); _sTrk?.cancel();
    _player.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  void _open(String url, {Duration? startAt}) {
    setState(() {
      _url = url; _err = null; _buffering = true; _extSubUrl = null;
      _pos = Duration.zero; _dur = Duration.zero; _buf = Duration.zero;
      _aTracks = const []; _subTracks = const [];
    });
    _pendingSeek = (startAt != null && startAt > const Duration(seconds: 2)) ? startAt : null;
    _player.open(Media(url, httpHeaders: widget.data.headers.isEmpty ? null : widget.data.headers));
  }

  void _armHide() {
    _hide?.cancel();
    if (!_playing || _drag || _err != null) return;
    _hide = Timer(const Duration(seconds: 4), () { if (mounted && _playing && !_drag && _err == null) setState(() => _ctrl = false); });
  }

  void _seekRel(int sec) {
    if (_dur <= Duration.zero) return;
    final ms = (_pos.inMilliseconds + sec * 1000).clamp(0, _dur.inMilliseconds).toInt();
    _player.seek(Duration(milliseconds: ms));
    _armHide();
  }

  void _cycleFit() { setState(() => _fit = _fit == BoxFit.contain ? BoxFit.cover : (_fit == BoxFit.cover ? BoxFit.fill : BoxFit.contain)); _armHide(); }
  String _fitLbl() => _fit == BoxFit.cover ? 'Crop' : (_fit == BoxFit.fill ? 'Stretch' : 'Fit');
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
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Row(children: [
                IconButton(icon: const Icon(Icons.arrow_back), onPressed: _close),
                Expanded(child: Text(ql != null ? '${widget.data.title} ($ql)' : widget.data.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                const SizedBox(width: 8),
                _chip(Icons.aspect_ratio, _fitLbl(), _cycleFit),
                const SizedBox(width: 6),
                _chip(Icons.speed, _spd(_rate), _spdSheet),
              ])),
              if (_err != null)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('Player Error: $_err', textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(onPressed: () => _open(_url, startAt: _pos), icon: const Icon(Icons.refresh), label: const Text('Retry')),
                ]))
              else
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
                    onChangeEnd: _dur > Duration.zero ? (v) { _player.seek(Duration(milliseconds: v.round())); setState(() { _drag = false; _pos = Duration(milliseconds: v.round()); }); _armHide(); } : null,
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
