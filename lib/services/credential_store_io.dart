import 'dart:io' show Platform;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'credential_store.dart';

/// 原生平台安全存储实现（Android Keystore / Windows DPAPI / Apple Keychain / libsecret）。
class FlutterSecureStorageCredentialStore implements CredentialStore {
  const FlutterSecureStorageCredentialStore([
    FlutterSecureStorage? storage,
  ]) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  bool get isEphemeral => false;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

CredentialStore createPlatformCredentialStore() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return InMemoryCredentialStore();
  }
  return const FlutterSecureStorageCredentialStore();
}
