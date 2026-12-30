import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await Firebase.initializeApp();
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
      home: const AnimeHomeScreen(),
    );
  }
}

class AnimeHomeScreen extends StatelessWidget {
  const AnimeHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final stream = FirebaseFirestore.instance.collection('anime').snapshots();

    return Scaffold(
      appBar: AppBar(title: const Text('AnimeLife')),
            body: StreamBuilder(
              
        stream: stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final docs = snapshot.data?.docs ?? [];
          if (docs.isEmpty) {
            return const Center(
              child: Text('Firestore lo anime collection check cheyi'),
            );
          }
          return ListView.builder(
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data();
              final title =
                  (data['title'] ?? data['name'] ?? 'Untitled').toString();
              final videoUrl =
                  (data['videoUrl'] ?? data['url'] ?? '').toString();
              return ListTile(
                title: Text(title),
                subtitle: Text(
                  videoUrl.isEmpty
                      ? 'No video URL'
                      : 'Tap to play (.mkv / HEVC)',
                ),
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
