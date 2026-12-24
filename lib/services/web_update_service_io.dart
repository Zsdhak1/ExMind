import 'package:flutter/foundation.dart';

import 'web_update_service.dart';

WebUpdatePlatformDelegate createWebUpdatePlatformDelegate() =>
    const _IoWebUpdatePlatformDelegate();

/// 桌面端占位委托（桌面端不启用 Web Service Worker 刷新流程）。
class _IoWebUpdatePlatformDelegate implements WebUpdatePlatformDelegate {
  const _IoWebUpdatePlatformDelegate();

  @override
  bool get isWebPlatform => false;

  @override
  Uri? resolveDefaultManifestUri() => null;

  @override
  VoidCallback? attachVisibilityListener(VoidCallback onVisible) => null;

  @override
  Future<void> prepareBackgroundUpdate() async {}

  @override
  Future<void> applyCleanReload() async {}
}
