class SourceSortOption {
  final String id;
  final String label;

  const SourceSortOption({
    required this.id,
    required this.label,
  });

  factory SourceSortOption.fromJson(Map<String, dynamic> json) {
    return SourceSortOption(
      id: json['id'] as String? ?? '',
      label: json['name'] as String? ?? json['label'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': label,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SourceSortOption && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

class MangaSource {
  final String id;
  final String name;
  final String? icon;
  final List<SourceSortOption>? supportedSorts;

  MangaSource({
    required this.id,
    required this.name,
    this.icon,
    this.supportedSorts,
  });

  factory MangaSource.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? '';
    List<SourceSortOption>? sorts;
    if (json['sorts'] is List) {
      sorts = (json['sorts'] as List)
          .map((item) => SourceSortOption.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
    }
    return MangaSource(
      id: id,
      name: json['name'] as String? ?? '',
      icon: json['icon'] as String?,
      supportedSorts: sorts ?? getSortOptionsForSource(id),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'icon': icon,
    if (supportedSorts != null)
      'sorts': supportedSorts!.map((s) => s.toJson()).toList(),
  };

  /// Returns the specific sort options supported by each backend source endpoint.
  static List<SourceSortOption> getSortOptionsForSource(String sourceId) {
    switch (sourceId.toLowerCase()) {
      case 'softkomik':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
        ];
      case 'komiku':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'new', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'trending', label: 'Trending'),
          SourceSortOption(id: 'az', label: 'A-Z'),
        ];
      case 'hwago':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'az', label: 'A-Z'),
        ];
      case 'doujindesu':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'oldest', label: 'Terlama'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
        ];
      case 'shinigami':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'oldest', label: 'Terlama'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
        ];
      case 'kiryuu':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'komiktap':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'westmanga':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'komikindo':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'apkomik':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'bacakomik':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'lumos':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'az', label: 'A-Z'),
        ];
      case 'holotoon':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'az', label: 'A-Z'),
        ];
      case 'pixhentai':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'indonesia', label: 'Indonesia'),
          SourceSortOption(id: 'english', label: 'English'),
        ];
      case 'ikiru':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'az', label: 'A-Z'),
        ];
      case 'hentaicrot':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
        ];
      case 'voratoon':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'az', label: 'A-Z'),
        ];
      case 'luvyaa':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Terpopuler'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'chapters', label: 'Chapter Terbanyak'),
          SourceSortOption(id: 'az', label: 'A-Z'),
        ];
      case 'crotpedia':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'mihentai':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'ainz':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'soulscans':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'komikstation':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'komikindoch':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'sasangeyou':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'kanzenin':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'mangasusuku':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'cgbum':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'oldest', label: 'Terlama'),
          SourceSortOption(id: 'popular', label: 'Populer'),
        ];
      case 'maid':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'natsu':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'komikremaja':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'shirodoujin':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'rating', label: 'Rating'),
        ];
      case 'mangapill':
        return const [
          SourceSortOption(id: 'latest', label: 'Chapter Terbaru'),
          SourceSortOption(id: 'newest', label: 'Manga Terbaru'),
        ];
      case 'fanfox':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
        ];
      case 'dojing':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'manhwaland':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Popular'),
          SourceSortOption(id: 'az', label: 'A-Z'),
        ];
      case 'sxkomik':
        return const [
          SourceSortOption(id: 'update', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
          SourceSortOption(id: 'rating', label: 'Rating'),
        ];
      case 'doujinku':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'komikmu':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'asmori':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),
        ];
      case 'cosmicscans':
        return const [
          SourceSortOption(id: 'update', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'added', label: 'Diperbarui'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'hatsu':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'rating', label: 'Rating'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      case 'mgkomik':
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'newest', label: 'Diperbarui'),    
          SourceSortOption(id: 'popular', label: 'Populer'),
          SourceSortOption(id: 'trending', label: 'Trending'),
          SourceSortOption(id: 'az', label: 'A-Z'),
          SourceSortOption(id: 'za', label: 'Z-A'),
        ];
      default:
        return const [
          SourceSortOption(id: 'latest', label: 'Terbaru'),
          SourceSortOption(id: 'popular', label: 'Populer'),
        ];
    }
  }

  /// Returns maximum number of selectable genres for the given source:
  /// - 1: Single-select only (radio button behavior)
  /// - >1: Multi-select up to the returned limit (checkbox behavior)
  static int getMaxSelectableGenres(String sourceId) {
    switch (sourceId.toLowerCase()) {
      case 'softkomik':
      case 'holotoon':
      case 'pixhentai':
      case 'hentaicrot':
      case 'ainz':
      case 'soulscans':
      case 'komikindoch':
      case 'fanfox':
      case 'kumapoi':
        return 1;
      case 'komiku':
        return 2;
      case 'westmanga':
      case 'ikiru':
      case 'bacakomik':
      case 'luvyaa':
      case 'crotpedia':
      case 'mihentai':
      case 'komikstation':
      case 'sasangeyou':
      case 'kanzenin':
      case 'mangasusuku':
      case 'cgbum':
      case 'maid':
      case 'natsu':
      case 'komikremaja':
      case 'shirodoujin':
      case 'mangapill':
      case 'dojing':
      case 'manhwaland':
      case 'sxkomik':
      case 'doujinku':
      case 'komikmu':
      case 'mgkomik':
        return 10;
      default:
        return 5;
    }
  }

  static List<Map<String, String>> getTypesForSource(String sourceId) {
    switch (sourceId.toLowerCase()) {
      case 'fanfox':
        return const [];
      case 'mangapill':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Novel', 'val': 'novel'},
          {'label': 'One-Shot', 'val': 'one-shot'},
          {'label': 'Doujinshi', 'val': 'doujinshi'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'OEL', 'val': 'oel'},
        ];
      case 'ainz':
      case 'soulscans':
      case 'komikstation':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
        ];
      case 'maid':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'Doujin', 'val': 'doujin'},
        ];
      case 'natsu':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'Comic', 'val': 'comic'},
          {'label': 'Novel', 'val': 'novel'},
        ];
      case 'komikremaja':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
        ];
      case 'shirodoujin':
        return const [
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Doujinshi', 'val': 'doujinshi'},
        ];
      case 'crotpedia':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Doujinshi', 'val': 'doujinshi'},
        ];
      case 'mihentai':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
        ];
      case 'sasangeyou':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'Comic', 'val': 'comic'},
          {'label': 'Game', 'val': 'game'},
        ];
      case 'doujindesu':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Doujinshi', 'val': 'doujinshi'},
        ];
      case 'kiryuu':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'Mangatoon', 'val': 'mangatoon'},
        ];
      case 'komiktap':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'Comic', 'val': 'comic'},
        ];
      case 'voratoon':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'Mangatoon', 'val': 'mangatoon'},
        ];
      case 'cgbum':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'Pornhwa', 'val': 'pornhwa'},
        ];
      case 'luvyaa':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
        ];
      case 'dojing':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'Doujinshi', 'val': 'doujinshi'},
        ];
      case 'manhwaland':
        return const [
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
        ];
      case 'sxkomik':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
        ];
      case 'doujinku':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'Doujinshi', 'val': 'doujinshi'},
        ];
      case 'komikmu':
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
          {'label': 'Doujinshi', 'val': 'doujinshi'},
        ];
      default:
        return const [
          {'label': 'Manga', 'val': 'manga'},
          {'label': 'Komik Korea (Manhwa)', 'val': 'manhwa'},
          {'label': 'Komik Mandarin (Manhua)', 'val': 'manhua'},
        ];
    }
  }

  /// Returns available `category` options for `latest` sort on sources that support it.
  static List<Map<String, String>> getLatestCategoriesForSource(String sourceId) {
    switch (sourceId.toLowerCase()) {
      case 'softkomik':
        return const [
          {'label': 'Semua', 'val': 'all'},
          {'label': 'Normal', 'val': 'normal'},
          {'label': 'Sensitive & NSFW', 'val': 'sensitive+nsfw'},
        ];
      default:
        return const [];
    }
  }

  static String formatCategoryLabel(String? category) {
    switch (category?.toLowerCase()) {
      case 'all':
        return 'Semua';
      case 'sensitive+nsfw':
      case 'sensitive':
      case 'nsfw':
        return 'Sensitive & NSFW';
      case 'normal':
      default:
        return 'Normal';
    }
  }

  static String formatTypeLabel(String? type) {
    if (type == null) return '';
    switch (type.toLowerCase()) {
      case 'manga':
        return 'Manga';
      case 'manhwa':
        return 'Komik Korea (Manhwa)';
      case 'manhua':
        return 'Komik Mandarin (Manhua)';
      case 'doujinshi':
        return 'Doujinshi';
      case 'comic':
        return 'Comic';
      case 'novel':
        return 'Novel';
      case 'mangatoon':
        return 'Mangatoon';
      case 'pornhwa':
        return 'Pornhwa';
      default:
        return type;
    }
  }

  /// Returns the primary website URL for the given source ID
  static String getBaseUrlForSource(String sourceId) {
    switch (sourceId.toLowerCase()) {
      case 'shinigami':
        return 'https://s2.shinigami.mx';
      case 'softkomik':
        return 'https://softkomik.app';
      case 'kiryuu':
        return 'https://v8.kiryuu.to';
      case 'komiku':
        return 'https://komiku.to';
      case 'hwago':
        return 'https://01.hwago.com';
      case 'doujindesu':
        return 'https://doujin.desu.xxx';
      case 'komiktap':
        return 'https://komiktap.info';
      case 'westmanga':
        return 'https://v1.westmanga.my';
      case 'komikindo':
        return 'https://komikindo.click';
      case 'apkomik':
        return 'https://01.apkomik.com';
      case 'bacakomik':
        return 'https://bacakomik.cx';
      case 'lumos':
        return 'https://01.lumosgg.top';
      case 'holotoon':
        return 'https://holodek.run';
      case 'pixhentai':
        return 'https://pixhentai.com';
      case 'ikiru':
        return 'https://v1.ikiru.ws';
      case 'hentaicrot':
        return 'https://hentaicrot.com';
      case 'voratoon':
        return 'https://14.voratoon.com';
      case 'luvyaa':
        return 'https://v7.luvyaa.co';
      case 'crotpedia':
        return 'https://crotpedia.net';
      case 'mihentai':
        return 'https://mihentai.net';
      case 'ainz':
        return 'https://v1.ainzscans.uk';
      case 'soulscans':
        return 'https://s2.soulscans.fit';
      case 'komikstation':
        return 'https://komikstation.org';
      case 'komikindoch':
        return 'https://komikindo.lat';
      case 'sasangeyou':
        return 'https://sasangeyou.net';
      case 'kanzenin':
        return 'https://kanzenin.info';
      case 'mangasusuku':
        return 'https://mangasusuku.com';
      case 'cgbum':
        return 'https://cgbum.com';
      case 'maid':
        return 'https://www.maid.my.id';
      case 'natsu':
        return 'https://natsu.one';
      case 'komikremaja':
        return 'https://komikremaja.art';
      case 'shirodoujin':
        return 'https://shirodoujin.com';
      case 'mangapill':
        return 'https://mangapill.com';
      case 'fanfox':
        return 'https://www.fanfox.net';
      case 'dojing':
        return 'https://dojing.net';
      case 'manhwaland':
        return 'https://link.manhwaland.land';
      case 'sxkomik':
        return 'https://www.sxkomik.art';
      case 'doujinku':
        return 'https://doujinku.org';
      case 'komikmu':
        return 'https://komikmu.top';
      case 'asmori':
        return 'https://asmori.my.id';
      case 'cosmicscans':
        return 'https://05.cosmicscans.to';
      case 'hatsu':
        return 'https://new.hatsu.to';
      default:
        return 'https://$sourceId.com';
    }
  }
}
