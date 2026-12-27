import 'dart:math' as math;
import '../models/models.dart';
import 'reading_marks.dart';

String excerpt(String text, int start, int end) {
  start = start.clamp(0, text.length);
  end = end.clamp(start, text.length);
  if (start > 0 &&
      start < text.length &&
      (text.codeUnitAt(start) & 0xfc00) == 0xdc00) {
    start--;
  }
  if (end > 0 &&
      end < text.length &&
      (text.codeUnitAt(end) & 0xfc00) == 0xdc00) {
    end++;
  }
  return text.substring(start, end);
}

class NovelMatch {
  final ReadingSpot spot;
  final String before;
  final String match;
  final String after;
  const NovelMatch(this.spot, this.before, this.match, this.after);

  static Iterable<NovelMatch> find(
    MediaEpisode episode,
    NovelWatch watch,
    RegExp pattern,
  ) sync* {
    final blocks = watch.blocks;
    for (var i = 0; i < blocks.length; i++) {
      final text = blocks[i].text;
      if (text.isEmpty) continue;
      for (final hit in pattern.allMatches(text)) {
        if (hit.end == hit.start) continue;
        var before = excerpt(text, hit.start - 28, hit.start);
        var after = excerpt(text, hit.end, hit.end + 36);
        if (hit.start > 28) {
          before = '…$before';
        } else if (i > 0 &&
            before.length < 14 &&
            blocks[i - 1].text.isNotEmpty) {
          final prev = blocks[i - 1].text;
          before = '${excerpt(prev, prev.length - 18, prev.length)} $before';
        }
        if (text.length - hit.end > 36) {
          after = '$after…';
        } else if (i + 1 < blocks.length &&
            after.length < 16 &&
            blocks[i + 1].text.isNotEmpty) {
          after = '$after ${excerpt(blocks[i + 1].text, 0, 24)}';
        }
        yield NovelMatch(
          ReadingSpot(
            url: episode.url,
            chapter: episode.name,
            block: i + 1,
            offset: hit.start,
            matchLength: hit.end - hit.start,
            preview: hit.group(0)!,
          ),
          before,
          hit.group(0)!,
          after,
        );
      }
    }
  }
}

/// Intersect the selection with the rendered fragment. Text on the next
/// page may continue a match that began at the bottom of this one.
({int from, int to})? highlightRange(
  ReadingSpot? spot,
  int block,
  int start,
  int length,
) {
  if (spot == null || spot.block != block || spot.matchLength <= 0) return null;
  final from = math.max(0, spot.offset - start);
  final to = math.min(length, spot.offset + spot.matchLength - start);
  return from < to ? (from: from, to: to) : null;
}
