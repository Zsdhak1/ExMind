import 'dart:io';

/// Only invoke native Win32 / Android MethodChannels on the real host OS
/// outside `flutter test` (where `defaultTargetPlatform` defaults to Android
/// and unmocked platform channels stall under `FakeAsync`).
bool get isNativeWindowsRichClipboardSupported =>
    Platform.isWindows && !Platform.environment.containsKey('FLUTTER_TEST');

bool get isNativeAndroidRichClipboardSupported =>
    Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');
