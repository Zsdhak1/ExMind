import 'dart:io';

bool get _isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

bool get isNativeWindowsClipboardSupported =>
    !_isFlutterTest && Platform.isWindows;

bool get isNativeAndroidClipboardSupported =>
    !_isFlutterTest && Platform.isAndroid;
