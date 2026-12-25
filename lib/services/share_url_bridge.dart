import 'share_url_bridge_web.dart'
    if (dart.library.io) 'share_url_bridge_io.dart' as impl;

/// 读取当前浏览器地址栏中的 `?share=<id>` 分享参数（桌面/移动端返回 `null`）。
String? readInitialShareIdFromBrowserUrl() =>
    impl.readInitialShareIdFromBrowserUrlImpl();

/// 移除浏览器地址栏中的 `share` 查询参数而不刷新页面（桌面/移动端为空操作）。
void clearShareParamFromBrowserUrl() =>
    impl.clearShareParamFromBrowserUrlImpl();
