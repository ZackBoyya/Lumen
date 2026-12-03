import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/playlist.dart';
import '../../core/theme/app_theme.dart';
import '../../data/repositories/repository_providers.dart';
import 'explore_detail_screen.dart';

final moodsGenresSectionsProvider =
    FutureProvider<List<HomeSection>>((ref) async {
  final sections = await ref
      .watch(musicRepositoryProvider)
      .getBrowseSections('FEmusic_moods_and_genres');
  if (sections.isNotEmpty) return sections;
  return _fallbackMoodsGenresSections;
});

const _fallbackMoodsGenresSections = <HomeSection>[
  HomeSection(
    title: 'Moods & moments',
    items: [
      BrowseItem(
        id: 'search:Chill',
        title: 'Chill',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFA5B4FC,
      ),
      BrowseItem(
        id: 'search:Commute',
        title: 'Commute',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFFACC15,
      ),
      BrowseItem(
        id: 'search:Energize',
        title: 'Energize',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFFDE047,
      ),
      BrowseItem(
        id: 'search:Feel good',
        title: 'Feel good',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF4ADE80,
      ),
      BrowseItem(
        id: 'search:Focus',
        title: 'Focus',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF94A3B8,
      ),
      BrowseItem(
        id: 'search:Gaming',
        title: 'Gaming',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF64748B,
      ),
      BrowseItem(
        id: 'search:Party',
        title: 'Party',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFC084FC,
      ),
      BrowseItem(
        id: 'search:Romance',
        title: 'Romance',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFEF4444,
      ),
      BrowseItem(
        id: 'search:Sad',
        title: 'Sad',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF9CA3AF,
      ),
      BrowseItem(
        id: 'search:Sleep',
        title: 'Sleep',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFA855F7,
      ),
      BrowseItem(
        id: 'search:Workout',
        title: 'Workout',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFFB923C,
      ),
    ],
  ),
  HomeSection(
    title: 'Genres',
    items: [
      BrowseItem(
        id: 'search:African',
        title: 'African',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF22C55E,
      ),
      BrowseItem(
        id: 'search:Arabic',
        title: 'Arabic',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFEA580C,
      ),
      BrowseItem(
        id: 'search:Blues',
        title: 'Blues',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF3B82F6,
      ),
      BrowseItem(
        id: 'search:Bollywood & Indian',
        title: 'Bollywood & Indian',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFA855F7,
      ),
      BrowseItem(
        id: 'search:Classical',
        title: 'Classical',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFCBD5E1,
      ),
      BrowseItem(
        id: 'search:Country & Americana',
        title: 'Country & Americana',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF2563EB,
      ),
      BrowseItem(
        id: 'search:Dance & electronic',
        title: 'Dance & electronic',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF06B6D4,
      ),
      BrowseItem(
        id: 'search:Decades',
        title: 'Decades',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF86EFAC,
      ),
      BrowseItem(
        id: 'search:Folk & acoustic',
        title: 'Folk & acoustic',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF16A34A,
      ),
      BrowseItem(
        id: 'search:Hip-hop',
        title: 'Hip-hop',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFEA580C,
      ),
      BrowseItem(
        id: 'search:Indie & alternative',
        title: 'Indie & alternative',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF9CA3AF,
      ),
      BrowseItem(
        id: 'search:Indonesian',
        title: 'Indonesian',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFDC2626,
      ),
      BrowseItem(
        id: 'search:J-Pop',
        title: 'J-Pop',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFE879F9,
      ),
      BrowseItem(
        id: 'search:Jazz',
        title: 'Jazz',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFA5B4FC,
      ),
      BrowseItem(
        id: 'search:K-Pop',
        title: 'K-Pop',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFC084FC,
      ),
      BrowseItem(
        id: 'search:Latin',
        title: 'Latin',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFFACC15,
      ),
      BrowseItem(
        id: 'search:Malaysian',
        title: 'Malaysian',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFEF4444,
      ),
      BrowseItem(
        id: 'search:Mandopop & cantopop',
        title: 'Mandopop & cantopop',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFFB7185,
      ),
      BrowseItem(
        id: 'search:Metal',
        title: 'Metal',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF64748B,
      ),
      BrowseItem(
        id: 'search:Pop',
        title: 'Pop',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFF472B6,
      ),
      BrowseItem(
        id: 'search:R&B & soul',
        title: 'R&B & soul',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFF8B5CF6,
      ),
      BrowseItem(
        id: 'search:Reggae & caribbean',
        title: 'Reggae & caribbean',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFFDE047,
      ),
      BrowseItem(
        id: 'search:Rock',
        title: 'Rock',
        subtitle: '',
        artworkUrl: '',
        type: BrowseItemType.playlist,
        accentColorValue: 0xFFEF4444,
      ),
    ],
  ),
];

/// Dedicated Moods & genres page matching YouTube Music's layout.
class MoodsGenresScreen extends ConsumerWidget {
  const MoodsGenresScreen({super.key, this.onCategorySelected});

  final ValueChanged<String>? onCategorySelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sectionsAsync = ref.watch(moodsGenresSectionsProvider);

    return Scaffold(
      backgroundColor: LumenColors.obsidian,
      appBar: AppBar(
        backgroundColor: LumenColors.obsidian,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Moods & genres',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
      ),
      body: sectionsAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: LumenColors.accent),
        ),
        error: (_, _) => _buildSections(context, ref, _fallbackMoodsGenresSections),
        data: (sections) => _buildSections(context, ref, sections),
      ),
    );
  }

  Widget _buildSections(
    BuildContext context,
    WidgetRef ref,
    List<HomeSection> sections,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 140),
      children: [
        for (final section in sections) ...[
          if (section.items.isNotEmpty) ...[
            Text(
              section.title,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 3.2,
              ),
              itemCount: section.items.length,
              itemBuilder: (context, index) {
                final item = section.items[index];
                final color = item.accentColorValue != null
                    ? Color(item.accentColorValue! | 0xFF000000)
                    : LumenColors.accent;
                return GestureDetector(
                  onTap: () {
                    if (item.id.startsWith('search:')) {
                      Navigator.of(context).pop();
                      onCategorySelected?.call(item.title);
                    } else {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ExploreDetailScreen(
                            title: item.title,
                            browseId: item.id,
                            browseParams: item.browseParams,
                          ),
                        ),
                      );
                    }
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: LumenColors.surfaceElevated.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Row(
                      children: [
                        Container(
                          width: 5,
                          height: double.infinity,
                          color: color,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              height: 1.15,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 28),
          ],
        ],
      ],
    );
  }
}
