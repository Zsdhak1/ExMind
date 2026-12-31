import 'dart:io' show Platform;

bool get _isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

bool get isNativeWindowsHost => Platform.isWindows && !_isFlutterTest;

bool get isNativeAndroidHost => Platform.isAndroid && !_isFlutterTest;
