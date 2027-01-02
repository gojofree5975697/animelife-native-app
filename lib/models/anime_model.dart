import 'package:cloud_firestore/cloud_firestore.dart';

class SeriesModel {
  final String id;
  final String title;
  final String synopsis;
  final String posterUrl;
  final String backdropUrl;
  final List<String> genres;
  final String type;
  final String audio;
  final String maturity;
  final int year;
  final double rating;
  final bool featured;
  final int trendingRank;

  const SeriesModel({
    required this.id,
    required this.title,
    this.synopsis = '',
    this.posterUrl = '',
    this.backdropUrl = '',
    this.genres = const [],
    this.type = 'series',
    this.audio = '',
    this.maturity = '',
    this.year = 0,
    this.rating = 0.0,
    this.featured = false,
    this.trendingRank = 999,
  });

  factory SeriesModel.fromFirestore(DocumentSnapshot doc) {
    final raw = doc.data();
    final Map data = raw is Map ? raw : const {};
    final rawGenres = data['genres'];
    final genresList = rawGenres is List
        ? rawGenres.map((e) => e.toString()).toList()
        : <String>[];

    return SeriesModel(
      id: (data['id'] ?? doc.id).toString(),
      title: (data['title'] ?? '').toString(),
      synopsis: (data['synopsis'] ?? data['description'] ?? '').toString(),
      posterUrl: (data['posterUrl'] ?? data['poster'] ?? '').toString(),
      backdropUrl: (data['backdropUrl'] ?? data['backdrop'] ?? '').toString(),
      genres: genresList,
      type: (data['type'] ?? 'series').toString(),
      audio: (data['audio'] ?? '').toString(),
      maturity: (data['maturity'] ?? '').toString(),
      year: int.tryParse('${data['year'] ?? 0}') ?? 0,
      rating: double.tryParse('${data['rating'] ?? 0}') ?? 0.0,
      featured: data['featured'] == true,
      trendingRank: int.tryParse('${data['trendingRank'] ?? 999}') ?? 999,
    );
  }
}

class EpisodeModel {
  final String id;
  final String seriesId;
  final int season;
  final int number;
  final String title;
  final String videoUrl;
  final String thumbnailUrl;
  final int duration;

  const EpisodeModel({
    required this.id,
    required this.seriesId,
    this.season = 1,
    this.number = 1,
    this.title = '',
    this.videoUrl = '',
    this.thumbnailUrl = '',
    this.duration = 0,
  });

  factory EpisodeModel.fromFirestore(DocumentSnapshot doc) {
    final raw = doc.data();
    final Map data = raw is Map ? raw : const {};
    return EpisodeModel(
      id: (data['id'] ?? doc.id).toString(),
      seriesId: (data['seriesId'] ?? '').toString(),
      season: int.tryParse('${data['season'] ?? 1}') ?? 1,
      number: int.tryParse('${data['number'] ?? data['episodeNumber'] ?? 1}') ?? 1,
      title: (data['title'] ?? '').toString(),
      videoUrl: (data['videoUrl'] ?? data['url'] ?? '').toString(),
      thumbnailUrl: (data['thumbnailUrl'] ?? data['thumbnail'] ?? '').toString(),
      duration: int.tryParse('${data['duration'] ?? 0}') ?? 0,
    );
  }
}
