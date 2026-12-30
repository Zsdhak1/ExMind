/// Windows 全局快速捕获快捷键配置与 Win32 `RegisterHotKey` 编码模型。
///
/// 纯 Dart 实现（不依赖 `dart:io`），支持序列化持久化、可读标签格式化以及预设冲突回退。
class QuickCaptureHotkey {
  const QuickCaptureHotkey({
    required this.modifiers,
    required this.virtualKey,
    required this.keyLabel,
  });

  // Win32 MOD_* 常量（与 WinUser.h 一致）
  static const int modAlt = 0x0001;
  static const int modControl = 0x0002;
  static const int modShift = 0x0004;
  static const int modWin = 0x0008;

  /// 默认快捷键：`Ctrl+Alt+N`（`VK_N = 0x4E`）。
  static const QuickCaptureHotkey defaultHotkey = QuickCaptureHotkey(
    modifiers: modControl | modAlt,
    virtualKey: 0x4E,
    keyLabel: 'N',
  );

  /// 供设置页一键切换的常用全局快捷键预设（便于冲突时快速改绑）。
  static const List<QuickCaptureHotkey> presets = <QuickCaptureHotkey>[
    defaultHotkey,
    QuickCaptureHotkey(
      modifiers: modControl | modShift,
      virtualKey: 0x20,
      keyLabel: 'Space',
    ),
    QuickCaptureHotkey(
      modifiers: modAlt | modShift,
      virtualKey: 0x4E,
      keyLabel: 'N',
    ),
    QuickCaptureHotkey(
      modifiers: modControl | modAlt,
      virtualKey: 0x20,
      keyLabel: 'Space',
    ),
    QuickCaptureHotkey(
      modifiers: modControl | modAlt,
      virtualKey: 0x43,
      keyLabel: 'C',
    ),
  ];

  final int modifiers;
  final int virtualKey;
  final String keyLabel;

  bool get hasCtrl => (modifiers & modControl) != 0;
  bool get hasAlt => (modifiers & modAlt) != 0;
  bool get hasShift => (modifiers & modShift) != 0;
  bool get hasWin => (modifiers & modWin) != 0;

  /// 至少包含一个修饰键且主键合法时才允许注册全局热键。
  bool get isValid => modifiers != 0 && virtualKey > 0 && keyLabel.isNotEmpty;

  /// 标准化可读组合键文本（如 `Ctrl+Alt+N`、`Ctrl+Shift+Space`）。
  String get displayLabel {
    final parts = <String>[
      if (hasCtrl) 'Ctrl',
      if (hasAlt) 'Alt',
      if (hasShift) 'Shift',
      if (hasWin) 'Win',
      keyLabel,
    ];
    return parts.join('+');
  }

  /// 从持久化字符串（如 `Ctrl+Alt+N`）解析为 [QuickCaptureHotkey]；无效时返回 null。
  static QuickCaptureHotkey? tryParse(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    final tokens = trimmed
        .split('+')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (tokens.length < 2) return null;

    var mods = 0;
    String? mainToken;
    for (final token in tokens) {
      switch (token.toLowerCase()) {
        case 'ctrl':
        case 'control':
          mods |= modControl;
        case 'alt':
        case 'option':
          mods |= modAlt;
        case 'shift':
          mods |= modShift;
        case 'win':
        case 'meta':
        case 'super':
          mods |= modWin;
        default:
          if (mainToken != null) return null;
          mainToken = token;
      }
    }
    if (mods == 0 || mainToken == null) return null;
    final resolved = _resolveVirtualKey(mainToken);
    if (resolved == null) return null;
    return QuickCaptureHotkey(
      modifiers: mods,
      virtualKey: resolved.vk,
      keyLabel: resolved.label,
    );
  }

  static ({int vk, String label})? _resolveVirtualKey(String token) {
    final upper = token.toUpperCase();
    if (upper.length == 1) {
      final code = upper.codeUnitAt(0);
      if ((code >= 0x41 && code <= 0x5A) || (code >= 0x30 && code <= 0x39)) {
        return (vk: code, label: upper);
      }
    }
    if (upper == 'SPACE' || upper == 'SPACEBAR') {
      return (vk: 0x20, label: 'Space');
    }
    if (upper == 'ENTER' || upper == 'RETURN') {
      return (vk: 0x0D, label: 'Enter');
    }
    if (upper == 'TAB') {
      return (vk: 0x09, label: 'Tab');
    }
    if (upper.startsWith('F') && upper.length >= 2 && upper.length <= 3) {
      final num = int.tryParse(upper.substring(1));
      if (num != null && num >= 1 && num <= 12) {
        return (vk: 0x6F + num, label: 'F$num');
      }
    }
    return null;
  }

  Map<String, Object?> toChannelArgs({required bool enabled}) =>
      <String, Object?>{
        'enabled': enabled,
        'modifiers': modifiers,
        'vk': virtualKey,
        'label': displayLabel,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QuickCaptureHotkey &&
          modifiers == other.modifiers &&
          virtualKey == other.virtualKey &&
          keyLabel == other.keyLabel;

  @override
  int get hashCode => Object.hash(modifiers, virtualKey, keyLabel);

  @override
  String toString() => displayLabel;
}
