import 'package:aether_window/aether_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const g = AetherWindowHitGeometry(
    titleBarHeight: 38,
    maximizeButtonRect: Rect.fromLTWH(308, 0, 46, 38),
    interactiveRects: [
      Rect.fromLTWH(50, 0, 100, 38),
      Rect.fromLTWH(262, 0, 138, 38),
    ],
    dpr: 2,
  );
  const size = Size(800, 600);
  for (final entry in {
    const Offset(2, 100): AetherWindowHit.left,
    const Offset(798, 100): AetherWindowHit.right,
    const Offset(250, 7): AetherWindowHit.top,
    const Offset(250, 590): AetherWindowHit.bottom,
    const Offset(19, 19): AetherWindowHit.topLeft,
    const Offset(792, 7): AetherWindowHit.topRight,
    const Offset(19, 581): AetherWindowHit.bottomLeft,
    const Offset(782, 581): AetherWindowHit.bottomRight,
  }.entries) {
    test('resize ${entry.value.name}', () {
      expect(g.hitTest(entry.key, size), entry.value);
    });
  }
  test('DPI and compact top / close-button right resize edges', () {
    expect(g.hitTest(const Offset(792, 10), size), AetherWindowHit.right);
    expect(g.hitTest(const Offset(791, 10), size), AetherWindowHit.client);
    expect(g.hitTest(const Offset(789, 100), size), AetherWindowHit.right);
    expect(g.hitTest(const Offset(250, 8), size), AetherWindowHit.client);
    expect(
      g.hitTest(const Offset(250, 9), size, dpi: 96),
      AetherWindowHit.client,
    );
    expect(g.hitTest(const Offset(250, 3), size, dpi: 48), AetherWindowHit.top);
  });
  test('zoom disables resizing, Snap wins over button exclusion', () {
    expect(
      g.hitTest(const Offset(1, 1), size, maximized: true),
      AetherWindowHit.caption,
    );
    expect(
      g.hitTest(const Offset(799, 599), size, maximized: true),
      AetherWindowHit.client,
    );
    expect(
      g.hitTest(const Offset(650, 30), size),
      AetherWindowHit.maximizeButton,
    );
    expect(
      g.hitTest(const Offset(650, 0), size, maximized: true),
      AetherWindowHit.maximizeButton,
    );
  });
  test('caption excludes inputs and buttons', () {
    for (final x in [150.0, 580.0, 740.0]) {
      expect(g.hitTest(Offset(x, 30), size), AetherWindowHit.client);
    }
    expect(g.hitTest(const Offset(350, 30), size), AetherWindowHit.caption);
    expect(g.hitTest(const Offset(350, 76), size), AetherWindowHit.client);
  });
  testWidgets('channel methods, state and detach', (tester) async {
    const channel = MethodChannel('test.chrome');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'attach' ? true : null;
    });
    final activeEvents = <bool>[];
    var focusLosses = 0;
    final controller = AetherWindowController(
      channel: channel,
      onActiveChanged: activeEvents.add,
      onFocusLost: () => focusLosses++,
    );
    var changes = 0;
    controller.addListener(() => changes++);
    expect(await controller.attach(), isTrue);
    Future<void> pushState(Map<String, Object?> payload) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('stateChanged', payload)),
          (_) {},
        );
    await pushState(const {
      'maximized': true,
      'minimized': false,
      'fullscreen': true,
      'alwaysOnTop': true,
      'active': true,
      'maximizeHovered': true,
      'maximizePressed': true,
      'dpi': 144,
    });
    expect(changes, 1);
    expect(controller.state.maximized, isTrue);
    expect(controller.state.fullscreen, isTrue);
    expect(controller.state.alwaysOnTop, isTrue);
    expect(controller.state.active, isTrue);
    expect(controller.state.maximizeHovered, isTrue);
    expect(controller.state.maximizePressed, isTrue);
    expect(controller.state.dpi, 144);
    expect(activeEvents, [true]);
    expect(focusLosses, 0);
    await pushState(const {
      'maximized': false,
      'minimized': false,
      'fullscreen': false,
      'alwaysOnTop': false,
      'active': false,
      'dpi': 96,
    });
    await pushState(const {'active': false, 'dpi': 96});
    expect(controller.state.fullscreen, isFalse);
    expect(controller.state.alwaysOnTop, isFalse);
    expect(activeEvents, [true, false]);
    expect(focusLosses, 1);
    await controller.setDarkMode(true);
    await controller.setCornerPreference(AetherCornerPreference.roundSmall);
    await controller.setBackdrop(AetherBackdrop.tabbed);
    await controller.setHitRegions(g);
    await controller.minimize();
    await controller.toggleMaximize();
    await controller.setFullScreen(true);
    await controller.toggleFullScreen();
    await controller.setAlwaysOnTop(true);
    await controller.startDrag();
    await controller.close();
    await controller.detach();
    await controller.close();
    controller.dispose();
    expect(calls.map((e) => e.method), [
      'attach',
      'setDarkMode',
      'setCornerPreference',
      'setBackdrop',
      'setHitRegions',
      'minimize',
      'toggleMaximize',
      'setFullScreen',
      'toggleFullScreen',
      'setAlwaysOnTop',
      'startDrag',
      'close',
      'detach',
    ]);
    expect(calls[2].arguments, 3);
    expect(calls[3].arguments, 4);
    expect(calls[4].arguments, g.toMap());
    expect(calls[7].arguments, isTrue);
    expect(calls[9].arguments, isTrue);
  });
  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.windows,
    TargetPlatform.linux,
  ]) {
    testWidgets('no plugin on $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final c = AetherWindowController();
        expect(await c.attach(), isFalse);
        await c.setHitRegions(g);
        await c.minimize();
        await c.toggleMaximize();
        await c.startDrag();
        await c.close();
        c.dispose();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
