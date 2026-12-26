import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'android_platform_bridge.dart';
import 'attachment_service_io.dart';
import 'github_oauth_helper.dart';

GitHubOAuthHelper createPlatformGitHubOAuthHelper() => _IoGitHubOAuthHelper();

class _IoGhCliWebLoginSession implements GhCliWebLoginSession {
  _IoGhCliWebLoginSession(this._process, this._tokenFuture);

  final Process _process;
  final Future<String?> _tokenFuture;
  bool _cancelled = false;

  @override
  Future<String?> get tokenFuture => _tokenFuture;

  @override
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    try {
      _process.kill();
    } catch (_) {}
  }
}

class _IoGitHubOAuthHelper extends GitHubOAuthHelper {
  @override
  bool get supportsDeviceFlow => true;

  @override
  bool get supportsWebOAuthPopup => false;

  @override
  bool get supportsNativeBrowserOAuth => true;

  @override
  bool get isMobilePlatform => Platform.isAndroid || Platform.isIOS;

  @override
  Stream<Uri> get nativeOAuthCallbackUris => Platform.isAndroid
      ? AndroidPlatformBridge.oauthCallbackUris
      : const Stream<Uri>.empty();

  @override
  Future<Uri?> consumePendingNativeOAuthCallbackUri() => Platform.isAndroid
      ? AndroidPlatformBridge.consumePendingOAuthCallbackUri()
      : Future<Uri?>.value(null);

  @override
  String get webOrigin => '';

  @override
  bool get supportsSystemBrowser => true;

  @override
  Future<String?> startWebOAuthPopup({
    required Uri loginUri,
    required String expectedOrigin,
    required String nonce,
    Duration timeout = const Duration(minutes: 5),
  }) async =>
      null;

  @override
  void cancelWebOAuthPopup() {}

  @override
  Future<bool> openUrlInBrowser(Uri uri) async {
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    try {
      if (Platform.isAndroid) {
        return await AndroidPlatformBridge.openExternalUrl(uri.toString());
      } else if (Platform.isWindows) {
        final encoded = IoAttachmentService.encodePowerShellUtf16Base64(
          IoAttachmentService.buildWindowsOpenUrlScript(uri),
        );
        final res = await Process.run(
          'powershell',
          <String>[
            '-NoProfile',
            '-NonInteractive',
            '-EncodedCommand',
            encoded,
          ],
        );
        return res.exitCode == 0;
      } else if (Platform.isMacOS) {
        final res = await Process.run('open', <String>[uri.toString()]);
        return res.exitCode == 0;
      } else {
        final res = await Process.run('xdg-open', <String>[uri.toString()]);
        return res.exitCode == 0;
      }
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isGhCliAvailable() async {
    if (Platform.isAndroid || Platform.isIOS) return false;
    try {
      final res = await Process.run(
        'gh',
        const <String>['--version'],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 3));
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> readGhCliToken() async {
    try {
      final res = await Process.run(
        'gh',
        const <String>['auth', 'token'],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(seconds: 4));
      if (res.exitCode != 0) return null;
      final token = res.stdout.toString().trim();
      return token.isEmpty ? null : token;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<GhCliWebLoginSession?> startGhCliWebLogin({
    required void Function(String userCode, String verificationUri) onCodeReady,
    void Function(String statusLine)? onStatus,
  }) async {
    try {
      final process = await Process.start(
        'gh',
        const <String>[
          'auth',
          'login',
          '--hostname',
          'github.com',
          '--git-protocol',
          'https',
          '--web',
          '--scopes',
          'repo',
        ],
      );

      final completer = Completer<String?>();
      final codePattern = RegExp(r'\b([A-Z0-9]{4}-[A-Z0-9]{4})\b');
      final urlPattern = RegExp(r'(https://github\.com/login/device\S*)');
      String? capturedCode;
      String capturedUrl = 'https://github.com/login/device';
      var browserTriggered = false;

      void handleChunk(String text) {
        for (final rawLine in LineSplitter.split(text)) {
          final line = rawLine.trim();
          if (line.isEmpty) continue;
          onStatus?.call(line);
          final urlMatch = urlPattern.firstMatch(line);
          if (urlMatch != null) {
            capturedUrl = urlMatch.group(1)!;
          }
          final codeMatch = codePattern.firstMatch(line);
          if (codeMatch != null && capturedCode == null) {
            capturedCode = codeMatch.group(1)!;
            onCodeReady(capturedCode!, capturedUrl);
          }
          if (!browserTriggered &&
              (line.contains('Press Enter') || capturedCode != null)) {
            browserTriggered = true;
            try {
              process.stdin.writeln();
            } catch (_) {}
          }
        }
      }

      process.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(handleChunk, onError: (_) {});
      process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(handleChunk, onError: (_) {});

      unawaited(
        process.exitCode.then((exitCode) async {
          if (completer.isCompleted) return;
          if (exitCode == 0) {
            final token = await readGhCliToken();
            if (!completer.isCompleted) completer.complete(token);
          } else {
            if (!completer.isCompleted) completer.complete(null);
          }
        }),
      );

      return _IoGhCliWebLoginSession(process, completer.future);
    } catch (_) {
      return null;
    }
  }
}
