import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:media_kit/media_kit.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'native_player.dart';
import 'models/anime_model.dart';
import 'screens/home_screen.dart';
import 'screens/detail_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const AnimeLifeApp());
}

class AnimeLifeApp extends StatelessWidget {
  const AnimeLifeApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'AnimeLife',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true).copyWith(
          scaffoldBackgroundColor: const Color(0xFF0A0A0E),
          colorScheme: const ColorScheme.dark(
            primary: Color(0xFFFF8A2B),
            secondary: Color(0xFFFF8A2B),
          ),
        ),
        home: const NativeShell(),
      );
}

class NativeShell extends StatelessWidget {
  const NativeShell({super.key});

  static const _extCh = MethodChannel('com.animelife.app/external');

  Future<void> _openDownload(BuildContext context, String url) async {
    try {
      final ok = await _extCh.invokeMethod('openDownload', {'url': url});
      if (ok != true && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Compatible app dorakaledu')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Download open error')),
        );
      }
    }
  }

  void _openEpisodePlayer(
    BuildContext context,
    EpisodeModel episode,
    SeriesModel series,
  ) {
    final url = episode.videoUrl.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Video URL ledu')),
      );
      return;
    }
    final isYt = RegExp(
      r'youtube\.com|youtu\.be|youtube-nocookie\.com',
      caseSensitive: false,
    ).hasMatch(Uri.tryParse(url)?.host ?? '');
    if (isYt) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const AnimeLifeWebScreen(),
        ),
      );
      return;
    }

    final data = LaunchData(
      url: url,
      title: '${series.title} • S${episode.season} E${episode.number}',
      episodeId: episode.id,
    );

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (playerCtx) => NativePlayerScreen(
          data: data,
          inline: false,
          onClose: (_) async {
            await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
            await SystemChrome.setPreferredOrientations([]);
            if (playerCtx.mounted) Navigator.of(playerCtx).pop();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return HomeScreen(
      onOpenAdmin: () {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const AnimeLifeWebScreen()),
        );
      },
      onSeriesTap: (series) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (detailCtx) => DetailScreen(
              series: series,
              onPlayEpisode: (ep, s) => _openEpisodePlayer(detailCtx, ep, s),
              onDownloadEpisode: (ep) => _openDownload(detailCtx, ep.videoUrl),
            ),
          ),
        );
      },
    );
  }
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
  final NativePlayerHandle _playerHandle = NativePlayerHandle();
  final GlobalKey _playerKey = GlobalKey();

  bool _loading = true;
  bool _playerFullscreen = false;
  bool _slotHidden = false;
  LaunchData? _activeData;
  String? _err;

  double _slotX = 0, _slotY = 0, _slotW = 0, _slotH = 0;
  double _clipTop = 0, _clipBottom = 0, _viewW = 0, _viewH = 0;

  @override
  void initState() {
    super.initState();
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B0B0F))
      ..addJavaScriptChannel('NativePlayer', onMessageReceived: (m) => _onNative(m.message))
      ..addJavaScriptChannel('NativePlayerRect', onMessageReceived: (m) => _onRect(m.message))
      ..addJavaScriptChannel('NativeExternal', onMessageReceived: (m) => _onExt(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) {
            setState(() {
              _loading = true;
              _err = null;
            });
          }
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
          _inject();
          if (_activeData != null) _startSlotTracking();
        },
        onWebResourceError: (e) {
          if (!mounted || e.isForMainFrame != true) return;
          final d = e.description.toUpperCase();
          if (d.contains('ERR_UNKNOWN_URL_SCHEME') || d.contains('ERR_ABORTED')) return;
          setState(() {
            _loading = false;
            _err = e.description;
          });
        },
        onNavigationRequest: (r) {
          final u = r.url.trim(), l = u.toLowerCase();
          if (l.startsWith('about:') || l.startsWith('data:') || l.startsWith('blob:') || l.startsWith('javascript:')) {
            return NavigationDecision.navigate;
          }
          if (_isPlayer(u)) {
            _ext('openExternalPlayer', u);
            return NavigationDecision.prevent;
          }
          if (!_isHttp(u)) {
            _ext('openUrl', u);
            return NavigationDecision.prevent;
          }
          if (_isDl(u)) {
            _ext('openDownload', u);
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ))
      ..loadRequest(Uri.parse(_siteUrl));
  }

  Future<void> _inject() async {
    const js = r"""(function(){if(window.__alB)return;window.__alB=1;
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
if(window.NativePlayer)window.NativePlayer.postMessage(s);},true);

var st={on:false,raf:0,iv:0,mo:null,lastEl:null,route:'',rt:0,lastUrl:''};
function postR(o){if(window.NativePlayerRect)window.NativePlayerRect.postMessage(JSON.stringify(o));}
function okBox(r,vw){if(!r||r.width<Math.max(180,vw*0.55)||r.height<90||r.height>vw*0.9)return false;var rt=r.height/r.width;return rt>=0.38&&rt<=0.85;}
function pauseVids(mute){
  var vs=document.querySelectorAll('video');
  for(var i=0;i<vs.length;i++){
    var v=vs[i];
    if(mute){if(!v.dataset.alSaved){v.dataset.alSaved='1';v.dataset.alMuted=v.muted?'1':'0';}try{v.pause();v.muted=true;}catch(_){}}
    else if(v.dataset.alSaved){try{v.muted=(v.dataset.alMuted==='1');}catch(_){}delete v.dataset.alSaved;delete v.dataset.alMuted;}
  }
}
function checkVidSrc(){
  if(!st.on)return;
  var vs=document.querySelectorAll('video');
  for(var i=0;i<vs.length;i++){
    var v=vs[i],s=v.currentSrc||v.getAttribute('src')||v.src||'';
    if(/^https?:\/\//.test(s)&&!/youtube\.com|youtu\.be/.test(s)&&s!==st.lastUrl){
      st.lastUrl=s;
      if(window.NativePlayer)window.NativePlayer.postMessage(JSON.stringify({url:s}));
      break;
    }
  }
}
document.addEventListener('loadstart',function(e){if(st.on&&e.target&&e.target.tagName==='VIDEO')checkVidSrc();},true);
function findBox(vw){
  if(st.lastEl&&st.lastEl.isConnected){var lr=st.lastEl.getBoundingClientRect();if(okBox(lr,vw))return st.lastEl;}
  var vids=document.querySelectorAll('video,iframe');
  for(var i=0;i<vids.length;i++){
    var el=vids[i],r=el.getBoundingClientRect();
    if(r.width>=160&&r.height>=80){
      var best=el,br=r,p=el.parentElement;
      for(var k=0;k<4&&p&&p!==document.body;k++){
        var pr=p.getBoundingClientRect();
        if(okBox(pr,vw)&&pr.width<=br.width+48&&pr.height<=br.height+96){best=p;br=pr;p=p.parentElement;}else break;
      }
      if(okBox(br,vw)){st.lastEl=best;return best;}
    }
  }
  var nodes=document.querySelectorAll('span,div,label,h2,h3,p');
  for(var j=0;j<nodes.length;j++){
    var n=nodes[j];
    if(n.children.length>2)continue;
    var tx=(n.textContent||'').trim().toUpperCase();
    if(tx!=='ENGINE')continue;
    var card=n;
    for(var c=0;c<6&&card&&card!==document.body;c++){
      var cr=card.getBoundingClientRect();
      if(cr.width>=vw*0.7&&cr.height>=55&&cr.height<=240){
        var prev=card.previousElementSibling;
        for(var s=0;s<3&&prev;s++){
          var sr=prev.getBoundingClientRect();
          if(okBox(sr,vw)){st.lastEl=prev;return prev;}
          var sub=prev.querySelectorAll('div');
          for(var q=0;q<sub.length;q++){var qr=sub[q].getBoundingClientRect();if(okBox(qr,vw)){st.lastEl=sub[q];return sub[q];}}
          prev=prev.previousElementSibling;
        }
        break;
      }
      card=card.parentElement;
    }
  }
  var sels=document.querySelectorAll('[data-player],.aspect-video,[class*="aspect-[16/9]"],[class*="player-wrap"],[class*="video-container"],[class*="video-player"]');
  for(var m=0;m<sels.length;m++){
    var sEl=sels[m],tag=(sEl.tagName||'').toLowerCase();
    if(tag==='header'||tag==='nav'||tag==='footer')continue;
    var sR=sEl.getBoundingClientRect();
    
  if(okBox(sR,vw)&&((sEl.textContent||'').toUpperCase().indexOf('WATCHLIST')===-1)){st.lastEl=sEl;return sEl;}
  }
  return null;
}
function hasModal(vw,vh){
  var ds=document.querySelectorAll('[role="dialog"],[aria-modal="true"]');
  for(var i=0;i<ds.length;i++){
    var dr=ds[i].getBoundingClientRect();
    if(dr.width>100&&dr.height>80){
      try{var cs=getComputedStyle(ds[i]);if(cs.display!=='none'&&cs.visibility!=='hidden'&&parseFloat(cs.opacity||'1')>0.05)return true;}catch(_){}
    }
  }
  var fxs=document.querySelectorAll('div,aside,section');
  for(var j=0;j<fxs.length;j++){
    var el=fxs[j];
    try{
      var cs2=getComputedStyle(el);
      if(cs2.position!=='fixed'||cs2.display==='none'||cs2.visibility==='hidden'||cs2.pointerEvents==='none')continue;
      if(parseFloat(cs2.opacity||'1')<0.05)continue;
      var z=parseInt(cs2.zIndex||'0',10);
      if(!(z>=20))continue;
      var r=el.getBoundingClientRect();
      if(r.width>=vw*0.8&&r.height>=vh*0.65){
        var bg=cs2.backgroundColor||'';
        var am=bg.match(/rgba\([^)]*,\s*([0-9.]+)\)/);
        var hasBg=(am&&parseFloat(am[1])>0.2)||(/^rgb\(/.test(bg))||(cs2.backdropFilter&&cs2.backdropFilter!=='none');
        if(hasBg)return true;
      }
    }catch(_){}
  }
  return false;
}
function clips(vw,vh){
  var top=0,bot=vh;
  var bars=document.querySelectorAll('header,nav,[class*="fixed"],[class*="sticky"]');
  for(var i=0;i<bars.length;i++){
    var el=bars[i];
    try{
      var cs=getComputedStyle(el);
      if(cs.position!=='fixed'&&cs.position!=='sticky')continue;
      if(cs.display==='none'||cs.visibility==='hidden')continue;
      var r=el.getBoundingClientRect();
      if(r.width<vw*0.75)continue;
      if(r.top<=4&&r.bottom>=34&&r.bottom<=115&&r.bottom>top)top=r.bottom;
      if(r.bottom>=vh-32&&r.top>=vh-130&&r.height>=34&&r.height<=115&&r.top<bot)bot=r.top;
    }catch(_){}
  }
  return {top:top,bot:bot};
}
function report(){
  st.raf=0;
  if(!st.on)return;
  var cur=location.pathname+location.search;
  if(cur!==st.route){
    if(!st.rt)st.rt=setTimeout(function(){if(st.on&&(location.pathname+location.search)!==st.route)postR({routeChanged:true});st.rt=0;},600);
    return;
  }else if(st.rt){clearTimeout(st.rt);st.rt=0;}
  checkVidSrc();
  pauseVids(true);
  var vw=window.innerWidth||document.documentElement.clientWidth||360;
  var vh=window.innerHeight||document.documentElement.clientHeight||640;
  if(hasModal(vw,vh)){postR({found:false,modal:true,vw:vw,vh:vh});return;}
  var box=findBox(vw);
  if(!box){postR({found:false,modal:false,vw:vw,vh:vh});return;}
  var r=box.getBoundingClientRect(),cl=clips(vw,vh);
  postR({found:true,modal:false,x:r.left,y:r.top,w:r.width,h:r.height,clipTop:cl.top,clipBottom:cl.bot,vw:vw,vh:vh});
}
function sched(){if(st.on&&!st.raf)st.raf=requestAnimationFrame(report);}
window.__alReportNow=report;
window.__alSetActiveUrl=function(u){st.lastUrl=u||'';};
window.__alStartTrack=function(u){
  if(window.__alStopTrack)window.__alStopTrack();
  st.on=true;st.lastEl=null;st.lastUrl=u||'';st.route=location.pathname+location.search;
  window.addEventListener('scroll',sched,true);
  window.addEventListener('resize',sched,true);
  try{st.mo=new MutationObserver(sched);st.mo.observe(document.body,{childList:true,subtree:true,attributes:true,attributeFilter:['src']});}catch(_){}
  st.iv=setInterval(sched,250);
  report();
};
window.__alStopTrack=function(){
  st.on=false;
  if(st.raf){cancelAnimationFrame(st.raf);st.raf=0;}
  if(st.iv){clearInterval(st.iv);st.iv=0;}
  if(st.rt){clearTimeout(st.rt);st.rt=0;}
  if(st.mo){try{st.mo.disconnect();}catch(_){}st.mo=null;}
  window.removeEventListener('scroll',sched,true);
  window.removeEventListener('resize',sched,true);
  st.lastEl=null;st.lastUrl='';
  pauseVids(false);
};
})();""";
    try { await _c.runJavaScript(js); } catch (_) {}
  }

  Future<void> _startSlotTracking() async {
    await _inject();
    final encUrl = jsonEncode(_activeData?.url ?? '');
    try { await _c.runJavaScript('if(window.__alStartTrack)window.__alStartTrack($encUrl);'); } catch (_) {}
  }

  double _toDouble(dynamic v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0.0);

  void _onRect(String raw) {
    if (!mounted || _activeData == null) return;
    try {
      final d = jsonDecode(raw);
      if (d is! Map) return;
      if (d['routeChanged'] == true) {
        _playerHandle.close?.call();
        return;
      }
      if (_playerFullscreen) return;
      final vw = _toDouble(d['vw']);
      final vh = _toDouble(d['vh']);
      final modal = d['modal'] == true;
      final found = d['found'] == true;
      if (!found || modal) {
        if (!_slotHidden) setState(() => _slotHidden = true);
        return;
      }
      final x = _toDouble(d['x']);
      final y = _toDouble(d['y']);
      final w = _toDouble(d['w']);
      final h = _toDouble(d['h']);
      if (w < 80 || h < 50) {
        if (!_slotHidden) setState(() => _slotHidden = true);
        return;
      }
      final ct = _toDouble(d['clipTop']);
      final rawCb = _toDouble(d['clipBottom']);
      final cb = rawCb > 0 ? rawCb : vh;
      if (!_slotHidden &&
          (_slotX - x).abs() < 0.5 &&
          (_slotY - y).abs() < 0.5 &&
          (_slotW - w).abs() < 0.5 &&
          (_slotH - h).abs() < 0.5 &&
          (_clipTop - ct).abs() < 0.5 &&
          (_clipBottom - cb).abs() < 0.5) {
        return;
      }
      setState(() {
        _slotHidden = false;
        _slotX = x;
        _slotY = y;
        _slotW = w;
        _slotH = h;
        _clipTop = ct;
        _clipBottom = cb;
        if (vw > 0) _viewW = vw;
        if (vh > 0) _viewH = vh;
      });
    } catch (_) {}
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
            d['headers'].forEach((k, v) {
              final ks = '$k'.trim(), vs = '$v'.trim();
              if (ks.isNotEmpty && vs.isNotEmpty) h[ks] = vs;
            });
          }
          final title = (d['title'] ?? '').toString().trim(), id = (d['id'] ?? d['episodeId'] ?? '').toString().trim();
          return LaunchData(
            url: u,
            title: title.isEmpty ? _urlTitle(u) : title,
            episodeId: id.isEmpty ? null : id,
            qualities: qs,
            subtitles: ss,
            startSeconds: st,
            headers: h,
          );
        }
      } catch (_) {
        return null;
      }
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
    if (!mounted) return;
    if (_activeData != null && _activeData!.url == data.url && _activeData!.episodeId == data.episodeId) {
      await _startSlotTracking();
      return;
    }
    final cur = _activeData;
    final merged = (cur != null && data.qualities.isEmpty && cur.qualities.isNotEmpty)
        ? LaunchData(
            url: data.url,
            title: data.title == _urlTitle(data.url) && cur.title.isNotEmpty ? cur.title : data.title,
            episodeId: data.episodeId ?? cur.episodeId,
            qualities: cur.qualities,
            subtitles: data.subtitles.isEmpty ? cur.subtitles : data.subtitles,
            startSeconds: data.startSeconds,
            headers: data.headers.isEmpty ? cur.headers : data.headers,
          )
        : data;
    setState(() {
      _activeData = merged;
      _slotHidden = false;
    });
    final encUrl = jsonEncode(merged.url);
    try { await _c.runJavaScript('if(window.__alSetActiveUrl)window.__alSetActiveUrl($encUrl);'); } catch (_) {}
    if (cur == null) {
      await _startSlotTracking();
    }
  }

  Future<void> _closePlayer(Map<String, dynamic> res) async {
    if (!mounted) return;
    try { await _c.runJavaScript('if(window.__alStopTrack)window.__alStopTrack();'); } catch (_) {}
    setState(() {
      _activeData = null;
      _playerFullscreen = false;
      _slotHidden = false;
      _slotW = 0;
      _slotH = 0;
    });
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations([]);
    final p = res['position'], d = res['duration'];
    if ((p is int && p > 0) || (d is int && d > 0)) {
      final enc = jsonEncode(res);
      try {
        await _c.runJavaScript('(function(){var d=$enc;window.dispatchEvent(new CustomEvent("animelife:native-progress",{detail:d}));if(typeof window.onNativePlayerProgress==="function")window.onNativePlayerProgress(d);})();');
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (_activeData != null) {
            if (_playerHandle.isLocked) {
              _playerHandle.flashUnlock?.call();
              return;
            }
            if (_playerFullscreen) {
              await _playerHandle.exitFullscreen?.call();
              return;
            }
            _playerHandle.close?.call();
            return;
          }
          if (await _c.canGoBack()) {
            await _c.goBack();
          } else if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          } else {
            SystemNavigator.pop();
          }
        },
        child: Scaffold(
          backgroundColor: const Color(0xFF0B0B0F),
          body: SafeArea(
            top: !_playerFullscreen,
            bottom: !_playerFullscreen,
            left: !_playerFullscreen,
            right: !_playerFullscreen,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final boxW = constraints.maxWidth;
                final boxH = constraints.maxHeight;
                final hasRect = _slotW >= 80 && _slotH >= 50;
                final sx = (hasRect && _viewW > 0) ? boxW / _viewW : 1.0;
                final sy = (hasRect && _viewH > 0) ? boxH / _viewH : 1.0;
                final fallbackW = (boxW - 32.0) > 0 ? (boxW - 32.0) : boxW;
                final left = hasRect ? _slotX * sx : 16.0;
                final top = hasRect ? _slotY * sy : 112.0;
                final width = hasRect ? _slotW * sx : fallbackW;
                final height = hasRect ? _slotH * sy : (width * 9.0 / 16.0);
                final clipTopPx = hasRect ? (_clipTop * sy).clamp(0.0, boxH).toDouble() : 0.0;
                final clipBottomPx = hasRect ? (_clipBottom * sy).clamp(clipTopPx, boxH).toDouble() : boxH;
                final clipH = (clipBottomPx - clipTopPx).clamp(0.0, boxH).toDouble();
                final hideInline = !_playerFullscreen &&
                    (_slotHidden || top + height <= clipTopPx + 1 || top >= clipBottomPx - 1);

                return Stack(children: [
                  WebViewWidget(controller: _c),
                  if (_loading)
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(color: Color(0xFFFF8A2B)),
                    ),
                  if (_err != null)
                    Positioned.fill(
                      child: Container(
                        color: const Color(0xFF0B0B0F),
                        padding: const EdgeInsets.all(20),
                        child: Center(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Text('Page load error: $_err', textAlign: TextAlign.center),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: () {
                                setState(() {
                                  _loading = true;
                                  _err = null;
                                });
                                _c.loadRequest(Uri.parse(_siteUrl));
                              },
                              child: const Text('Retry'),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  if (_activeData != null)
                    Positioned(
                      top: _playerFullscreen ? 0 : clipTopPx,
                      left: 0,
                      right: 0,
                      height: _playerFullscreen ? boxH : clipH,
                      child: ClipRect(
                        child: Stack(children: [
                          Positioned(
                            left: _playerFullscreen ? 0 : left,
                            top: _playerFullscreen ? 0 : (top - clipTopPx),
                            width: _playerFullscreen ? boxW : width,
                            height: _playerFullscreen ? boxH : height,
                            child: Offstage(
                              offstage: hideInline,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(_playerFullscreen ? 0 : 12),
                                child: NativePlayerScreen(
                                  key: _playerKey,
                                  data: _activeData!,
                                  inline: true,
                                  handle: _playerHandle,
                                  onFullscreenChanged: (fs) {
                                    if (!mounted) return;
                                    setState(() => _playerFullscreen = fs);
                                    if (!fs) {
                                      Future.delayed(const Duration(milliseconds: 350), () {
                                        if (mounted && _activeData != null && !_playerFullscreen) {
                                          _c.runJavaScript('if(window.__alReportNow)window.__alReportNow();').catchError((_) {});
                                        }
                                      });
                                    }
                                  },
                                  onClose: _closePlayer,
                                ),
                              ),
                            ),
                          ),
                        ]),
                      ),
                    ),
                ]);
              },
            ),
          ),
        ),
      );
}
// END MAIN
