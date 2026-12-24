import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'web_update_service.dart';

WebUpdatePlatformDelegate createWebUpdatePlatformDelegate() =>
    _BrowserWebUpdatePlatformDelegate();

/// 浏览器端自动更新委托（基于 `package:web` + `dart:js_interop`）：
/// - 监听 `document.visibilitychange`，切回前台时触发节流版本检查；
/// - 发现新版本后调用 `ServiceWorkerRegistration.update()` 静默预拉取；
/// - 应用更新时主动清理 CacheStorage 并注销旧 Service Worker，再以防缓存 URL 替换当前页面，无需手动 Ctrl+F5。
class _BrowserWebUpdatePlatformDelegate implements WebUpdatePlatformDelegate {
  @override
  bool get isWebPlatform => true;

  @override
  Uri? resolveDefaultManifestUri() {
    try {
      return Uri.base.resolve('version.json');
    } catch (_) {
      return null;
    }
  }

  @override
  VoidCallback? attachVisibilityListener(VoidCallback onVisible) {
    final listener = ((web.Event _) {
      if (web.document.visibilityState == 'visible') {
        onVisible();
      }
    }).toJS;
    web.document.addEventListener('visibilitychange', listener);
    return () {
      web.document.removeEventListener('visibilitychange', listener);
    };
  }

  @override
  Future<void> prepareBackgroundUpdate() async {
    try {
      final regsJs =
          await web.window.navigator.serviceWorker.getRegistrations().toDart;
      for (final reg in regsJs.toDart) {
        try {
          await reg.update().toDart;
        } catch (_) {}
      }
    } catch (_) {
      // 无 Service Worker 或受限上下文安全忽略
    }
  }

  @override
  Future<void> applyCleanReload() async {
    // 1. 清理旧版 Service Worker / Flutter 资源缓存
    try {
      final cacheKeys = await web.window.caches.keys().toDart;
      for (final keyJs in cacheKeys.toDart) {
        try {
          await web.window.caches.delete(keyJs.toDart).toDart;
        } catch (_) {}
      }
    } catch (_) {}

    // 2. 注销旧版 Service Worker，防止刷新后继续命中旧的 flutter_bootstrap / main.dart.js
    try {
      final regsJs =
          await web.window.navigator.serviceWorker.getRegistrations().toDart;
      for (final reg in regsJs.toDart) {
        try {
          await reg.unregister().toDart;
        } catch (_) {}
      }
    } catch (_) {}

    // 3. 以干净防缓存查询参数替换当前地址（不增加历史记录，避免依赖 Ctrl+F5）
    try {
      final current = Uri.parse(web.window.location.href);
      final nextQuery = Map<String, String>.from(current.queryParameters);
      nextQuery['_v'] = DateTime.now().millisecondsSinceEpoch.toString();
      final nextUri = current.replace(queryParameters: nextQuery);
      web.window.location.replace(nextUri.toString());
    } catch (_) {
      web.window.location.reload();
    }
  }
}
