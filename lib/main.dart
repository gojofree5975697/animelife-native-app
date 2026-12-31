import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:webview_flutter/webview_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const AnimeLifeApp());
}

class AnimeLifeApp extends StatelessWidget {
  const AnimeLifeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AnimeLife',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const AnimeLifeWebScreen(),
    );
  }
}

class _QualityOption {
  final String label;
  final String url;

  const _QualityOption({required this.label, required this.url});
}

class _SubtitleOption {
  final String label;
  final String? lang;
  final String url;

  const _SubtitleOption({
    required this.label,
    required this.url,
    this.lang,
  });
}

class _NativeLaunchData {
  final String url;
  final String title;
  final String? episodeId;
  final List<_QualityOption> qualities;
  final List<_SubtitleOption> subtitles;
  final int startSeconds;
  final Map<String, String> headers;

  const _NativeLaunchData({
    required this.url,
    required this.title,
    this.episodeId,
    this.qualities = const [],
    this.subtitles = const [],
    this.startSeconds = 0,
    this.headers = const {},
  });
}

class AnimeLifeWebScreen extends StatefulWidget {
  const AnimeLifeWebScreen({super.key});

  @override
  State<AnimeLifeWebScreen> createState() => _AnimeLifeWebScreenState();
}

class _AnimeLifeWebScreenState extends State<AnimeLifeWebScreen> {
  static const String _siteUrl = 'https://animelife-ind.cloud.run';

