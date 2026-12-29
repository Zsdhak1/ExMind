import 'ssrf_guard.dart';

/// Web 端出站 URI 校验：拦截 localhost、.localhost 及私网/回环/保留 IP 字面量。
Future<String?> validateOutboundUriPlatform(Uri uri) async =>
    SsrfGuard.validateHttpUriSync(uri);
