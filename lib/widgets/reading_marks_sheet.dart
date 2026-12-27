import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/reading_marks.dart';

class ReadingMarksSheet extends StatefulWidget {
  final ReadingMarks store;
  final MediaEpisodeGroup group;
  final ReadingSpot? current;

  const ReadingMarksSheet._(this.store, this.group, this.current);

  static Future<ReadingSpot?> show(
    BuildContext context,
    MediaItem item,
    MediaEpisodeGroup group, {
    ReadingSpot? current,
  }) {
    return showModalBottomSheet<ReadingSpot>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) =>
          ReadingMarksSheet._(ReadingMarks(item, group), group, current),
    );
  }

  @override
  State<ReadingMarksSheet> createState() => _ReadingMarksSheetState();
}

class _ReadingMarksSheetState extends State<ReadingMarksSheet> {
  late final marks = widget.store.read();
  late final chapters = {for (final e in widget.group.urls) e.url: e.name};
  bool saving = false;
  String? error;

  Future<void> _update(ReadingSpot mark, {required bool add}) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    final next = [
      if (add) mark,
      ...marks.where((other) => !mark.samePlace(other)),
    ];
    try {
      await widget.store.save(next);
      if (!mounted) return;
      setState(() {
        marks
          ..clear()
          ..addAll(next);
        saving = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = '保存书签失败，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.current;
    final saved = current != null && marks.any(current.samePlace);
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .58,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '章节书签 · ${marks.length}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (current != null)
                    FilledButton.tonalIcon(
                      icon: Icon(
                        saved
                            ? Icons.bookmark_added
                            : Icons.bookmark_add_outlined,
                      ),
                      label: Text(saved ? '已添加' : '添加当前位置'),
                      onPressed: saving || saved
                          ? null
                          : () => _update(current, add: true),
                    ),
                ],
              ),
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const Divider(height: 1),
            Expanded(
              child: marks.isEmpty
                  ? const Center(child: Text('暂无书签，在阅读页可添加当前位置'))
                  : ListView.builder(
                      itemCount: marks.length,
                      itemBuilder: (context, index) {
                        final mark = marks[index];
                        final name = chapters[mark.url];
                        return ListTile(
                          title: Text(
                            name ?? mark.chapter,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            name == null ? '当前目录已找不到这一章' : mark.preview,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: name == null || saving
                              ? null
                              : () => Navigator.pop(context, mark),
                          trailing: IconButton(
                            tooltip: '删除书签',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: saving
                                ? null
                                : () => _update(mark, add: false),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
