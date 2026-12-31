import 'dart:io' show Platform;

bool get _isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

bool get isNativeWindowsHost => !_isFlutterTest && Platform.isWindows;

bool get isNativeAndroidHost => !_isFlutterTest && Platform.isAndroid;
