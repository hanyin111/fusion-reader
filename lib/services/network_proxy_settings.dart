import 'dart:async';
import 'dart:io';

import 'network.dart';
import 'proxy_resolver.dart';
import 'storage.dart';

class ProxyConnectionTestException implements Exception {
  const ProxyConnectionTestException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Device-local connection settings, excluded from reader profiles and backups.
class NetworkProxySettings {
  static const storageKey = 'network.manualHttpProxy';

  static String get address => systemProxyResolver.manualAddress;

  static void initialize() {
    final raw = Storage.setting(storageKey);
    final address = raw is String ? normalizeManualHttpProxy(raw) : null;
    systemProxyResolver.setManualAddress(address ?? '');
  }

  static Future<void> save(String value) async {
    final address = normalizeManualHttpProxy(value);
    if (address == null) throw const FormatException('请输入有效的 HTTP 代理地址和端口');
    await Storage.setSetting(storageKey, address);
    systemProxyResolver.setManualAddress(address);
    Network.reload();
  }

  /// Check an explicit HTTP CONNECT proxy without changing saved settings.
  static Future<void> test(
    String value, {
    void Function(String)? onProgress,
  }) async {
    final address = normalizeManualHttpProxy(value);
    if (address == null || address.isEmpty) {
      throw const FormatException('请先填写 HTTP 代理地址和端口');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..findProxy = (_) => 'PROXY $address';
    var connected = false;
    try {
      onProgress?.call('正在连接代理端口…');
      final endpoint = Uri.parse('http://$address');
      final socket = await Socket.connect(
        endpoint.host,
        endpoint.port,
        timeout: const Duration(seconds: 6),
      );
      socket.destroy();
      connected = true;
      onProgress?.call('代理端口可连接，正在测试 HTTPS…');
      final request = await client
          .getUrl(Uri.https('www.cloudflare.com', '/cdn-cgi/trace'))
          .timeout(const Duration(seconds: 10));
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('代理测试返回 HTTP ${response.statusCode}');
      }
      await response.drain<void>().timeout(const Duration(seconds: 10));
    } catch (error) {
      throw ProxyConnectionTestException(
        describeTestFailure(error, connected: connected),
      );
    } finally {
      client.close(force: true);
    }
  }

  static String describeTestFailure(Object error, {required bool connected}) {
    final phase = connected ? '代理端口可连接，但 HTTPS 测试失败' : '无法连接代理端口';
    if (error is SocketException) {
      final code = error.osError?.errorCode;
      final detail = error.osError?.message ?? error.message;
      return '$phase：$detail${code == null ? '' : '（错误码 $code）'}。';
    }
    if (error is TimeoutException) return '$phase：等待超时。';
    if (error is HandshakeException) return '$phase：TLS 握手失败，${error.message}';
    if (error is HttpException) return '$phase：${error.message}';
    return '$phase（${error.runtimeType}）。';
  }
}
