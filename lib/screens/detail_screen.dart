import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/anime_model.dart';

class DetailScreen extends StatefulWidget {
  final SeriesModel series;
  final void Function(EpisodeModel episode, SeriesModel series) onPlayEpisode;
  final void Function(EpisodeModel episode)? onDownloadEpisode;

  const DetailScreen({
    super.key,
    required this.series,
    required this.onPlayEpisode,
    this.onDownloadEpisode,
  });

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  static const Color _bg = Color(0xFF0A0A0E);
  static const Color _card = Color(0xFF15151C);
  static const Color _accent = Color(0xFFFF8A2B);

  int _selectedSeason = 1;

  @override
  Widget build(BuildContext context) {
    final s = widget.series;
    final banner = s.backdropUrl.isNotEmpty ? s.backdropUrl : s.posterUrl;

    return Scaffold(
      backgroundColor: _bg,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            backgroundColor: _bg,
            expandedHeight: 240,
            pinned: true,
            iconTheme: const IconThemeData(color: Colors.white),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (banner.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: banner,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) =>
                          const ColoredBox(color: _card),
                    ),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withOpacity(0.25),
                          _bg,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (s.year > 0) _chip('${s.year}'),
                      if (s.maturity.isNotEmpty) _chip(s.maturity),
                      if (s.audio.isNotEmpty) _chip(s.audio),
                      if (s.rating > 0)
                        _chip('★ ${s.rating.toStringAsFixed(1)}', accent: true),
                    ],
                  ),
                  if (s.genres.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      s.genres.join(' • '),
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  if (s.synopsis.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      s.synopsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  const Text(
                    'Episodes',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
          StreamBuilder<QuerySnapshot>>(
            stream: FirebaseFirestore.instance
                .collection('episodes')
                .where('seriesId', isEqualTo: s.id)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: CircularProgressIndicator(color: _accent),
                    ),
                  ),
                );
              }
              if (snapshot.hasError) {
                return SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Error loading episodes: ${snapshot.error}',
                      style: const TextStyle(color: Colors.white60),
                    ),
                  ),
                );
              }

              final allEpisodes = (snapshot.data?.docs ?? [])
                  .map((d) => EpisodeModel.fromFirestore(d))
                  .toList()
                ..sort((a, b) {
                  final sc = a.season.compareTo(b.season);
                  return sc != 0 ? sc : a.number.compareTo(b.number);
                });

              if (allEpisodes.isEmpty) {
                return const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'No episodes added yet.',
                        style: TextStyle(color: Colors.white54),
                      ),
                    ),
                  ),
                );
              }

              final seasons = allEpisodes.map((e) => e.season).toSet().toList()
                ..sort();
              if (!seasons.contains(_selectedSeason)) {
                _selectedSeason = seasons.first;
              }

              final visible = allEpisodes
                  .where((e) => e.season == _selectedSeason)
                  .toList();

              return SliverList(
                delegate: SliverChildListDelegate([
                  if (seasons.length > 1)
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: seasons.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final sn = seasons[i];
                          final active = sn == _selectedSeason;
                          return ChoiceChip(
                            label: Text('Season $sn'),
                            selected: active,
                            selectedColor: _accent,
                            backgroundColor: _card,
                            labelStyle: TextStyle(
                              color: active ? Colors.black : Colors.white70,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                            onSelected: (_) =>
                                setState(() => _selectedSeason = sn),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 8),
                  ...visible.map((ep) => _buildEpisodeTile(ep)),
                  const SizedBox(height: 28),
                ]),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _chip(String text, {bool accent = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accent ? _accent.withOpacity(0.18) : _card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: accent ? _accent.withOpacity(0.5) : Colors.white12,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: accent ? _accent : Colors.white70,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildEpisodeTile(EpisodeModel ep) {
    final thumb = ep.thumbnailUrl.isNotEmpty
        ? ep.thumbnailUrl
        : widget.series.backdropUrl;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => widget.onPlayEpisode(ep, widget.series),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 112,
                  height: 66,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (thumb.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: thumb,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) =>
                              const ColoredBox(color: Colors.black26),
                        )
                      else
                        const ColoredBox(color: Colors.black26),
                      const Center(
                        child: Icon(
                          Icons.play_circle_fill,
                          color: _accent,
                          size: 32,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'S${ep.season} • EP ${ep.number}',
                      style: const TextStyle(
                        color: _accent,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ep.title.isNotEmpty ? ep.title : 'Episode ${ep.number}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (ep.duration > 0) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${(ep.duration / 60).round()} min',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.onDownloadEpisode != null && ep.videoUrl.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.download_rounded,
                      color: Colors.white70),
                  tooltip: 'Download',
                  onPressed: () => widget.onDownloadEpisode!(ep),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
