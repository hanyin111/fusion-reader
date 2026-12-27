import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../models/models.dart';
import 'storage.dart';

/// The URL survives catalogue reordering. Block 0 is the novel title or the
/// first page of a comic. A search selection is never persisted as a highlight.
class ReadingSpot {
  final String url;
  final String chapter;
  final int block;
  final int offset;
  final String preview;
  final int matchLength;

  const ReadingSpot({
    required this.url,
    required this.chapter,
    required this.block,
    this.offset = 0,
    this.preview = '',
    this.matchLength = 0,
  });

  bool samePlace(ReadingSpot other) =>
      url == other.url && block == other.block && offset == other.offset;

  Map<String, dynamic> toJson() => {
    'url': url,
    'chapter': chapter,
    'block': block,
    'offset': offset,
    'preview': preview,
  };

  factory ReadingSpot.fromJson(Map map) => ReadingSpot(
    url: map['url'],
    chapter: map['chapter'],
    block: map['block'],
    offset: map['offset'],
    preview: map['preview'],
  );
}

class ReadingMarks {
  final String _key;

  ReadingMarks(MediaItem item, MediaEpisodeGroup group)
    : _key =
          'bookmarks:${sha256.convert(utf8.encode(jsonEncode([item.key, group.title])))}';

  List<ReadingSpot> read() {
    final values = Storage.setting(_key);
    return values is List
        ? values.whereType<Map>().map(ReadingSpot.fromJson).toList()
        : [];
  }

  Future<void> save(List<ReadingSpot> marks) => marks.isEmpty
      ? Storage.settingsBox.delete(_key)
      : Storage.setSetting(_key, marks.map((mark) => mark.toJson()).toList());
}
