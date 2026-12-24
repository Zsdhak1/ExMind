import 'web_boot_signal_web.dart'
    if (dart.library.io) 'web_boot_signal_io.dart' as impl;

/// 通知浏览器首屏已完成首帧渲染，触发启动加载进度条平滑淡出（桌面端为空实现）。
void notifyWebFirstFrameReady() => impl.notifyWebFirstFrameReadyImpl();
