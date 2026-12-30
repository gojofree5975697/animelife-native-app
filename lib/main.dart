import 'dart:async';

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
          final url = message.message.trim();
          _openNativePlayer(url, title: _titleFromUrl(url));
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
            final url = request.url;
            if (_isDirectVideoUrl(url)) {
              _openNativePlayer(url, title: _titleFromUrl(url));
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
    if (window.NativePlayer && window.NativePlayer.postMessage) {
      window.NativePlayer.postMessage(src);
    }
  }, true);
})();
''';
    try {
      await _controller.runJavaScript(js);
    } catch (_) {}
  }

  void _reload() {
    setState(() {
      _isLoading = true;
      _errorText = null;
    });
    _controller.loadRequest(Uri.parse(_siteUrl));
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

  String _titleFromUrl(String url) {
    final segments = Uri.tryParse(url)?.pathSegments ?? [];
    if (segments.isEmpty) return 'AnimeLife Player';
    final last = segments.last.trim();
    return last.isEmpty ? 'AnimeLife Player' : last;
  }

  void _openNativePlayer(String url, {String title = 'AnimeLife Player'}) {
    if (!mounted || _playerOpen) return;
    final clean = url.trim();
    if (!clean.startsWith('http://') && !clean.startsWith('https://')) return;
    _playerOpen = true;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => NativePlayerScreen(title: title, url: clean),
      ),
    ).whenComplete(() {
      _playerOpen = false;
    });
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
                  child: LinearProgressIndicator(),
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
  final String title;
  final String url;

  const NativePlayerScreen({
    super.key,
    required this.title,
    required this.url,
  });

  @override
  State<NativePlayerScreen> createState() => _NativePlayerScreenState();
}

class _NativePlayerScreenState extends State<NativePlayerScreen> {
  late final Player _player;
  late final VideoController _controller;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _bufferSub;
  String? _error;
  bool _isBuffering = true;

  @override
  void initState() {
    super.initState();
    _player = Player();
    _controller = VideoController(_player);
    _errorSub = _player.stream.error.listen((String message) {
      if (!mounted) return;
      setState(() {
        _error = message;
        _isBuffering = false;
      });
    });
    _bufferSub = _player.stream.buffering.listen((bool buffering) {
      if (!mounted) return;
      setState(() {
        _isBuffering = buffering;
      });
    });
    _player.open(Media(widget.url));
  }

  @override
  void dispose() {
    _errorSub?.cancel();
    _bufferSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Stack(
        children: [
          Center(child: Video(controller: _controller)),
          if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Player Error: $_error',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else if (_isBuffering)
            const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }
}
