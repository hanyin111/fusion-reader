import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;

import '../services/feedback_api.dart';

class FeedbackPage extends StatefulWidget {
  const FeedbackPage({super.key, this.client});
  final http.Client? client;
  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  final form = GlobalKey<FormState>();
  final message = TextEditingController();
  final reply = TextEditingController();
  late final client = widget.client ?? http.Client();
  String kind = FeedbackApi.kinds.first;
  bool busy = false;
  String? error, ticket;

  @override
  void dispose() {
    if (widget.client == null) client.close();
    message.dispose();
    reply.dispose();
    super.dispose();
  }

  Future<void> openHelp() async {
    final url = FeedbackApi.help.toString();
    try {
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
        final result = Platform.isWindows
            ? await Process.run('$root\\System32\\rundll32.exe', [
                'url.dll,FileProtocolHandler',
                url,
              ])
            : await Process.run(Platform.isLinux ? 'xdg-open' : 'open', [url]);
        if (result.exitCode != 0) throw const FormatException();
      } else {
        await InAppBrowser.openWithSystemBrowser(url: WebUri(url));
      }
    } catch (_) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('请复制链接并在浏览器打开'),
          content: SelectableText(url),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      ticket = await FeedbackApi(client).send(kind, message.text, reply.text);
    } on FeedbackException catch (e) {
      error = e.message;
    } catch (_) {
      error = '暂时无法确认提交结果，已保留填写内容，请稍后再试。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('意见反馈')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Form(
              key: form,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: ticket != null
                    ? [
                        const Icon(Icons.check_circle_outline, size: 52),
                        const SizedBox(height: 16),
                        const Text('工单已提交', textAlign: TextAlign.center),
                        SelectableText(
                          ticket!,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          '请保留工单号，方便后续沟通。',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('完成'),
                        ),
                      ]
                    : [
                        DropdownButtonFormField<String>(
                          initialValue: kind,
                          decoration: const InputDecoration(
                            labelText: '反馈类型',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final k in FeedbackApi.kinds)
                              DropdownMenuItem(value: k, child: Text(k)),
                          ],
                          onChanged: busy
                              ? null
                              : (k) => setState(() => kind = k!),
                        ),
                        const SizedBox(height: 18),
                        TextFormField(
                          controller: message,
                          readOnly: busy,
                          minLines: 5,
                          maxLines: 10,
                          maxLength: 2000,
                          decoration: const InputDecoration(
                            labelText: '反馈内容',
                            hintText: '请描述操作步骤、遇到的问题或想改进的地方。',
                            border: OutlineInputBorder(),
                            alignLabelWithHint: true,
                          ),
                          validator: (s) {
                            final n = (s ?? '').trim().length;
                            return n < 5 || n > 2000
                                ? '请填写 5 至 2000 个字符'
                                : null;
                          },
                        ),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: message,
                          builder: (_, v, child) =>
                              FeedbackApi.needsHelp(v.text)
                              ? child!
                              : const SizedBox.shrink(),
                          child: Card(
                            child: ListTile(
                              leading: const Icon(Icons.extension_outlined),
                              title: const Text('社区维护的插件平台'),
                              subtitle: const Text('在官网查看获取和安装方法'),
                              trailing: const Icon(Icons.open_in_new),
                              onTap: busy ? null : openHelp,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: reply,
                          readOnly: busy,
                          maxLength: 160,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: '回复邮箱（选填）',
                            border: OutlineInputBorder(),
                          ),
                          validator: (s) {
                            final mail = (s ?? '').trim();
                            return mail.isEmpty ||
                                    (!mail.contains('..') &&
                                        RegExp(
                                          r'^[A-Za-z0-9_+.-]+@(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,63}$',
                                        ).hasMatch(mail))
                                ? null
                                : '请检查邮箱地址';
                          },
                        ),
                        Text(
                          '提交后，反馈内容、类型、使用平台（${FeedbackApi.platform}）和选填邮箱将通过 Cloudflare 发送至开发者邮箱，仅用于处理反馈。请勿填写密码、密钥等敏感信息。',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (error != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        const SizedBox(height: 18),
                        FilledButton(
                          onPressed: busy ? null : submit,
                          child: Text(busy ? '正在提交…' : '提交工单'),
                        ),
                      ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
