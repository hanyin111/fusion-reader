import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/models.dart';
import '../services/local_library.dart';
import '../services/offline_cache.dart';
import '../services/sources.dart';
import '../services/storage.dart';
import '../services/reading_marks.dart';
import '../widgets/reading_marks_sheet.dart';
import '../widgets/media_card.dart';
import '../widgets/comments_button.dart';
import '../widgets/source_image.dart';
import '../widgets/cache_selection_dialog.dart';
import 'author_search_page.dart';
import 'manga_reader.dart';
import 'novel_reader.dart';
import 'video_player_page.dart';

class DetailPage extends StatefulWidget {
  final MediaItem item;
  const DetailPage({super.key, required this.item});

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  MediaDetail? _detail;
  String? _error;
  int _groupIndex = 0;
  bool _descExpanded = false;

  MediaItem get _displayItem => MediaItem(
    package: widget.item.package,
    type: widget.item.type,
    title: _detail?.title.isNotEmpty == true
        ? _detail!.title
        : widget.item.title,
    url: widget.item.url,
    cover: _detail?.cover.isNotEmpty == true
        ? _detail!.cover
        : widget.item.cover,
    update: widget.item.update,
  ).mergeClassification(Storage.classifyItem(widget.item));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    // Show downloaded directories immediately, before a network timeout.
    final cached = OfflineCache.readDetail(widget.item);
    if (cached != null) _applyDetail(cached);
    try {
      await Storage.recordVisit(widget.item);
      final detail = await Sources.detail(widget.item);
      if (!mounted) return;
      _applyDetail(detail);
      await Storage.recordVisit(_displayItem);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  void _applyDetail(MediaDetail detail) {
    final history = Storage.historyOf(widget.item.key);
    var selected = _groupIndex.clamp(
      0,
      detail.episodes.isEmpty ? 0 : detail.episodes.length - 1,
    );
    if (history != null) {
      final preferred = history.groupIndex;
      if (preferred >= 0 &&
          preferred < detail.episodes.length &&
          detail.episodes[preferred].urls.any(
            (episode) => episode.url == history.episodeUrl,
          )) {
        selected = preferred;
      } else {
        final match = detail.episodes.indexWhere(
          (group) =>
              group.urls.any((episode) => episode.url == history.episodeUrl),
        );
        if (match >= 0) selected = match;
      }
    }
    setState(() {
      _detail = detail;
      _groupIndex = selected;
    });
  }

  Future<void> _showMarks(MediaEpisodeGroup group) async {
    final mark = await ReadingMarksSheet.show(context, widget.item, group);
    if (!mounted) return;
    setState(() {});
    if (mark == null) return;
    final groups = _detail!.episodes;
    if (_groupIndex >= groups.length) return;
    final index = groups[_groupIndex].urls.indexWhere((e) => e.url == mark.url);
    if (index >= 0) await _openEpisode(index, mark: mark);
  }

  Future<void> _openEpisode(int episodeIndex, {ReadingSpot? mark}) async {
    final detail = _detail!;
    final group = detail.episodes[_groupIndex];
    final item = _displayItem;
    Widget page;
    switch (item.type) {
      case MediaType.manga:
        page = MangaReaderPage(
          initialPage: mark?.block,
          item: item,
          group: group,
          groupIndex: _groupIndex,
          index: episodeIndex,
        );
      case MediaType.novel:
        page = NovelReaderPage(
          initialSpot: mark,
          item: item,
          group: group,
          groupIndex: _groupIndex,
          index: episodeIndex,
        );
      case MediaType.anime:
        page = VideoPlayerPage(
          item: item,
          group: group,
          groupIndex: _groupIndex,
          index: episodeIndex,
        );
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() {});
  }

  /// Per-episode cache control: download, show progress, or drop the copy.
  Widget _cacheButton(MediaEpisode ep) {
    // Locally imported media is already on disk — caching it would duplicate it.
    if (LocalLibrary.isLocal(widget.item.package)) {
      return const SizedBox.shrink();
    }

    return ListenableBuilder(
      listenable: OfflineCache.instance,
      builder: (context, _) {
        final key = OfflineCache.keyOf(widget.item.package, ep.url);
        final progress = OfflineCache.instance.progressOf(key);

        if (progress != null) {
          return IconButton(
            tooltip:
                '${progress.label}  ${(progress.fraction * 100).round()}% · 点击取消',
            icon: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                value: progress.fraction == 0 ? null : progress.fraction,
              ),
            ),
            onPressed: () => OfflineCache.instance.cancel(key),
          );
        }

        if (OfflineCache.has(widget.item.package, ep.url)) {
          return IconButton(
            tooltip: '已缓存，点击删除',
            icon: Icon(
              Icons.download_done,
              size: 20,
              color: Theme.of(context).colorScheme.primary,
            ),
            onPressed: () => OfflineCache.remove(widget.item.package, ep.url),
          );
        }

        return IconButton(
          tooltip: '缓存到本地',
          icon: const Icon(Icons.download_outlined, size: 20),
          onPressed: () async {
            try {
              await OfflineCache.instance.download(
                _displayItem,
                ep,
                detail: _detail,
              );
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text('缓存失败: $e')));
              }
            }
          },
        );
      },
    );
  }

  /// Queue every episode in the current group, skipping cached ones.
  Future<void> _cacheSelection(MediaEpisodeGroup group) async {
    final history = Storage.historyOf(widget.item.key);
    final current = group.urls.indexWhere(
      (episode) => episode.url == history?.episodeUrl,
    );
    final selected = await showDialog<List<MediaEpisode>>(
      context: context,
      builder: (_) => CacheSelectionDialog(
        group: group,
        initialChapter: current < 0 ? 1 : current + 1,
      ),
    );
    if (!mounted || selected == null) return;
    final added = OfflineCache.instance.enqueueAll(
      _displayItem,
      selected,
      detail: _detail,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added == 0 ? '所选章节已缓存或已在列表中' : '已加入 $added 项，离开目录页后会继续缓存',
        ),
      ),
    );
  }

  Future<void> _cacheAll(MediaEpisodeGroup group) async {
    final pending = group.urls
        .where((e) => !OfflineCache.has(widget.item.package, e.url))
        .toList();
    if (pending.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('本组内容都已缓存')));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('缓存全部'),
        content: Text('将缓存 ${pending.length} 项内容，可能占用较多空间和流量。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('开始'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final added = OfflineCache.instance.enqueueAll(
      _displayItem,
      pending,
      detail: _detail,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(added == 0 ? '内容已在缓存列表中' : '已加入 $added 项，离开目录页后会继续缓存'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final detail = _detail;
    final sourceName = Sources.displayName(item.package);
    final local = LocalLibrary.isLocal(item.package);

    return Scaffold(
      appBar: AppBar(
        title: Text(detail?.title ?? item.title),
        actions: [
          ValueListenableBuilder(
            valueListenable: Storage.favoritesBox.listenable(),
            builder: (context, box, _) {
              final fav = Storage.isFavorite(item.key);
              return IconButton(
                tooltip: local
                    ? (fav ? '取消收藏' : '收藏')
                    : (fav ? '从书架移除' : '加入书架'),
                icon: Icon(
                  fav ? Icons.favorite : Icons.favorite_border,
                  color: fav ? Colors.redAccent : null,
                ),
                onPressed: () => Storage.toggleFavorite(_displayItem),
              );
            },
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '加载失败\n$_error',
                    textAlign: TextAlign.center,
                    maxLines: 8,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: const Text('重试')),
                ],
              ),
            )
          : detail == null
          ? const Center(child: CircularProgressIndicator())
          : _buildDetail(detail, sourceName),
    );
  }

  Widget _buildDetail(MediaDetail detail, String sourceName) {
    final history = Storage.historyOf(widget.item.key);
    final group = detail.episodes.isEmpty ? null : detail.episodes[_groupIndex];
    final showMarks = group != null && widget.item.type != MediaType.anime;
    final marked = showMarks
        ? ReadingMarks(widget.item, group).read().map((e) => e.url).toSet()
        : const <String>{};

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 120,
                    height: 170,
                    child: SourceImage(
                      url: detail.cover.isEmpty
                          ? widget.item.cover
                          : detail.cover,
                      package: widget.item.package,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        detail.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (detail.authors.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Text('作者：'),
                              for (final author in detail.authors)
                                if (widget.item.type != MediaType.anime &&
                                    !LocalLibrary.isLocal(widget.item.package))
                                  TextButton(
                                    onPressed: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => AuthorSearchPage(
                                          item: widget.item,
                                          author: author,
                                        ),
                                      ),
                                    ),
                                    child: Text(author.name),
                                  )
                                else
                                  Text(author.name),
                            ],
                          ),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          Chip(
                            label: Text(
                              widget.item.type.label,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white,
                              ),
                            ),
                            backgroundColor: typeColor(widget.item.type),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                          ),
                          Chip(
                            label: Text(
                              sourceName,
                              style: const TextStyle(fontSize: 12),
                            ),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (group != null)
                        FilledButton.icon(
                          icon: const Icon(Icons.play_arrow),
                          label: Text(
                            history == null
                                ? '开始${widget.item.type == MediaType.anime ? '观看' : '阅读'}'
                                : '继续: ${history.episodeName}',
                          ),
                          onPressed: () {
                            var idx = 0;
                            if (history != null) {
                              final match = group.urls.indexWhere(
                                (episode) => episode.url == history.episodeUrl,
                              );
                              if (match >= 0) idx = match;
                            }
                            _openEpisode(idx);
                          },
                        ),
                      if (Sources.commentScope(widget.item) ==
                          CommentScope.work)
                        CommentsButton(item: widget.item, showLabel: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (detail.descriptionWithoutAuthor.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: InkWell(
                onTap: () => setState(() => _descExpanded = !_descExpanded),
                child: Text(
                  detail.descriptionWithoutAuthor,
                  maxLines: _descExpanded ? null : 3,
                  overflow: _descExpanded ? null : TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  '共 ${group?.urls.length ?? 0} 个章节/剧集',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (showMarks)
                  TextButton.icon(
                    icon: const Icon(Icons.bookmarks_outlined, size: 18),
                    label: const Text('章节书签'),
                    onPressed: () => _showMarks(group),
                  ),
                if (group != null &&
                    group.urls.isNotEmpty &&
                    !LocalLibrary.isLocal(widget.item.package))
                  TextButton.icon(
                    icon: const Icon(Icons.playlist_add, size: 18),
                    label: const Text('自定义缓存'),
                    onPressed: () => _cacheSelection(group),
                  ),
                if (group != null && !LocalLibrary.isLocal(widget.item.package))
                  TextButton.icon(
                    icon: const Icon(
                      Icons.download_for_offline_outlined,
                      size: 18,
                    ),
                    label: const Text('缓存全部'),
                    onPressed: () => _cacheAll(group),
                  ),
                if (detail.episodes.length > 1)
                  SizedBox(
                    width: 160,
                    child: DropdownButton<int>(
                      isExpanded: true,
                      value: _groupIndex,
                      items: [
                        for (var i = 0; i < detail.episodes.length; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text(
                              detail.episodes[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _groupIndex = v ?? 0),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (group != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList.builder(
              itemCount: group.urls.length,
              itemBuilder: (context, i) {
                final ep = group.urls[i];
                final isLast = history?.episodeUrl == ep.url;
                return ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  title: Text(
                    ep.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isLast
                          ? Theme.of(context).colorScheme.primary
                          : null,
                      fontWeight: isLast ? FontWeight.bold : null,
                    ),
                  ),
                  leading: marked.contains(ep.url)
                      ? const Icon(
                          Icons.bookmark,
                          size: 18,
                          semanticLabel: '已添加书签',
                        )
                      : isLast
                      ? const Icon(Icons.history, size: 18)
                      : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (Sources.commentScope(widget.item) ==
                          CommentScope.chapter)
                        CommentsButton(item: widget.item, episode: ep),
                      _cacheButton(ep),
                    ],
                  ),
                  onTap: () => _openEpisode(i),
                );
              },
            ),
          ),
      ],
    );
  }
}