  late final WebViewController _controller;
  bool _isLoading = true;
  bool _playerOpen = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B0B0F))
      ..addJavaScriptChannel(
        'NativePlayer',
        onMessageReceived: (JavaScriptMessage message) {
          _handleNativeMessage(message.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (String url) {
            if (!mounted) return;
            setState(() {
              _isLoading = true;
              _errorText = null;
            });
          },
          onPageFinished: (String url) {
            if (!mounted) return;
            setState(() {
              _isLoading = false;
            });
            _injectBridge();
          },
          onWebResourceError: (WebResourceError error) {
            if (!mounted || error.isForMainFrame != true) return;
            setState(() {
              _isLoading = false;
              _errorText = error.description;
            });
          },
          onNavigationRequest: (NavigationRequest request) {
            final extracted = _extractExternalPlayerUrl(request.url);
            if (extracted != null) {
              _openNativePlayer(
                _NativeLaunchData(
                  url: extracted,
                  title: _titleFromUrl(extracted),
                ),
              );
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(Uri.parse(_siteUrl));
  }

  Future<void> _injectBridge() async {
    const js = r'''
(function() {
  if (window.__animeLifeBridgeInstalled) return;
  window.__animeLifeBridgeInstalled = true;

  function sendUrl(raw) {
    if (!raw || typeof raw !== 'string') return;
    if (window.NativePlayer && window.NativePlayer.postMessage) {
      window.NativePlayer.postMessage(raw);
    }
  }

  function isPlayerLink(u) {
    if (!u || typeof u !== 'string') return false;
    var l = u.toLowerCase();
    if (l.indexOf('vlc://') === 0 || l.indexOf('vlc-x-callback://') === 0) {
      return true;
    }
    if (l.indexOf('intent://') === 0) {
      return l.indexOf('mxtech') !== -1 ||
          l.indexOf('videolan') !== -1 ||
          l.indexOf('mpv') !== -1 ||
          l.indexOf('type=video') !== -1 ||
          /\.(mkv|mp4|m3u8|webm|mov|avi|ts)(\?|#|;|$)/.test(l);
    }
    if (l.indexOf('http://') === 0 || l.indexOf('https://') === 0) {
      var clean = l.split('?')[0].split('#')[0];
      return /\.(mkv|mp4|m3u8|webm|mov|avi|ts)$/.test(clean);
    }
    return false;
  }

  var lastSent = '';
  document.addEventListener('error', function(e) {
    var el = e.target;
    if (!el || el.tagName !== 'VIDEO') return;
    var src = el.currentSrc || el.src || '';
    if (!src || src.indexOf('http') !== 0) return;
    if (src.indexOf('youtube.com') !== -1 || src.indexOf('youtu.be') !== -1) return;
    if (src === lastSent) return;
    lastSent = src;
    setTimeout(function() { lastSent = ''; }, 3000);
    sendUrl(src);
  }, true);

  document.addEventListener('click', function(e) {
    var el = e.target;
    while (el && el.tagName !== 'A') {
      el = el.parentElement;
    }
    if (!el || el.hasAttribute('download')) return;
    var href = el.getAttribute('href') || el.href || '';
    var lower = href.toLowerCase();
    if (lower.indexOf('vlc://') === 0 ||
        lower.indexOf('vlc-x-callback://') === 0 ||
        (lower.indexOf('intent://') === 0 &&
          (lower.indexOf('mxtech') !== -1 ||
           lower.indexOf('videolan') !== -1 ||
           lower.indexOf('mpv') !== -1 ||
           lower.indexOf('type=video') !== -1 ||
           /\.(mkv|mp4|m3u8|webm|mov|avi|ts)(\?|#|;|$)/.test(lower)))) {
      e.preventDefault();
      sendUrl(href);
    }
  }, true);

  var origOpen = window.open;
  if (typeof origOpen === 'function') {
    window.open = function(url) {
      if (isPlayerLink(url)) {
        sendUrl(url);
        return null;
      }
      return origOpen.apply(this, arguments);
    };
  }
})();
''';
    try {
      await _controller.runJavaScript(js);
    } catch (_) {}
  }

  void _handleNativeMessage(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    final data = _parseLaunchData(trimmed);
    if (data == null) {
      if (mounted && _isYouTubeUrl(trimmed)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('YouTube videos web player lone play avuthayi'),
          ),
        );
      }
      return;
    }
    if (_isYouTubeUrl(data.url)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('YouTube videos web player lone play avuthayi'),
          ),
        );
      }
      return;
    }
    _openNativePlayer(data);
  }

  _NativeLaunchData? _parseLaunchData(String raw) {
    if (raw.startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final rawUrl = (decoded['url'] ?? '').toString().trim();
          final url = _extractExternalPlayerUrl(rawUrl) ?? rawUrl;
          if (!_isHttpUrl(url)) return null;

          final rawTitle = (decoded['title'] ?? '').toString().trim();
          final rawId = (decoded['id'] ?? decoded['episodeId'] ?? '')
              .toString()
              .trim();

          final qualities = <_QualityOption>[];
          final rawQualities = decoded['qualities'];
          if (rawQualities is List) {
            for (final item in rawQualities) {
              if (item is Map) {
                final qUrl = (item['url'] ?? '').toString().trim();
                final qLabel =
                    (item['label'] ?? item['name'] ?? '').toString().trim();
                if (_isHttpUrl(qUrl) && !_isYouTubeUrl(qUrl)) {
                  qualities.add(
                    _QualityOption(
                      label: qLabel.isEmpty ? 'Default' : qLabel,
                      url: qUrl,
                    ),
                  );
                }
              }
            }
          }

          final subtitles = <_SubtitleOption>[];
          final rawSubs = decoded['subtitles'];
          if (rawSubs is List) {
            for (final item in rawSubs) {
              if (item is Map) {
                final sUrl = (item['url'] ?? '').toString().trim();
                final sLabel = (item['label'] ?? '').toString().trim();
                final sLang =
                    (item['lang'] ?? item['language'] ?? '').toString().trim();
                if (_isHttpUrl(sUrl)) {
                  subtitles.add(
                    _SubtitleOption(
                      label: sLabel.isEmpty
                          ? (sLang.isEmpty ? 'Subtitle' : sLang.toUpperCase())
                          : sLabel,
                      lang: sLang.isEmpty ? null : sLang,
                      url: sUrl,
                    ),
                  );
                }
              }
            }
          }

          final rawStart = decoded['startSeconds'];
          int startSeconds = 0;
          if (rawStart is num) {
            startSeconds = rawStart.toInt();
          } else if (rawStart != null) {
            startSeconds = int.tryParse(rawStart.toString()) ?? 0;
          }
          if (startSeconds < 0) startSeconds = 0;

          final headers = <String, String>{};
          final rawHeaders = decoded['headers'];
          if (rawHeaders is Map) {
            rawHeaders.forEach((key, value) {
              final k = key.toString().trim();
              final v = value.toString().trim();
              if (k.isNotEmpty && v.isNotEmpty) {
                headers[k] = v;
              }
            });
          }

          return _NativeLaunchData(
            url: url,
            title: rawTitle.isEmpty ? _titleFromUrl(url) : rawTitle,
            episodeId: rawId.isEmpty ? null : rawId,
            qualities: qualities,
            subtitles: subtitles,
            startSeconds: startSeconds,
            headers: headers,
          );
        }
      } catch (_) {
        return null;
      }
    }

    final candidate = _extractExternalPlayerUrl(raw) ?? raw;
    if (!_isHttpUrl(candidate)) return null;
    return _NativeLaunchData(
      url: candidate,
      title: _titleFromUrl(candidate),
    );
  }

  bool _isHttpUrl(String url) {
    final lower = url.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  bool _isYouTubeUrl(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host.contains('youtube.com') ||
        host.contains('youtu.be') ||
        host.contains('youtube-nocookie.com');
  }

  bool _isDirectVideoUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    final path = uri.path.toLowerCase();
    return path.endsWith('.mkv') ||
        path.endsWith('.mp4') ||
        path.endsWith('.m3u8') ||
        path.endsWith('.webm') ||
        path.endsWith('.mov') ||
        path.endsWith('.avi') ||
        path.endsWith('.ts');
  }

  String? _extractExternalPlayerUrl(String raw) {
    final clean = raw.trim();
    final lower = clean.toLowerCase();

    if (lower.startsWith('vlc://')) {
      final rest = clean.substring(6).trim();
      if (rest.isEmpty) return null;
      return _isHttpUrl(rest) ? rest : 'https://$rest';
    }

    if (lower.startsWith('vlc-x-callback://')) {
      final target = Uri.tryParse(clean)?.queryParameters['url']?.trim();
      if (target != null && _isHttpUrl(target)) return target;
      return null;
    }

    if (lower.startsWith('intent://')) {
      final afterIntent = clean.substring(9);
      final hashIdx = afterIntent.indexOf('#Intent;');
      if (hashIdx != -1) {
        final target = afterIntent.substring(0, hashIdx);
        final extras = afterIntent.substring(hashIdx + 8);
        final lowerExtras = extras.toLowerCase();
        final schemeMatch =
            RegExp(r'(?:^|;)scheme=([^;]+)', caseSensitive: false)
                .firstMatch(extras);
        final scheme = (schemeMatch?.group(1) ?? 'https').trim().toLowerCase();
        if (scheme != 'http' && scheme != 'https') return null;
        final candidate = _isHttpUrl(target) ? target : '$scheme://$target';
        final isVideoIntent = lowerExtras.contains('mxtech') ||
            lowerExtras.contains('videolan') ||
            lowerExtras.contains('mpv') ||
            lowerExtras.contains('type=video') ||
            _isDirectVideoUrl(candidate);
        if (isVideoIntent) return candidate;
      }
      return null;
    }

    if (_isDirectVideoUrl(clean)) return clean;
    return null;
  }

  String _titleFromUrl(String url) {
    final segments = Uri.tryParse(url)?.pathSegments ?? [];
    if (segments.isEmpty) return 'AnimeLife Player';
    final last = Uri.decodeComponent(segments.last).trim();
    return last.isEmpty ? 'AnimeLife Player' : last;
  }

  void _reload() {
    setState(() {
      _isLoading = true;
      _errorText = null;
    });
    _controller.loadRequest(Uri.parse(_siteUrl));
  }

  Future<void> _openNativePlayer(_NativeLaunchData data) async {
    if (!mounted || _playerOpen) return;
    _playerOpen = true;
    try {
      final result = await Navigator.push>(
        context,
        MaterialPageRoute(
          builder: (_) => NativePlayerScreen(data: data),
        ),
      );
      if (result != null && mounted) {
        await _sendProgressToWeb(result);
      }
    } finally {
      _playerOpen = false;
    }
  }

  Future<void> _sendProgressToWeb(Map<String, dynamic> progress) async {
    final pos = progress['position'];
    final dur = progress['duration'];
    final posSec = pos is int ? pos : 0;
    final durSec = dur is int ? dur : 0;
    if (posSec <= 0 && durSec <= 0) return;
    final encoded = jsonEncode(progress);
    try {
      await _controller.runJavaScript(
        '(function(){var d=$encoded;'
        'window.dispatchEvent(new CustomEvent("animelife:native-progress",{detail:d}));'
        'if(typeof window.onNativePlayerProgress==="function"){window.onNativePlayerProgress(d);}'
        '})();',
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) return;
        if (await _controller.canGoBack()) {
          await _controller.goBack();
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0B0F),
        body: SafeArea(
          child: Stack(
            children: [
              WebViewWidget(controller: _controller),
              if (_isLoading)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(
                    color: Color(0xFFFF8A2B),
                  ),
                ),
              if (_errorText != null)
                Positioned.fill(
                  child: Container(
                    color: const Color(0xFF0B0B0F),
                    padding: const EdgeInsets.all(20),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Page load error: $_errorText',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: _reload,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class NativePlayerScreen extends StatefulWidget {
  final _NativeLaunchData data;

  const NativePlayerScreen({super.key, required this.data});

  @override
  State<NativePlayerScreen> createState() => _NativePlayerScreenState();
}

class _NativePlayerScreenState extends State<NativePlayerScreen> {
  static const List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  late final Player _player;
  late final VideoController _controller;

  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<Duration>? _bufferSub;
  StreamSubscription<bool>? _bufferingSub;
  StreamSubscription<double>? _rateSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<Track>? _trackSub;

  Timer? _hideTimer;
  late String _activeUrl;
  Duration? _pendingSeek;
  bool _closing = false;

  bool _playing = true;
  bool _isBuffering = true;
  bool _isDragging = false;
  bool _showControls = true;
  double _dragMs = 0;
  double _rate = 1.0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;
  String? _error;
  BoxFit _videoFit = BoxFit.contain;

  List<AudioTrack> _audioTracks = const [];
  List<SubtitleTrack> _subtitleTracks = const [];
  AudioTrack? _activeAudio;
  SubtitleTrack? _activeSubtitle;
  String? _activeExtSubUrl;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    _activeUrl = widget.data.url;
    _player = Player();
    _controller = VideoController(_player);

    _playingSub = _player.stream.playing.listen((bool playing) {
      if (!mounted) return;
      setState(() {
        _playing = playing;
      });
      if (playing) {
        _restartHideTimer();
      } else {
        _hideTimer?.cancel();
      }
    });

    _positionSub = _player.stream.position.listen((Duration pos) {
      if (!mounted || _isDragging) return;
      setState(() {
        _position = pos;
      });
    });

    _durationSub = _player.stream.duration.listen((Duration dur) {
      if (!mounted) return;
      setState(() {
        _duration = dur;
      });
      if (dur > Duration.zero && _pendingSeek != null) {
        final target = _pendingSeek!;
        _pendingSeek = null;
        if (target < dur) {
          _player.seek(target);
        }
      }
    });

    _bufferSub = _player.stream.buffer.listen((Duration buf) {
      if (!mounted) return;
      setState(() {
        _buffered = buf;
      });
    });

    _bufferingSub = _player.stream.buffering.listen((bool buffering) {
      if (!mounted) return;
      setState(() {
        _isBuffering = buffering;
      });
    });

    _rateSub = _player.stream.rate.listen((double rate) {
      if (!mounted) return;
      setState(() {
        _rate = rate;
      });
    });

    _errorSub = _player.stream.error.listen((String message) {
      if (!mounted) return;
      setState(() {
        _error = message;
        _isBuffering = false;
        _showControls = true;
      });
    });

    _tracksSub = _player.stream.tracks.listen((Tracks tracks) {
      if (!mounted) return;
      setState(() {
        _audioTracks = tracks.audio
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
        _subtitleTracks = tracks.subtitle
            .where((t) => t.id != 'auto' && t.id != 'no')
            .toList();
      });
    });

    _trackSub = _player.stream.track.listen((Track track) {
      if (!mounted) return;
      setState(() {
        _activeAudio
