import 'dart:async';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/local_library.dart';
import '../services/novel_search.dart';
import '../services/offline_cache.dart';

class NovelSearchPage extends StatefulWidget {
  final MediaItem item;
  final MediaEpisodeGroup group;
  final int index;
  final NovelWatch watch;
  final String query;
  const NovelSearchPage({
    super.key,
    required this.item,
    required this.group,
    required this.index,
    required this.watch,
    this.query = '',
  });
  @override
  State<NovelSearchPage> createState() => _NovelSearchPageState();
}

class _NovelSearchPageState extends State<NovelSearchPage> {
  late final input = TextEditingController(text: widget.query);
  late final local = LocalLibrary.isLocal(widget.item.package);
  bool all = false, busy = false, limited = false;
  int generation = 0, scanned = 0, failed = 0;
  final hits = <NovelMatch>[];
  Timer? debounce;
  static const limit = 500;

  @override
  void initState() {
    super.initState();
    if (widget.query.isNotEmpty) _schedule();
  }

  @override
  void dispose() {
    generation++;
    debounce?.cancel();
    input.dispose();
    super.dispose();
  }

  void _schedule() {
    debounce?.cancel();
    final id = ++generation;
    final query = input.text.trim();
    setState(() {
      hits.clear();
      limited = false;
      scanned = failed = 0;
      busy = query.isNotEmpty;
    });
    if (busy) {
      debounce = Timer(
        const Duration(milliseconds: 240),
        () => _search(id, query),
      );
    }
  }

  Future<void> _search(int id, String query) async {
    final pattern = RegExp(
      RegExp.escape(query),
      caseSensitive: false,
      unicode: true,
    );
    final read = LocalLibrary.novelSearchReader(widget.item.url);
    final chapters = widget.group.urls;
    final elapsed = Stopwatch()..start();
    for (var i = 0; i < chapters.length; i++) {
      if (id != generation) return;
      if (!all && i != widget.index) continue;
      final chapter = chapters[i];
      try {
        final NovelWatch watch;
        if (i == widget.index) {
          watch = widget.watch;
        } else if (local) {
          final blocks = await read(chapter.url);
          if (id != generation) return;
          watch = NovelWatch.fromJson({'content': blocks});
        } else {
          final raw = OfflineCache.read(widget.item.package, chapter.url);
          if (raw == null) continue;
          watch = NovelWatch.fromJson(raw);
        }
        scanned++;
        for (final hit in NovelMatch.find(chapter, watch, pattern)) {
          if (hits.length >= limit) {
            limited = true;
            break;
          }
          hits.add(hit);
        }
        if (limited) break;
      } catch (_) {
        if (id != generation) return;
        failed++;
      }
      if (elapsed.elapsedMilliseconds >= 12) {
        setState(() {});
        await Future<void>.delayed(const Duration(milliseconds: 1));
        elapsed.reset();
      }
    }
    if (id == generation) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final empty = input.text.trim().isEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('搜索正文')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: TextField(
                    autofocus: true,
                    controller: input,
                    onChanged: (_) => _schedule(),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: '输入关键词',
                      prefixIcon: const Icon(Icons.search),
                      border: const OutlineInputBorder(),
                      suffixIcon: empty
                          ? null
                          : IconButton(
                              tooltip: '清空',
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                input.clear();
                                _schedule();
                              },
                            ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('当前章'),
                        selected: !all,
                        onSelected: (_) {
                          all = false;
                          _schedule();
                        },
                      ),
                      ChoiceChip(
                        label: Text(local ? '全书' : '当前章及缓存'),
                        selected: all,
                        onSelected: (_) {
                          all = true;
                          _schedule();
                        },
                      ),
                    ],
                  ),
                ),
                if (busy) const LinearProgressIndicator(minHeight: 2),
                if (!empty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      '已查 $scanned 章 · ${limited ? "仅显示前 $limit" : hits.length} 处${failed == 0 ? "" : " · $failed 章读取失败"}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                Expanded(
                  child: hits.isEmpty
                      ? Center(
                          child: Text(
                            empty
                                ? '搜索关键词，点击结果可回到原文'
                                : busy
                                ? '正在查找…'
                                : '未找到匹配内容',
                          ),
                        )
                      : ListView.separated(
                          key: ValueKey(generation),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: hits.length,
                          separatorBuilder: (_, _) => const Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                          ),
                          itemBuilder: (context, i) {
                            final hit = hits[i];
                            return ListTile(
                              title: Text(
                                hit.spot.chapter,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelLarge
                                    ?.copyWith(color: colors.primary),
                              ),
                              subtitle: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(text: hit.before),
                                    TextSpan(
                                      text: hit.match,
                                      style: TextStyle(
                                        backgroundColor:
                                            colors.primaryContainer,
                                        color: colors.onPrimaryContainer,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    TextSpan(text: hit.after),
                                  ],
                                ),
                                style: Theme.of(context).textTheme.bodyLarge,
                              ),
                              onTap: () => Navigator.pop(context, hit.spot),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
