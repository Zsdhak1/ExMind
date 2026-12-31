import 'dart:io';

bool get _isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

bool get isWindowsHost => !_isFlutterTest && Platform.isWindows;

bool get isAndroidHost => !_isFlutterTest && Platform.isAndroid;
