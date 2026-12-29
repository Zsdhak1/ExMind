import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../models/github_sync_config.dart';
import '../models/node_payload.dart';
import 'github_sync_service.dart';
import 'online_file_service_web.dart'
    if (dart.library.io) 'online_file_service_io.dart' as impl;
import 'ssrf_guard.dart';

/// 出站 URI SSRF 校验回调：返回 `null` 表示允许，非空字符串表示拦截原因。
typedef OutboundUriValidator = Future<String?> Function(Uri uri);

/// 跨平台有界字节 LRU 缓存（同时限制条目数与总字节数，防止大图/PDF 撑爆内存）。
class BoundedByteCache {
  BoundedByteCache({
    this.maxEntries = 8,
    this.maxTotalBytes = 40 * 1024 * 1024,
  });

  final int maxEntries;
  final int maxTotalBytes;
  final LinkedHashMap<String, Uint8List> _map =
      LinkedHashMap<String, Uint8List>();
  int _totalBytes = 0;

  Uint8List? get(String key) {
    final val = _map.remove(key);
    if (val != null) {
      _map[key] = val;
    }
    return val;
  }

  void put(String key, Uint8List bytes) {
    if (bytes.length > maxTotalBytes) return;
    final prev = _map.remove(key);
    if (prev != null) {
      _totalBytes -= prev.length;
    }
    _map[key] = bytes;
    _totalBytes += bytes.length;
    while (_map.length > maxEntries || _totalBytes > maxTotalBytes) {
      final oldestKey = _map.keys.first;
      final removed = _map.remove(oldestKey);
      if (removed != null) {
        _totalBytes -= removed.length;
      }
    }
  }

  Uint8List? remove(String key) {
    final removed = _map.remove(key);
    if (removed != null) {
      _totalBytes -= removed.length;
    }
    return removed;
  }

  void clear() {
    _map.clear();
    _totalBytes = 0;
  }
}

/// 在线文件节点的跨平台字节读写、远程拉取、哈希校验与浏览器直开服务。
abstract class OnlineFileService {
  static OnlineFileService? _shared;
  static OnlineFileService get instance =>
      _shared ??= impl.createPlatformOnlineFileService();

  static const int maxOnlineFileBytes = 20 * 1024 * 1024;
  static const Duration _httpTimeout = Duration(seconds: 45);
  static const int _maxRedirects = 3;
  static const Set<int> _redirectStatusCodes = <int>{301, 302, 303, 307, 308};

  final BoundedByteCache _remoteCache = BoundedByteCache(
    maxEntries: 8,
    maxTotalBytes: 40 * 1024 * 1024,
  );
  final BoundedByteCache _webPickedCache = BoundedByteCache(
    maxEntries: 12,
    maxTotalBytes: 40 * 1024 * 1024,
  );
  final Map<String, Future<Uint8List?>> _inflightFetch =
      <String, Future<Uint8List?>>{};

  /// 计算字节内容 SHA-256 十六进制摘要（用于增量去重上传）。
  static String computeSha256Hex(Uint8List bytes) {
    return sha256.convert(bytes).toString();
  }

  /// 在 Web 端暂存用户刚刚选取的本地文件字节，便于勾选「允许在线查看」后立即上传。
  void registerPickedWebFileBytes(String key, Uint8List bytes) {
    final clean = key.trim();
    if (clean.isEmpty || bytes.isEmpty || bytes.length > maxOnlineFileBytes) {
      return;
    }
    _webPickedCache.put(clean, bytes);
  }

  Uint8List? getPickedWebFileBytes(String? key) {
    if (key == null || key.trim().isEmpty) return null;
    return _webPickedCache.get(key.trim());
  }

  Uint8List? getCachedRemoteBytes(String cacheKey) {
    if (cacheKey.isEmpty) return null;
    return _remoteCache.get(cacheKey);
  }

  void cacheRemoteBytes(String cacheKey, Uint8List bytes) {
    if (cacheKey.isEmpty || bytes.isEmpty || bytes.length > maxOnlineFileBytes) {
      return;
    }
    _remoteCache.put(cacheKey, bytes);
  }

  void clearCaches() {
    _remoteCache.clear();
    _webPickedCache.clear();
  }

  /// 读取本地文件字节（桌面/移动端从磁盘读取，Web 端回退到内存选取缓存）。
  Future<Uint8List?> readLocalFileBytes(
    String? localPath, {
    String? webMemoryKey,
    int maxBytes = maxOnlineFileBytes,
  });

  /// 校验出站远程文件 URI（默认使用平台感知的 SSRF 校验器，可在子类或测试中覆写）。
  Future<String?> validateRemoteUri(Uri uri) =>
      SsrfGuard.validateOutboundUri(uri);

  /// 按优先级从公网直链或绑定的 GitHub 同步仓库拉取文件字节（带并发去重与有界内存缓存）。
  Future<Uint8List?> fetchRemoteFileBytes({
    required NodePayload payload,
    GitHubSyncConfig? githubConfig,
    GitHubSyncService? githubService,
    http.Client? httpClient,
    OutboundUriValidator? uriValidator,
    bool allowGitHubFallback = true,
  }) async {
    final dlUrl = payload.onlineDownloadUrl?.trim() ?? '';
    final viewUrl = payload.onlineViewUrl?.trim() ?? '';
    final repoPath = payload.remoteRepoPath?.trim() ?? '';
    final cacheKey = [
      payload.remoteContentHash ?? '',
      payload.remoteFileSha ?? '',
      dlUrl,
      viewUrl,
      repoPath,
    ].join('|');

    final cached = _remoteCache.get(cacheKey);
    if (cached != null) return cached;

    final inflight = _inflightFetch[cacheKey];
    if (inflight != null) return inflight;

    final future = _fetchRemoteFileBytesInner(
      payload: payload,
      cacheKey: cacheKey,
      githubConfig: githubConfig,
      githubService: githubService,
      httpClient: httpClient,
      uriValidator: uriValidator,
      allowGitHubFallback: allowGitHubFallback,
    );
    _inflightFetch[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inflightFetch.remove(cacheKey);
    }
  }

