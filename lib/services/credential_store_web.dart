import 'package:web/web.dart' as web;

import 'credential_store.dart';

/// Web 端临时会话凭证存储：仅写入 `window.sessionStorage`（不触碰 `localStorage`），
/// 关闭标签页后由浏览器自动清除；当 `sessionStorage` 不可用时平滑退回纯内存存储。
class WebSessionCredentialStore implements CredentialStore {
  final Map<String, String> _memoryFallback = <String, String>{};

  @override
  bool get isEphemeral => true;

  @override
  Future<String?> read(String key) async {
    try {
      final stored = web.window.sessionStorage.getItem(key);
      if (stored != null) {
        _memoryFallback[key] = stored;
        return stored;
      }
    } catch (_) {
      // 无痕/受限环境下忽略 sessionStorage 访问异常，回退内存。
    }
    return _memoryFallback[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _memoryFallback[key] = value;
    try {
      web.window.sessionStorage.setItem(key, value);
    } catch (_) {
      // sessionStorage 写入失败时仅保留当前内存会话，不回退到 localStorage。
    }
  }

  @override
  Future<void> delete(String key) async {
    _memoryFallback.remove(key);
    try {
      web.window.sessionStorage.removeItem(key);
    } catch (_) {
      // 忽略异常。
    }
  }
}

CredentialStore createPlatformCredentialStore() => WebSessionCredentialStore();
