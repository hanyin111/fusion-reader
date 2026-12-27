import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class FeedbackApi {
  static final site = Uri.https('reader.hansilver.store', '/');
  static final help = site.replace(fragment: 'community-plugins');
  static const kinds = ['使用问题', '功能建议', '其他反馈'];

  static final _keywords = RegExp(
    r'插\s*件|擴充|扩展|擴展|拓展|[书書图圖画畫片漫影音視视番文小]源|来源|來源|源站|源地址|仓库|倉庫|索引|插件库|外掛|外挂|\b(?:plug[- ]?ins?|extensions?|add[- ]?ons?|repos?)(?:\b|$)',
    caseSensitive: false,
  );
  static bool needsHelp(String text) => _keywords.hasMatch(text);

  static String get platform =>
      const {
        'android': 'Android',
        'ios': 'iOS',
        'windows': 'Windows',
        'macos': 'macOS',
        'linux': 'Linux',
      }[Platform.operatingSystem] ??
      '其他';

  final http.Client client;
  FeedbackApi(this.client);

  Future<String> send(String kind, String message, String reply) async {
    final request = http.Request('POST', site.resolve('/api/feedback'))
      ..followRedirects = false
      ..headers.addAll({
        'Origin': site.origin,
        'Content-Type': 'application/json',
      })
      ..bodyBytes = utf8.encode(
        jsonEncode({
          'platform': platform,
          'kind': kind,
          'message': message.trim(),
          'reply': reply.trim(),
        }),
      );
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 429) {
      throw const FeedbackException('提交过于频繁，请稍后再试。');
    }
    if (response.statusCode == 400) {
      throw const FeedbackException('请检查邮箱和反馈内容。');
    }
    if (response.statusCode == 201) {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      final ticket = data is Map ? data['ticket'] : null;
      if (ticket is String && RegExp(r'^FR-[A-F0-9]{12}$').hasMatch(ticket)) {
        return ticket;
      }
    }
    throw const HttpException('Missing acknowledgement');
  }
}

class FeedbackException implements Exception {
  const FeedbackException(this.message);
  final String message;
}
