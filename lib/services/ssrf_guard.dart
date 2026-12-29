import 'ssrf_guard_web.dart'
    if (dart.library.io) 'ssrf_guard_io.dart' as impl;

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

  /// 判断原始 IPv4（4 字节）或 IPv6（16 字节）地址是否属于禁止访问地址段。
  static bool isBlockedIpBytes(List<int> bytes) {
    if (bytes.length == 4) {
      return isBlockedIpv4Bytes(bytes[0], bytes[1], bytes[2], bytes[3]);
    }
    if (bytes.length == 16) {
      var allZero = true;
      for (var i = 0; i < 16; i++) {
        if (bytes[i] != 0) {
          allZero = false;
          break;
        }
      }
      if (allZero) return true; // ::

      var isLoopback = true;
      for (var i = 0; i < 15; i++) {
        if (bytes[i] != 0) {
          isLoopback = false;
          break;
        }
      }
      if (isLoopback && bytes[15] == 1) return true; // ::1

      var isIpv4Mapped = true;
      for (var i = 0; i < 10; i++) {
        if (bytes[i] != 0) {
          isIpv4Mapped = false;
          break;
        }
      }
      if (isIpv4Mapped && bytes[10] == 0xff && bytes[11] == 0xff) {
        return isBlockedIpv4Bytes(bytes[12], bytes[13], bytes[14], bytes[15]);
      }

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
}
