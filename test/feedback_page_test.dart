import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fusion_reader/pages/feedback_page.dart';
import 'package:fusion_reader/services/feedback_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('related terms and unrelated feedback', () {
    for (final word in [
      '插件',
      '擴展',
      '书源',
      'Plugin',
      'EXTENSIONS',
      '仓库',
      '漫画源',
    ]) {
      expect(FeedbackApi.needsHelp(word), isTrue);
    }
    expect(FeedbackApi.needsHelp('同步失败了'), isFalse);
    expect(FeedbackApi.help.fragment, 'community-plugins');
  });
  testWidgets('typing is local and only submitting sends feedback', (t) async {
    int calls = 0;
    final client = MockClient((req) async {
      calls++;
      expect(req.url.path, '/api/feedback');
      expect(req.headers['origin'], req.url.origin);
      expect(req.followRedirects, false);
      expect(jsonDecode(utf8.decode(req.bodyBytes)), {
        'kind': '使用问题',
        'message': '打开书架无法刷新',
        'platform': FeedbackApi.platform,
        'reply': '',
      });
      if (calls == 1) return http.Response('', 429);
      return http.Response('{"ticket":"FR-1234567890AB"}', 201);
    });
    await t.pumpWidget(MaterialApp(home: FeedbackPage(client: client)));
    final field = find.byType(TextFormField).first;
    final link = find.text('社区维护的插件平台');
    expect(link, findsNothing);
    await t.enterText(field, '插件在哪里');
    await t.pump();
    expect(link, findsOneWidget);
    await t.enterText(field, '打开书架无法刷新');
    await t.pump();
    expect(link, findsNothing);
    expect(calls, 0);
    final send = find.text('提交工单');
    await t.ensureVisible(send);
    await t.tap(send);
    await t.pumpAndSettle();
    expect(find.textContaining('提交过于频繁'), findsOneWidget);
    expect(find.text('打开书架无法刷新'), findsOneWidget);
    await t.ensureVisible(send);
    await t.tap(send);
    await t.pumpAndSettle();
    expect(find.text('FR-1234567890AB'), findsOneWidget);
    expect(calls, 2);
  });
}
