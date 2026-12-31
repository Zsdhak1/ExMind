import 'dart:io';

bool get isNativeWindowsClipboardHost =>
    Platform.isWindows && !Platform.environment.containsKey('FLUTTER_TEST');

bool get isNativeAndroidClipboardHost =>
    Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');
