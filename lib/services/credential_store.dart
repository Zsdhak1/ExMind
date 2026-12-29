export 'credential_store_web.dart'
    if (dart.library.io) 'credential_store_io.dart';

/// 敏感凭证安全存储抽象：
/// - 原生平台（Windows / Android / macOS / iOS / Linux）落盘到系统安全存储；
/// - Web 端默认仅写入当前标签页会话存储（`sessionStorage`）并在关闭标签页后清除；
/// - 单元测试可注入 [InMemoryCredentialStore] 或自定义替身。
abstract class CredentialStore {
  /// 是否为仅当前会话/标签页有效的临时存储（例如 Web `sessionStorage`）。
  /// 临时存储不会在未获得用户显式开启前自动删除原有的持久化凭证。
  bool get isEphemeral => false;

  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// 纯内存凭证存储，用于单元测试或未开启持久化的控制器实例。
class InMemoryCredentialStore implements CredentialStore {
  InMemoryCredentialStore([
    Map<String, String>? initialValues,
    this.isEphemeral = false,
  ]) {
    if (initialValues != null) {
      _values.addAll(initialValues);
    }
  }

  @override
  final bool isEphemeral;

  final Map<String, String> _values = <String, String>{};

  Map<String, String> get snapshot => Map<String, String>.unmodifiable(_values);

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}
