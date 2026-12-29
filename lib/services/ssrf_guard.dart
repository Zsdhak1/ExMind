import 'dart:async';

import 'package:http/http.dart' as http;

import 'ssrf_guard_web.dart'
    if (dart.library.io) 'ssrf_guard_io.dart' as impl;

/// `SsrfGuard.sendGetWithRedirectGuard` 返回结果。
typedef SsrfRedirectResponse = ({
  http.StreamedResponse? response,
  Uri finalUri,
  String? blockedReason,
  bool tooManyRedirects,
  String? errorMessage,
});

/// 跨平台出站 URL SSRF 防护校验器。
///
/// 统一拦截本机回环、私网（RFC 1918）、CGNAT（RFC 6598）、链路本地/云元数据、
/// 唯一本地、组播及保留地址段，IO 端额外结合 DNS 解析结果二次校验。
class SsrfGuard {
  const SsrfGuard._();

  /// 判断 IPv4 四字节是否属于禁止访问的本机/内网/保留地址段。
  static bool isBlockedIpv4Bytes(int b0, int b1, int b2, int b3) {
    if (b0 == 0) return true; // 0.0.0.0/8
    if (b0 == 10) return true; // 10.0.0.0/8
    if (b0 == 100 && b1 >= 64 && b1 <= 127) return true; // 100.64.0.0/10
    if (b0 == 127) return true; // 127.0.0.0/8
    if (b0 == 169 && b1 == 254) return true; // 169.254.0.0/16
    if (b0 == 172 && b1 >= 16 && b1 <= 31) return true; // 172.16.0.0/12
    if (b0 == 192 && b1 == 168) return true; // 192.168.0.0/16
    if (b0 >= 224) return true; // 224.0.0.0/4 multicast + 240.0.0.0/4 reserved
    return false;
  }

  static const Set<int> _redirectStatusCodes = <int>{301, 302, 303, 307, 308};

  /// 判断原始 IPv4（4 字节）或 IPv6（16 字节）地址是否属于禁止访问地址段。
  static bool isBlockedIpBytes(List<int> bytes) {
    if (bytes.length == 4) {
      return isBlockedIpv4Bytes(bytes[0], bytes[1], bytes[2], bytes[3]);
    }
    if (bytes.length == 16) {
      var first12Zero = true;
      for (var i = 0; i < 12; i++) {
        if (bytes[i] != 0) {
          first12Zero = false;
          break;
        }
      }
      // 拦截 ::、::1 及已废弃的 IPv4-compatible IPv6（::a.b.c.d）。
      if (first12Zero) return true;

      var first10Zero = true;
      for (var i = 0; i < 10; i++) {
        if (bytes[i] != 0) {
          first10Zero = false;
          break;
        }
      }
      if (first10Zero && bytes[10] == 0xff && bytes[11] == 0xff) {
        return isBlockedIpv4Bytes(bytes[12], bytes[13], bytes[14], bytes[15]);
      }

      // 拦截 NAT64 well-known 前缀 64:ff9b::/96。
      var isNat64 = bytes[0] == 0x00 &&
          bytes[1] == 0x64 &&
          bytes[2] == 0xff &&
          bytes[3] == 0x9b;
      if (isNat64) {
        for (var i = 4; i < 12; i++) {
          if (bytes[i] != 0) {
            isNat64 = false;
            break;
          }
        }
        if (isNat64) return true;
      }

      if (bytes[0] == 0x20 && bytes[1] == 0x02) return true; // 6to4 2002::/16
      if (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) return true; // fe80::/10
      if ((bytes[0] & 0xfe) == 0xfc) return true; // fc00::/7
      if (bytes[0] == 0xff) return true; // ff00::/8
      return false;
    }
    return true;
  }

