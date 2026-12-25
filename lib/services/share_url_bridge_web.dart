import 'package:web/web.dart' as web;

final RegExp _shareIdPattern = RegExp(r'^[A-Za-z0-9_-]{6,32}$');

String? readInitialShareIdFromBrowserUrlImpl() {
  final raw = Uri.base.queryParameters['share']?.trim();
  if (raw == null || raw.isEmpty) return null;
  return _shareIdPattern.hasMatch(raw) ? raw : null;
}

void clearShareParamFromBrowserUrlImpl() {
  final uri = Uri.base;
  if (!uri.queryParameters.containsKey('share')) return;
  final params = Map<String, String>.from(uri.queryParameters)..remove('share');
  final cleanUri = Uri(
    scheme: uri.scheme,
    userInfo: uri.userInfo,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: uri.path,
    queryParameters: params.isEmpty ? null : params,
    fragment: uri.hasFragment ? uri.fragment : null,
  );
  try {
    web.window.history.replaceState(null, '', cleanUri.toString());
  } catch (_) {}
}
