import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fusion_reader/models/models.dart';
import 'package:fusion_reader/models/reader_settings.dart';
import 'package:fusion_reader/pages/novel_reader.dart';
import 'package:fusion_reader/pages/novel_search_page.dart';
import 'package:fusion_reader/services/offline_cache.dart';
import 'package:fusion_reader/services/local_library.dart';
import 'package:fusion_reader/services/novel_search.dart';
import 'package:fusion_reader/services/reading_marks.dart';
import 'package:fusion_reader/services/storage.dart';
import 'package:fusion_reader/widgets/novel_paged_view.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'manga_reader_zoom_test.dart' show TestPaths;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('literal match, context, cross-page highlights and image offsets', () {
    const watch = NovelWatch(
      blocks: [
        NovelBlock.image('A+'),
        NovelBlock.text('上一句'),
        NovelBlock.text('😀a+和A+'),
        NovelBlock.text('下一句'),
      ],
    );
    final hits = NovelMatch.find(
      const MediaEpisode(name: '一', url: '1'),
      watch,
      RegExp(RegExp.escape('A+'), caseSensitive: false),
    ).toList();
    expect(hits.length, 2);
    expect(hits.first.spot.block, 3);
    expect(hits.first.spot.offset, 2);
    expect(hits.first.before, contains('上一句'));
    expect(hits.last.after, contains('下一句'));
    expect(highlightRange(hits.first.spot, 3, 0, 3), (from: 2, to: 3));
    expect(highlightRange(hits.first.spot, 3, 3, 3), (from: 0, to: 1));
    expect(highlightRange(hits.first.spot, 2, 0, 3), isNull);
  });
  late Directory root;
  late PathProviderPlatform original;
  late MediaItem item;
  late MediaEpisodeGroup group;
  setUpAll(() async {
    original = PathProviderPlatform.instance;
    root = await Directory.systemTemp.createTemp('fusion_tools_');
    PathProviderPlatform.instance = TestPaths(root.path);
    await Storage.init();
    final file = File('${root.path}/book.txt');
    await file.writeAsString(
      '第1章 起点\n${"一段正文" * 240}独特标记${"末尾" * 300}\n第2章 终点\n跨章内容在这里。\n',
    );
    item = await LocalLibrary.import(file.path, MediaType.novel);
    group = (await LocalLibrary.detail(item)).episodes.single;
  });
  tearDownAll(() async {
    await Hive.close();
    PathProviderPlatform.instance = original;
    if (root.parent.absolute.path == Directory.systemTemp.absolute.path &&
        root.path.contains('fusion_tools_')) {
      await root.delete(recursive: true);
    }
  });

  testWidgets('online search includes only the current and cached chapters', (
    t,
  ) async {
    const sample = MediaItem(
      package: 'fixture',
      type: MediaType.novel,
      title: '测试',
      url: '/book',
    );
    const chapters = MediaEpisodeGroup(
      title: '第一卷',
      urls: [
        MediaEpisode(name: '上', url: '/a'),
        MediaEpisode(name: '中', url: '/b'),
        MediaEpisode(name: '下', url: '/c'),
      ],
    );
    await t.runAsync(
      () => Hive.box('offline_manifests').put(
        OfflineCache.keyOf(sample.package, '/b'),
        {
          'payload': {
            'content': ['缓存关键词'],
          },
        },
      ),
    );
    await t.pumpWidget(
      const MaterialApp(
        home: NovelSearchPage(
          item: sample,
          group: chapters,
          index: 0,
          watch: NovelWatch(blocks: [NovelBlock.text('当前关键词')]),
        ),
      ),
    );
    await t.enterText(find.byType(TextField), '关键词');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(ListTile), findsOneWidget);
    await t.tap(find.text('当前章及缓存'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.text('已查 2 章 · 2 处'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('bookmark, jump and search in both reading modes', (t) async {
    for (final paged in [true, false]) {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 90));
        }
        expect(t.takeException(), isNull);
      }

      final store = ReadingMarks(item, group);
      final settings = NovelReaderSettings.load()
        ..resetToDefaults()
        ..paged = paged;
      var ready = false;
      Future.wait([
        Storage.clearHistory(),
        store.save([]),
        settings.save(),
      ]).then((_) => ready = true);
      for (var i = 0; i < 5 && !ready; i++) {
        await settle();
      }
      expect(ready, isTrue);
      Future<void> open(int chapter) async {
        await t.pumpWidget(
          MaterialApp(
            home: NovelReaderPage(
              item: item,
              group: group,
              groupIndex: 0,
              index: chapter,
            ),
          ),
        );
        await settle();
      }

      Future<void> tap(Finder f) async {
        await t.tap(f);
        await settle();
      }

      Future<void> search(String query, {bool all = false}) async {
        await tap(find.byTooltip('搜索正文'));
        await t.enterText(find.byType(TextField), query);
        if (all) await tap(find.text('全书'));
        await settle();
        expect(find.byType(ListTile), findsOneWidget);
        await tap(find.byType(ListTile));
      }

      try {
        await open(0);
        await search('独特标记');
        if (paged) {
          expect(
            t
                .widget<NovelPagedView>(find.byType(NovelPagedView))
                .position
                .offset,
            960,
          );
          expect(
            t.widget<PageView>(find.byType(PageView)).controller!.page,
            greaterThan(0),
          );
        } else {
          expect(Storage.historyOf(item.key)!.textOffset, closeTo(960, 50));
        }
        await t.tapAt(const Offset(195, 350));
        await settle();
        await tap(find.byTooltip('章节书签'));
        await tap(find.text('添加当前位置'));
        expect(store.read().single.offset, closeTo(960, 50));
        expect(find.text('已添加'), findsOneWidget);
        t.state<NavigatorState>(find.byType(Navigator)).pop();
        await settle();
        await search('跨章内容', all: true);
        expect(Storage.historyOf(item.key)!.episodeIndex, 1);
        await t.pumpWidget(const SizedBox());
        await settle();
        await open(1);
        await tap(find.byTooltip('章节书签'));
        await tap(find.byType(ListTile));
        expect(Storage.historyOf(item.key)!.episodeIndex, 0);
        expect(Storage.historyOf(item.key)!.textOffset, closeTo(960, 50));
        await t.tapAt(const Offset(195, 350));
        await settle();
        await tap(find.byTooltip('章节书签'));
        await tap(find.byTooltip('删除书签'));
        expect(store.read(), isEmpty);
      } finally {
        await t.pumpWidget(const SizedBox());
        await settle();
      }
    }
    var closed = false;
    Hive.close().then((_) => closed = true);
    for (var i = 0; i < 100 && !closed; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    expect(closed, isTrue);
  });
}
