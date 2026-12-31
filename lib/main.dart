import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'native_player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const AnimeLifeApp());
}

class AnimeLifeApp extends StatelessWidget {
  const AnimeLifeApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'AnimeLife',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: const AnimeLifeWebScreen(),
      );
}

class AnimeLifeWebScreen extends StatefulWidget {
  const AnimeLifeWebScreen({super.key});
  @override
  State<AnimeLifeWebScreen> createState() => _AnimeLifeWebScreenState();
}

class _AnimeLifeWebScreenState extends State<AnimeLifeWebScreen> {
  static const _siteUrl = 'https://animelife-ind.cloud.run';
  static const _extCh = MethodChannel('com.animelife.app/external');
  late final WebViewController _c;
  bool _loading = true, _playerOpen = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B0B0F))
      ..addJavaScriptChannel('NativePlayer', onMessageReceived: (m) => _onNative(m.message))
      ..addJavaScriptChannel('NativeExternal', onMessageReceived: (m) => _onExt(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) { if (mounted) setState(() { _loading = true; _err = null; }); },
        onPageFinished: (_) { if (mounted) setState(() => _loading = false); _inject(); },
        onWebResourceError: (e) {
          if (!mounted || e.isForMainFrame != true) return;
          final d = e.description.toUpperCase();
          if (d.contains('ERR_UNKNOWN_URL_SCHEME') || d.contains('ERR_ABORTED')) return;
          setState(() { _loading = false; _err = e.description; });
        },
        onNavigationRequest: (r) {
          final u = r.url.trim(), l = u.toLowerCase();
          if (l.startsWith('about:') || l.startsWith('data:') || l.startsWith('blob:') || l.startsWith('javascript:')) return NavigationDecision.navigate;
          if (_isPlayer(u)) { _ext('openExternalPlayer', u); return NavigationDecision.prevent; }
          if (!_isHttp(u)) { _ext('openUrl', u); return NavigationDecision.prevent; }
          if (_isDl(u)) { _ext('openDownload', u); return NavigationDecision.prevent; }
          return NavigationDecision.navigate;
        },
      ))
      ..loadRequest(Uri.parse(_siteUrl));
  }

  Future<void> _inject() async {
    const js = r'''(function(){if(window.__alB)return;window.__alB=1;
function ex(a,u){if(u&&window.NativeExternal)window.NativeExternal.postMessage(JSON.stringify({action:a,url:u}));}
function isP(l){return /^(vlc|vlc-x-callback|intent|mxplayer|mx|mpv|potplayer|play):\/\//.test(l)||l.indexOf('nplayer-')===0;}
function isI(l){return /accounts\.google\.com|firebaseapp\.com|googleapis\.com|gstatic\.com|animelife-ind\.cloud\.run/.test(l);}
function isD(l){return /telegram-file-to-link|\/dl\/|\/download(\?|$)|download=(1|true)/.test(l);}
function ha(el,ev){var r=el.getAttribute('href')||el.href||'',a=el.href||r,rl=r.toLowerCase(),al=a.toLowerCase();
if(isP(rl)){if(ev)ev.preventDefault();ex('player',r);return true;}
if(!/^https?:\/\//.test(al))return false;
var t=(el.getAttribute('target')||'').toLowerCase();
if(el.hasAttribute('download')||(t==='_blank'&&!isI(al))||isD(al)){if(ev)ev.preventDefault();ex('download',a);return true;}return false;}
document.addEventListener('click',function(e){var el=e.target;while(el&&el.tagName!=='A')el=el.parentElement;if(el)ha(el,e);},true);
var oc=HTMLAnchorElement.prototype.click;HTMLAnchorElement.prototype.click=function(){if(ha(this,null))return;return oc.apply(this,arguments);};
var oo=window.open;if(typeof oo==='function')window.open=function(u){if(typeof u==='string'&&u.trim()){var s=u.trim(),l=s.toLowerCase();
if(isP(l)){ex('player',s);return null;}if(/^https?:\/\//.test(l)&&!isI(l)){ex('download',s);return null;}}return oo.apply(this,arguments);};
var ls='';document.addEventListener('error',function(e){var el=e.target;if(!el||el.tagName!=='VIDEO')return;var s=el.currentSrc||el.src||'';
if(!/^https?:\/\//.test(s)||/youtube\.com|youtu\.be/.test(s)||s===ls)return;ls=s;setTimeout(function(){ls='';},3000);
if(window.NativePlayer)window.NativePlayer.postMessage(s);},true);})();''';
    try { await _c.runJavaScript(js); } catch (_) {}
  }

  void _onExt(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return;
    if (t.startsWith('{')) {
      try {
        final d = jsonDecode(t);
        if (d is Map) {
          final a = (d['action'] ?? '').toString().toLowerCase();
          final u = (d['url'] ?? '').toString().trim();
          if (u.isEmpty) return;
          _ext(a == 'player' || _isPlayer(u) ? 'openExternalPlayer' : (a == 'download' ? 'openDownload' : 'openUrl'), u);
          return;
        }
      } catch (_) {}
    }
    _ext(_isPlayer(t) ? 'openExternalPlayer' : (_isHttp(t) ? 'openDownload' : 'openUrl'), t);
  }

  Future<void> _ext(String m, String u) async {
    try {
      final ok = await _extCh.invokeMethod(m, {'url': u});
      if (ok != true && mounted) _toast('Compatible app dorakaledu');
    } on MissingPluginException {
      if (mounted) _toast('MainActivity.kt channel missing');
    } catch (_) {
      if (mounted) _toast('External app open error');
    }
  }

  void _toast(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  void _onNative(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return;
    final data = _parse(t);
    if (data == null || _isYt(data.url)) {
      if (mounted && _isYt(t)) _toast('YouTube videos web player lone play avuthayi');
      return;
    }
    _openPlayer(data);
  }

  LaunchData? _parse(String raw) {
    if (raw.startsWith('{')) {
      try {
        final d = jsonDecode(raw);
        if (d is Map) {
          final ru = (d['url'] ?? '').toString().trim();
          final u = _extract(ru) ?? ru;
          if (!_isHttp(u)) return null;
          final qs = <QualityOption>[];
          if (d['qualities'] is List) {
            for (final it in d['qualities']) {
              if (it is Map) {
                final qu = (it['url'] ?? '').toString().trim(), ql = (it['label'] ?? it['name'] ?? '').toString().trim();
                if (_isHttp(qu) && !_isYt(qu)) qs.add(QualityOption(ql.isEmpty ? 'Default' : ql, qu));
              }
            }
          }
          final ss = <SubtitleOption>[];
          if (d['subtitles'] is List) {
            for (final it in d['subtitles']) {
              if (it is Map) {
                final su = (it['url'] ?? '').toString().trim(), sl = (it['label'] ?? '').toString().trim();
                final sg = (it['lang'] ?? it['language'] ?? '').toString().trim();
                if (_isHttp(su)) ss.add(SubtitleOption(sl.isEmpty ? (sg.isEmpty ? 'Subtitle' : sg.toUpperCase()) : sl, su, sg.isEmpty ? null : sg));
              }
            }
          }
          final rs = d['startSeconds'];
          int st = rs is num ? rs.toInt() : (int.tryParse('$rs') ?? 0);
          if (st < 0) st = 0;
          final h = <String, String>{};
          if (d['headers'] is Map) {
            d['headers'].forEach((k, v) { final ks = '$k'.trim(), vs = '$v'.trim(); if (ks.isNotEmpty && vs.isNotEmpty) h[ks] = vs; });
          }
          final title = (d['title'] ?? '').toString().trim(), id = (d['id'] ?? d['episodeId'] ?? '').toString().trim();
          return LaunchData(url: u, title: title.isEmpty ? _urlTitle(u) : title, episodeId: id.isEmpty ? null : id, qualities: qs, subtitles: ss, startSeconds: st, headers: h);
        }
      } catch (_) { return null; }
    }
    final cand = _extract(raw) ?? raw;
    return _isHttp(cand) ? LaunchData(url: cand, title: _urlTitle(cand)) : null;
  }

  bool _isHttp(String u) => RegExp(r'^https?://', caseSensitive: false).hasMatch(u.trim());
  bool _isPlayer(String u) => RegExp(r'^(vlc|vlc-x-callback|intent|mxplayer|mx|mpv|potplayer|play)://|^nplayer-', caseSensitive: false).hasMatch(u.trim());
  bool _isDl(String u) {
    final uri = Uri.tryParse(u);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return false;
    return RegExp(r'telegram-file-to-link|/dl/|/download(\?|$)|download=(1|true)', caseSensitive: false).hasMatch(u);
  }
  bool _isYt(String u) => RegExp(r'youtube\.com|youtu\.be|youtube-nocookie\.com', caseSensitive: false).hasMatch(Uri.tryParse(u)?.host ?? '');
  bool _isVid(String u) {
    final uri = Uri.tryParse(u);
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && RegExp(r'\.(mkv|mp4|m3u8|webm|mov|avi|ts)$', caseSensitive: false).hasMatch(uri.path);
  }

  String? _extract(String raw) {
    final c = raw.trim(), l = c.toLowerCase();
    if (l.startsWith('vlc://')) {
      final r = c.substring(6).trim();
      return r.isEmpty ? null : (_isHttp(r) ? r : 'https://$r');
    }
    if (l.startsWith('vlc-x-callback://')) {
      final t = Uri.tryParse(c)?.queryParameters['url']?.trim();
      return (t != null && _isHttp(t)) ? t : null;
    }
    if (l.startsWith('intent://')) {
      final a = c.substring(9), i = a.indexOf('#Intent;');
      if (i != -1) {
        final tgt = a.substring(0, i), ex = a.substring(i + 8);
        final sc = (RegExp(r'(?:^|;)scheme=([^;]+)', caseSensitive: false).firstMatch(ex)?.group(1) ?? 'https').trim().toLowerCase();
        if (sc != 'http' && sc != 'https') return null;
        final cand = _isHttp(tgt) ? tgt : '$sc://$tgt';
        if (RegExp(r'mxtech|videolan|mpv|type=video', caseSensitive: false).hasMatch(ex) || _isVid(cand)) return cand;
      }
      return null;
    }
    return _isVid(c) ? c : null;
  }

  String _urlTitle(String u) {
    final segs = Uri.tryParse(u)?.pathSegments ?? [];
    if (segs.isEmpty) return 'AnimeLife Player';
    final last = Uri.decodeComponent(segs.last).trim();
    return last.isEmpty ? 'AnimeLife Player' : last;
  }

  Future<void> _openPlayer(LaunchData data) async {
    if (!mounted || _playerOpen) return;
    _playerOpen = true;
    try {
      final res = await Navigator.push(context, MaterialPageRoute(builder: (_) => NativePlayerScreen(data: data)));
      if (res is Map && mounted) {
        final p = res['position'], d = res['duration'];
        if ((p is int && p > 0) || (d is int && d > 0)) {
          final enc = jsonEncode(res);
          try { await _c.runJavaScript('(function(){var d=$enc;window.dispatchEvent(new CustomEvent("animelife:native-progress",{detail:d}));if(typeof window.onNativePlayerProgress==="function")window.onNativePlayerProgress(d);})();'); } catch (_) {}
        }
      }
    } finally { _playerOpen = false; }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (await _c.canGoBack()) { await _c.goBack(); } else { SystemNavigator.pop(); }
        },
        child: Scaffold(
          backgroundColor: const Color(0xFF0B0B0F),
          body: SafeArea(
            child: Stack(children: [
              WebViewWidget(controller: _c),
              if (_loading) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(color: Color(0xFFFF8A2B))),
              if (_err != null)
                Positioned.fill(
                  child: Container(
                    color: const Color(0xFF0B0B0F),
                    padding: const EdgeInsets.all(20),
                    child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('Page load error: $_err', textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      ElevatedButton(onPressed: () { setState(() { _loading = true; _err = null; }); _c.loadRequest(Uri.parse(_siteUrl)); }, child: const Text('Retry')),
                    ])),
                  ),
                ),
            ]),
          ),
        ),
      );
}
// END MAIN
