import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/anime_model.dart';

class HomeScreen extends StatefulWidget {
  final ValueChanged<SeriesModel> onSeriesTap;
  final VoidCallback? onOpenAdmin;

  const HomeScreen({
    super.key,
    required this.onSeriesTap,
    this.onOpenAdmin,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const Color _bg = Color(0xFF0A0A0E);
  static const Color _card = Color(0xFF15151C);
  static const Color _accent = Color(0xFFFF8A2B);

  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: StreamBuilder<QuerySnapshot>>(
          stream: FirebaseFirestore.instance.collection('series').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: CircularProgressIndicator(color: _accent),
              );
            }
            if (snapshot.hasError) {
              return Center(
                child: Text(
                  'Error loading catalog: ${snapshot.error}',
                  style: const TextStyle(color: Colors.white70),
                  textAlign: TextAlign.center,
                ),
              );
            }

            final allSeries = (snapshot.data?.docs ?? [])
                .map((d) => SeriesModel.fromFirestore(d))
                .toList();

            final filtered = _query.isEmpty
                ? allSeries
                : allSeries
                    .where((s) =>
                        s.title.toLowerCase().contains(_query.toLowerCase()))
                    .toList();

            final featuredList = allSeries.where((s) => s.featured).toList();
            final spotlight = featuredList.isNotEmpty
                ? featuredList.first
                : (allSeries.isNotEmpty ? allSeries.first : null);

            final trending = List<SeriesModel>.from(allSeries)
              ..sort((a, b) => a.trendingRank.compareTo(b.trendingRank));

            final movies = allSeries
                .where((s) => s.type.toLowerCase().contains('movie'))
                .toList();

            final seriesOnly = allSeries
                .where((s) => !s.type.toLowerCase().contains('movie'))
                .toList();

            return CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _buildHeader()),
                if (_query.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.all(14),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        childAspectRatio: 0.65,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 12,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (ctx, i) => _buildPosterCard(filtered[i]),
                        childCount: filtered.length,
                      ),
                    ),
                  )
                else ...[
                  if (spotlight != null)
                    SliverToBoxAdapter(child: _buildSpotlight(spotlight)),
                  if (trending.isNotEmpty)
                    SliverToBoxAdapter(
                        child: _buildRail(
                            'Trending Now', trending.take(12).toList())),
                  if (seriesOnly.isNotEmpty)
                    SliverToBoxAdapter(
                        child: _buildRail('Anime Series', seriesOnly)),
                  if (movies.isNotEmpty)
                    SliverToBoxAdapter(child: _buildRail('Movies', movies)),
                  const SliverToBoxAdapter(child: SizedBox(height: 28)),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        children: [
          Row(
            children: [
              const Text(
                'ANIME',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
              const Text(
                'LIFE',
                style: TextStyle(
                  color: _accent,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
              const Spacer(),
              if (widget.onOpenAdmin != null)
                IconButton(
                  onPressed: widget.onOpenAdmin,
                  icon: const Icon(Icons.admin_panel_settings_outlined,
                      color: Colors.white70),
                  tooltip: 'Admin / Web',
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _query = v.trim()),
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Search anime or movies...',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 14),
              prefixIcon: const Icon(Icons.search, color: Colors.white54),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, color: Colors.white54),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: _card,
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpotlight(SeriesModel item) {
    final img = item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl;
    return GestureDetector(
      onTap: () => widget.onSeriesTap(item),
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 4, 14, 18),
        height: 210,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: _card,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (img.isNotEmpty)
              CachedNetworkImage(
                imageUrl: img,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => const ColoredBox(color: _card),
              ),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withOpacity(0.88),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'SPOTLIGHT',
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (item.genres.isNotEmpty)
                    Text(
                      item.genres.take(3).join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRail(String title, List<SeriesModel> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
          child: Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        SizedBox(
          height: 195,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) => SizedBox(
              width: 118,
              child: _buildPosterCard(items[i]),
            ),
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }
  Widget _buildPosterCard(SeriesModel item) {
    return GestureDetector(
      onTap: () => widget.onSeriesTap(item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: item.posterUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: item.posterUrl,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      placeholder: (_, __) => const ColoredBox(color: _card),
                      errorWidget: (_, __, ___) => const ColoredBox(
                        color: _card,
                        child: Icon(Icons.broken_image, color: Colors.white24),
                      ),
                    )
                  : const ColoredBox(
                      color: _card,
                      child: Center(
                        child: Icon(Icons.movie_outlined, color: Colors.white24),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

