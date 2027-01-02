import 'package:cloud_firestore/cloud_firestore.dart';

class SeriesModel {
  final String id;
  final String title;
  final String synopsis;
  final String type;
  final String audio;
  final String studio;
  final String maturity;
  final int year;
  final String posterUrl;
  final String backdropUrl;
  final List<String> genres;
  final bool featured;
  final double rating;
  final int ratingCount;
  final int trendingRank;

  const SeriesModel({
    required this.id,
    required this.title,
    required this.synopsis,
    required this.type,
    required this.audio,
    required this.studio,
    required this.maturity,
    required this.year,
    required this.posterUrl,
    required this.backdropUrl,
    required this.genres,
    required this.featured,
    required this.rating,
    required this.ratingCount,
    required this.trendingRank,
  });

  factory SeriesModel.fromFirestore(DocumentSnapshot> doc) {
    final data = doc.data() ?? {};
    return SeriesModel(
      id: (data['id'] ?? doc.id).toString(),
      title: (data['title'] ?? '').toString(),
      synopsis: (data['synopsis'] ?? '').toString(),
      type: (data['type'] ?? 'anime').toString(),
      audio: (data['audio'] ?? '').toString(),
      studio: (data['studio'] ?? '').toString(),
      maturity: (data['maturity'] ?? '').toString(),
      year: (data['year'] is num) ? (data['year'] as num).toInt() : 0,
      posterUrl: (data['posterUrl'] ?? '').toString(),
      backdropUrl: (data['backdropUrl'] ?? '').toString(),
      genres: (data['genres'] is List)
          ? (data['genres'] as List).map((e) => e.toString()).toList()
          : const [],
      featured: data['featured'] == true,
      rating: (data['rating'] is num) ? (data['rating'] as num).toDouble() : 0.0,
      ratingCount: (data['ratingCount'] is num) ? (data['ratingCount'] as num).toInt() : 0,
      trendingRank: (data['trendingRank'] is num) ? (data['trendingRank'] as num).toInt() : 999,
    );
  }
}

class EpisodeModel {
  final String id;
  final String seriesId;
  final String title;
  final String synopsis;
  final int season;
  final int number;
  final int duration;
  final String streamType;
  final String videoUrl;
  final String thumbnailUrl;

  const EpisodeModel({
    required this.id,
    required this.seriesId,
    required this.title,
    required this.synopsis,
    required this.season,
    required this.number,
    required this.duration,
    required this.streamType,
    required this.videoUrl,
    required this.thumbnailUrl,
  });

  factory EpisodeModel.fromFirestore(DocumentSnapshot> doc) {
    final data = doc.data() ?? {};
    return EpisodeModel(
      id: (data['id'] ?? doc.id).toString(),
      seriesId: (data['seriesId'] ?? '').toString(),
      title: (data['title'] ?? '').toString(),
      synopsis: (data['synopsis'] ?? '').toString(),
      season: (data['season'] is num) ? (data['season'] as num).toInt() : 1,
      number: (data['number'] is num) ? (data['number'] as num).toInt() : 1,
      duration: (data['duration'] is num) ? (data['duration'] as num).toInt() : 0,
      streamType: (data['streamType'] ?? '').toString(),
      videoUrl: (data['videoUrl'] ?? '').toString(),
      thumbnailUrl: (data['thumbnailUrl'] ?? '').toString(),
    );
  }
}

