/// 编译期注入的应用版本与构建标识元信息（供 Web 自动更新比对与版本展示共用）。
class AppVersionInfo {
  const AppVersionInfo({
    required this.version,
    required this.buildId,
    this.builtAt = '',
  });

  final String version;
  final String buildId;
  final String builtAt;

  /// 当前运行产物在编译阶段通过 `--dart-define` 注入的版本快照。
  static const AppVersionInfo current = AppVersionInfo(
    version: String.fromEnvironment(
      'EXMIND_APP_VERSION',
      defaultValue: '1.0.0',
    ),
    buildId: String.fromEnvironment(
      'EXMIND_BUILD_ID',
      defaultValue: 'dev-local',
    ),
    builtAt: String.fromEnvironment(
      'EXMIND_BUILT_AT',
      defaultValue: '',
    ),
  );

  bool get isDevBuild => buildId.trim().isEmpty || buildId == 'dev-local';

  /// 去除前导 `v` 与 `+build` 后缀后的纯 SemVer 版本串。
  String get normalizedVersion {
    final trimmed = version.trim();
    if (trimmed.isEmpty) return '';
    final stripped = trimmed.replaceFirst(RegExp(r'^[vV]'), '');
    final plusIdx = stripped.indexOf('+');
    return plusIdx >= 0 ? stripped.substring(0, plusIdx) : stripped;
  }

  /// 当前运行版本是否为预发布 / 测试版（包含 `-beta` / `-rc` / `-alpha` 等预发布标识）。
  bool get isPrerelease => normalizedVersion.contains('-');

  String get displayLabel =>
      isDevBuild ? 'v$version (本地开发)' : 'v$version ($buildId)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppVersionInfo &&
          version == other.version &&
          buildId == other.buildId &&
          builtAt == other.builtAt;

  @override
  int get hashCode => Object.hash(version, buildId, builtAt);

  @override
  String toString() => 'AppVersionInfo($displayLabel, builtAt: $builtAt)';
}