  /// 去除主机名外层方括号与尾部多余点号并转小写。
  static String normalizeHost(String host) {
    var normalized = host.trim().toLowerCase();
    if (normalized.startsWith('[') && normalized.endsWith(']')) {
      normalized = normalized.substring(1, normalized.length - 1);
    }
    while (normalized.endsWith('.')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  /// 判断主机名是否为空、localhost 或 *.localhost。
  static bool isBlockedHostName(String host) {
    final normalized = normalizeHost(host);
    return normalized.isEmpty ||
        normalized == 'localhost' ||
        normalized.endsWith('.localhost');
  }

  /// 尝试以纯 Dart 解析 IPv4 / IPv6 字面量（兼容方括号与 IPv6 zone 后缀）。
  static List<int>? tryParseIpLiteral(String host) {
    var clean = host.trim();
    if (clean.startsWith('[') && clean.endsWith(']')) {
      clean = clean.substring(1, clean.length - 1);
    }
    if (clean.isEmpty) return null;

    if (!clean.contains(':')) {
      try {
        return Uri.parseIPv4Address(clean);
      } on FormatException {
        return null;
      }
    }

    final zoneIndex = clean.indexOf('%');
    final ipv6Only = zoneIndex >= 0 ? clean.substring(0, zoneIndex) : clean;
    try {
      return Uri.parseIPv6Address(ipv6Only);
    } on FormatException {
      return null;
    }
  }

  /// 同步校验 HTTP/HTTPS URI 的协议、主机名与 IP 字面量。
  /// 返回 `null` 表示通过同步检查；非空字符串为拦截原因。
  static String? validateHttpUriSync(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (!uri.hasScheme ||
        (scheme != 'http' && scheme != 'https') ||
        uri.host.isEmpty) {
      return '链接地址格式不正确';
    }
    if (uri.userInfo.isNotEmpty || uri.authority.contains('@')) {
      return '已拦截包含认证信息的链接（SSRF 防护）';
    }
    var cleanHost = uri.host.trim();
    if (cleanHost.startsWith('[') && cleanHost.endsWith(']')) {
      cleanHost = cleanHost.substring(1, cleanHost.length - 1);
    }
    if (isBlockedHostName(cleanHost)) {
      return '已拦截访问本机地址（SSRF 防护）';
    }
    final literalBytes = tryParseIpLiteral(cleanHost);
    if (literalBytes != null && isBlockedIpBytes(literalBytes)) {
      return '已拦截访问内网或保留 IP 地址（SSRF 防护）';
    }
    return null;
  }

  /// 异步校验出站目标 URI（IO 端会进一步解析 DNS 并校验全部解析结果）。
  /// 返回 `null` 表示允许访问；非空字符串为拦截原因。
  static Future<String?> validateOutboundUri(Uri uri) =>
      impl.validateOutboundUriPlatform(uri);

  /// 判断状态码是否属于 HTTP 重定向。
  static bool isRedirectStatusCode(int statusCode) =>
      _redirectStatusCodes.contains(statusCode);

  /// 静默排空并取消未消费的响应流，避免底层连接泄漏。
  static void discardStream(Stream<List<int>> stream) {
    unawaited(
      stream.listen((_) {}, onError: (_) {}, cancelOnError: true).cancel(),
    );
  }

  /// 发起受 SSRF 防护与重定向校验的 GET 请求。
  ///
  /// IO 端在未注入自定义 [client] / [uriValidator] 时会逐跳执行 DNS 单次解析、
  /// 全量地址校验，并通过 `connectionFactory` 将实际 TCP/TLS 连接固定到已校验 IP。
  static Future<SsrfRedirectResponse> sendGetWithRedirectGuard({
    required Uri initialUri,
    http.Client? client,
    Future<String?> Function(Uri uri)? uriValidator,
    Map<String, String> headers = const <String, String>{},
    Duration timeout = const Duration(seconds: 15),
    int maxRedirects = 3,
  }) =>
      impl.sendGetWithRedirectGuardPlatform(
        initialUri: initialUri,
        client: client,
        uriValidator: uriValidator,
        headers: headers,
        timeout: timeout,
        maxRedirects: maxRedirects,
      );

  /// 使用给定 [http.Client] 执行逐跳禁用自动重定向的 GET 请求。
  static Future<SsrfRedirectResponse> sendGetWithClient({
    required Uri initialUri,
    required http.Client client,
    required Future<String?> Function(Uri uri) uriValidator,
    Map<String, String> headers = const <String, String>{},
    Duration timeout = const Duration(seconds: 15),
    int maxRedirects = 3,
  }) async {
    var currentUri = initialUri;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      final blockedReason = await uriValidator(currentUri);
      if (blockedReason != null) {
        return (
          response: null,
          finalUri: currentUri,
          blockedReason: blockedReason,
          tooManyRedirects: false,
          errorMessage: null,
        );
      }

      final request = http.Request('GET', currentUri)..followRedirects = false;
      if (headers.isNotEmpty) {
        request.headers.addAll(headers);
      }
      final resp = await client.send(request).timeout(timeout);
      if (isRedirectStatusCode(resp.statusCode)) {
        discardStream(resp.stream);
        final next = resolveRedirectTarget(
          currentUri: currentUri,
          locationHeader: resp.headers['location'],
          hop: hop,
          maxRedirects: maxRedirects,
        );
        if (next.nextUri == null) {
          return (
            response: null,
            finalUri: currentUri,
            blockedReason: null,
            tooManyRedirects: next.tooManyRedirects,
            errorMessage: next.errorMessage,
          );
        }
        currentUri = next.nextUri!;
        continue;
      }
      return (
        response: resp,
        finalUri: currentUri,
        blockedReason: null,
        tooManyRedirects: false,
        errorMessage: null,
      );
    }

    return (
      response: null,
      finalUri: currentUri,
      blockedReason: null,
      tooManyRedirects: true,
      errorMessage: null,
    );
  }

  /// 解析 HTTP 重定向目标并校验跳数与 `Location` 头。
  static ({Uri? nextUri, bool tooManyRedirects, String? errorMessage})
      resolveRedirectTarget({
    required Uri currentUri,
    required String? locationHeader,
    required int hop,
    required int maxRedirects,
  }) {
    if (hop >= maxRedirects) {
      return (nextUri: null, tooManyRedirects: true, errorMessage: null);
    }
    final location = locationHeader?.trim();
    if (location == null || location.isEmpty) {
      return (
        nextUri: null,
        tooManyRedirects: false,
        errorMessage: '网页重定向缺少 Location 目标地址',
      );
    }
    try {
      return (
        nextUri: currentUri.resolve(location),
        tooManyRedirects: false,
        errorMessage: null,
      );
    } on FormatException {
      return (
        nextUri: null,
        tooManyRedirects: false,
        errorMessage: '网页重定向目标地址格式不正确',
      );
    }
  }
}
