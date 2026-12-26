import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;

enum AetherCornerPreference { systemDefault, none, round, roundSmall }

enum AetherBackdrop { none, mica, acrylic, tabbed }

enum AetherWindowHit {
  client,
  caption,
  maximizeButton,
  left,
  right,
  top,
  bottom,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
}

/// Regions are logical client coordinates. Hit probes and window size are physical pixels.
@immutable
class AetherWindowHitGeometry {
  const AetherWindowHitGeometry({
    required this.titleBarHeight,
    required this.maximizeButtonRect,
    required this.interactiveRects,
    required this.dpr,
  }) : assert(dpr > 0);
  final double titleBarHeight, dpr;
  final Rect maximizeButtonRect;
  final List<Rect> interactiveRects;
  List<double> _rect(Rect r) => [r.left, r.top, r.right, r.bottom];
  Map<String, Object> toMap() => {
    'titleBarHeight': titleBarHeight,
    'dpr': dpr,
    'maximizeButtonRect': _rect(maximizeButtonRect),
    'interactiveRects': interactiveRects.map(_rect).toList(),
  };
  AetherWindowHit hitTest(
    Offset point,
    Size size, {
    bool maximized = false,
    int? dpi,
  }) {
    final x = point.dx, y = point.dy, r = size.width - x, b = size.height - y;
    if (!size.contains(point)) return AetherWindowHit.client;
    if (!maximized) {
      final scale = dpi == null ? dpr : dpi / 96;
      final edge = math.max(5, (6 * scale).round()),
          topEdge = math.max(4, (4 * scale).round()),
          corner = math.max(10, (10 * scale).round());
      if (x < corner && y < corner) return AetherWindowHit.topLeft;
      if (r <= topEdge && y < topEdge) return AetherWindowHit.topRight;
      if (x < corner && b <= corner) return AetherWindowHit.bottomLeft;
      if (r <= corner && b <= corner) return AetherWindowHit.bottomRight;
      if (x < edge) return AetherWindowHit.left;
      if (y < topEdge) return AetherWindowHit.top;
      if (b <= edge) return AetherWindowHit.bottom;
      final rightEdge = y < titleBarHeight * dpr ? topEdge : edge;
      if (r <= rightEdge) return AetherWindowHit.right;
    }
    final p = point / dpr;
    if (maximizeButtonRect.contains(p)) return AetherWindowHit.maximizeButton;
    if (p.dy < titleBarHeight &&
        !interactiveRects.any((rect) => rect.contains(p))) {
      return AetherWindowHit.caption;
    }
    return AetherWindowHit.client;
  }
}

@immutable
class AetherWindowState {
  const AetherWindowState({
    this.maximized = false,
    this.minimized = false,
    this.fullscreen = false,
    this.alwaysOnTop = false,
    this.active = false,
    this.maximizeHovered = false,
    this.maximizePressed = false,
    this.dpi = 96,
  });
  final bool maximized,
      minimized,
      fullscreen,
      alwaysOnTop,
      active,
      maximizeHovered,
      maximizePressed;
  final int dpi;
}

/// One owner per engine. Inject a channel to exercise the native protocol in tests.
class AetherWindowController extends ChangeNotifier {
  AetherWindowController({
    MethodChannel? channel,
    this.onActiveChanged,
    this.onFocusLost,
  }) : _channel =
           channel ??
           (!kIsWeb &&
                   (defaultTargetPlatform == TargetPlatform.windows ||
                       defaultTargetPlatform == TargetPlatform.linux) &&
                   WidgetsFlutterBinding.ensureInitialized()
                       is WidgetsFlutterBinding
               ? const MethodChannel('aether_window')
               : null);
  final MethodChannel? _channel;
  ValueChanged<bool>? onActiveChanged;
  VoidCallback? onFocusLost;
  AetherWindowState _state = const AetherWindowState();
  AetherWindowState get state => _state;
  bool _attached = false, _disposed = false;
  bool get attached => _attached;
  Future<bool> attach() async {
    final channel = _channel;
    if (channel == null || _disposed) return false;
    if (_attached) return true;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'stateChanged' && !_disposed) {
        final m = call.arguments as Map<Object?, Object?>;
        final wasActive = _state.active;
        _state = AetherWindowState(
          maximized: m['maximized'] == true,
          minimized: m['minimized'] == true,
          fullscreen: m['fullscreen'] == true,
          alwaysOnTop: m['alwaysOnTop'] == true,
          active: m['active'] == true,
          maximizeHovered: m['maximizeHovered'] == true,
          maximizePressed: m['maximizePressed'] == true,
          dpi: (m['dpi'] as int?) ?? 96,
        );
        notifyListeners();
        if (wasActive != _state.active) {
          onActiveChanged?.call(_state.active);
          if (wasActive && !_state.active) onFocusLost?.call();
        }
      }
    });
    try {
      _attached = await channel.invokeMethod<bool>('attach') ?? false;
    } on MissingPluginException {
      _attached = false;
    } on PlatformException {
      _attached = false;
    }
    if (!_attached || _disposed) {
      channel.setMethodCallHandler(null);
      if (_attached) await detach();
    }
    return _attached;
  }

  Future<void> _send(String method, [Object? value]) async {
    if (!_attached) return;
    try {
      await _channel!.invokeMethod<void>(method, value);
    } on MissingPluginException {
      _attached = false;
    }
  }

  Future<void> detach() async {
    if (!_attached) return;
    _channel!.setMethodCallHandler(null);
    final pending = _send('detach');
    _attached = false;
    await pending;
  }

  Future<void> setDarkMode(bool dark) => _send('setDarkMode', dark);
  Future<void> setCornerPreference(AetherCornerPreference value) =>
      _send('setCornerPreference', value.index);
  Future<void> setBackdrop(AetherBackdrop value) =>
      _send('setBackdrop', value.index + 1);
  Future<void> setHitRegions(AetherWindowHitGeometry geometry) =>
      _send('setHitRegions', geometry.toMap());
  Future<void> minimize() => _send('minimize');
  Future<void> toggleMaximize() => _send('toggleMaximize');
  Future<void> setFullScreen(bool enabled) => _send('setFullScreen', enabled);
  Future<void> toggleFullScreen() => _send('toggleFullScreen');
  Future<void> setAlwaysOnTop(bool enabled) => _send('setAlwaysOnTop', enabled);
  Future<void> close() => _send('close');
  Future<void> startDrag() => _send('startDrag');
  @override
  void dispose() {
    _disposed = true;
    unawaited(detach());
    super.dispose();
  }
}