  Future<Uint8List?> _fetchRemoteFileBytesInner({
    required NodePayload payload,
    required String cacheKey,
    GitHubSyncConfig? githubConfig,
    GitHubSyncService? githubService,
    http.Client? httpClient,
    OutboundUriValidator? uriValidator,
    required bool allowGitHubFallback,
  }) async {
    final candidates = <String>[];
    final dlUrl = payload.onlineDownloadUrl?.trim() ?? '';
    final viewUrl = payload.onlineViewUrl?.trim() ?? '';
    final fileName = (payload.fileRef?.name ?? '').toLowerCase();
    final expectsHtml =
        fileName.endsWith('.html') || fileName.endsWith('.htm');

    if (_isSafeHttpUrl(dlUrl)) {
      candidates.add(dlUrl);
    }
    if (_isSafeHttpUrl(viewUrl) &&
        viewUrl.contains('/api/share/files/') &&
        !candidates.contains(viewUrl)) {
      candidates.add(viewUrl);
    }

    if (candidates.isNotEmpty) {
      final ownsClient = httpClient == null;
      final client = httpClient ?? http.Client();
      final validator = uriValidator ?? validateRemoteUri;
      try {
        for (final rawUrl in candidates) {
          try {
            final initialUri = Uri.tryParse(rawUrl);
            if (initialUri == null) continue;
            var currentUri = initialUri;

            http.StreamedResponse? finalResponse;
            for (var hop = 0; hop <= _maxRedirects; hop++) {
              final blockedReason = await validator(currentUri);
              if (blockedReason != null) {
                finalResponse = null;
                break;
              }

              final request = http.Request('GET', currentUri)
                ..followRedirects = false;
              final resp = await client.send(request).timeout(_httpTimeout);
              if (_redirectStatusCodes.contains(resp.statusCode)) {
                unawaited(
                  resp.stream
                      .listen((_) {}, onError: (_) {}, cancelOnError: true)
                      .cancel(),
                );
                if (hop >= _maxRedirects) {
                  finalResponse = null;
                  break;
                }
                final location = resp.headers['location']?.trim();
                if (location == null || location.isEmpty) {
                  finalResponse = null;
                  break;
                }
                try {
                  currentUri = currentUri.resolve(location);
                } on FormatException {
                  finalResponse = null;
                  break;
                }
                continue;
              }
              finalResponse = resp;
              break;
            }

            if (finalResponse == null) continue;
            if (finalResponse.statusCode != 200) {
              unawaited(
                finalResponse.stream
                    .listen((_) {}, onError: (_) {}, cancelOnError: true)
                    .cancel(),
              );
              continue;
            }
            final ctype =
                (finalResponse.headers['content-type'] ?? '').toLowerCase();
            if (!expectsHtml && ctype.contains('text/html')) {
              unawaited(
                finalResponse.stream
                    .listen((_) {}, onError: (_) {}, cancelOnError: true)
                    .cancel(),
              );
              continue;
            }
            final declaredLength = finalResponse.contentLength;
            if (declaredLength != null &&
                declaredLength > maxOnlineFileBytes) {
              unawaited(
                finalResponse.stream
                    .listen((_) {}, onError: (_) {}, cancelOnError: true)
                    .cancel(),
              );
              continue;
            }

            final builder = BytesBuilder(copy: false);
            var exceededLimit = false;
            await for (final chunk
                in finalResponse.stream.timeout(_httpTimeout)) {
              if (builder.length + chunk.length > maxOnlineFileBytes) {
                exceededLimit = true;
                break;
              }
              builder.add(chunk);
            }
            if (exceededLimit || builder.isEmpty) {
              continue;
            }
            final data = builder.takeBytes();
            _remoteCache.put(cacheKey, data);
            return data;
          } catch (_) {
            // 继续尝试回退源
          }
        }
      } finally {
        if (ownsClient) client.close();
      }
    }

    final repoPath = payload.remoteRepoPath?.trim() ?? '';
    if (allowGitHubFallback &&
        repoPath.isNotEmpty &&
        githubConfig != null &&
        githubConfig.isConfigured) {
      final ownsService = githubService == null;
      final service = githubService ?? GitHubSyncService();
      try {
        final bytes = await service.downloadBinaryFile(
          githubConfig,
          remotePath: repoPath,
          expectedSha: payload.remoteFileSha,
        );
        if (bytes.isNotEmpty && bytes.length <= maxOnlineFileBytes) {
          _remoteCache.put(cacheKey, bytes);
          return bytes;
        }
      } catch (_) {
        return null;
      } finally {
        if (ownsService) service.close();
      }
    }

    return null;
  }

  /// 在浏览器或系统默认程序中打开在线文件；无公网链接但有字节时支持 Blob / 临时文件打开。
  Future<bool> openOnlineFileInBrowser({
    String? onlineUrl,
    Uint8List? bytes,
    required String fileName,
    String? mimeType,
  });

  static bool isSafeHttpUrl(String raw) => _isSafeHttpUrl(raw);

  static bool _isSafeHttpUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return false;
    return SsrfGuard.validateHttpUriSync(uri) == null;
  }
}
