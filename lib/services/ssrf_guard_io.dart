import 'dart:async';
import 'dart:io';

import 'ssrf_guard.dart';

/// 判断 [InternetAddress] 是否属于本机回环、私网、链路本地、元数据、组播或保留地址段（防 SSRF）。
bool isBlockedInternetAddress(InternetAddress addr) =>
    SsrfGuard.isBlockedIpBytes(addr.rawAddress);

/// IO 端出站 URI 校验：同步主机/IP 字面量检查 + DNS 解析结果全量检查。
Future<String?> validateOutboundUriPlatform(Uri uri) async {
  final syncBlocked = SsrfGuard.validateHttpUriSync(uri);
  if (syncBlocked != null) {
    return syncBlocked;
  }

  var cleanHost = uri.host.trim();
  if (cleanHost.startsWith('[') && cleanHost.endsWith(']')) {
    cleanHost = cleanHost.substring(1, cleanHost.length - 1);
  }

  final literal = InternetAddress.tryParse(cleanHost);
  if (literal != null) {
    if (isBlockedInternetAddress(literal)) {
      return '已拦截访问内网或保留 IP 地址（SSRF 防护）';
    }
    return null;
  }

  final List<InternetAddress> addrs;
  try {
    addrs = await InternetAddress.lookup(cleanHost)
        .timeout(const Duration(seconds: 5));
  } on TimeoutException {
    return '域名解析超时';
  } catch (e) {
    return '域名解析失败：$e';
  }
  if (addrs.isEmpty) {
    return '未能解析目标域名地址';
  }
  for (final addr in addrs) {
    if (isBlockedInternetAddress(addr)) {
      return '已拦截访问内网或保留 IP 地址（SSRF 防护）';
    }
  }
  return null;
}
