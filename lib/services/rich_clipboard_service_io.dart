import 'dart:io' show Platform;

bool get isNativeWindowsClipboardSupported =>
    Platform.isWindows && !Platform.environment.containsKey('FLUTTER_TEST');

bool get isNativeAndroidClipboardSupported =>
    Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');
