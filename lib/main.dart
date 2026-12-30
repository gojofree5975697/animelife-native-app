import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  String? initError;
  try {
    await Firebase.initializeApp();
  } catch (e) {
    initError = e.toString();
  }
  runApp(AnimeLifeApp(initError: initError));
}

class AnimeLifeApp extends StatelessWidget {
  final String? initError;

  const AnimeLifeApp({super.key, this.initError});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AnimeLife',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: initError != null
          ? Scaffold(
              appBar: AppBar(title: const Text('AnimeLife')),
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('Firebase Error: $initError'),
                ),
              ),
            )
          : const AnimeHomeScreen(),
    );
  }
}

class AnimeHomeScreen extends StatelessWidget {
  const AnimeHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final stream = FirebaseFirestore.instanceFor(
      app: Firebase.app(),
      databaseId: 'animelife-db',
    ).collection('episodes').snapshots();

    return Scaffold(
      appBar: AppBar(title: const Text('AnimeLife')),
      body: StreamBuilder(
        stream: stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Firestore Error: ${snapshot.error}'),
              ),
            );
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final docs = snapshot.data?.docs ?? [];
          if (docs.isEmpty) {
            return const Center(
              child: Text('Episodes collection empty ga undi'),
            );
          }
          return ListView.builder(
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data();
              final title =
                  (data['title'] ?? data['id'] ?? 'Untitled').toString();
              final videoUrl = (data['videoUrl'] ?? '').toString();
              final season = data['season'];
              final number = data['number'];
              final epLabel = (season != null && number != null)
                  ? 'S$season E$number'
                  : '';
              final streamType =
                  (data['streamType'] ?? '').toString().toUpperCase();
              final parts = [
                if (epLabel.isNotEmpty) epLabel,
                if (streamType.isNotEmpty) streamType,
              ];
              final subtitleText = videoUrl.isEmpty
                  ? 'No video URL'
                  : (parts.isEmpty ? 'Tap to play' : parts.join(' - '));
              return ListTile(
                title: Text(title),
                subtitle: Text(subtitleText),
                trailing: const Icon(Icons.play_arrow),
                onTap: videoUrl.isEmpty
                    ? null
                    : () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                NativePlayerScreen(title: title, url: videoUrl),
                          ),
                        );
                      },
              );
            },
          );
        },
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

  @override
  void initState() {
    super.initState();
    _player = Player();
    _controller = VideoController(_player);
    _player.open(Media(widget.url));
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: Video(controller: _controller),
      ),
    );
  }
}
