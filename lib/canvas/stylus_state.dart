import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/mind_ink_stroke.dart';
import '../theme/node_palette.dart';

enum StylusInteractionMode { navigate, ink }

const penColorPresets = ['#1E293B', '#2563EB', '#0F766E', '#B45309', '#BE123C'];
const penWidthPresets = [1.8, 3.0, 4.8];
const highlighterColorPresets = ['#FDE047', '#6EE7B7', '#7DD3FC'];
const defaultHighlighterWidth = 14.0;

class StylusHoverState {
  const StylusHoverState({
    required this.viewportPos,
    this.inkTool,
    this.isEraser = false,
    required this.radius,
    required this.color,
  });
  final Offset viewportPos;
  final InkToolKind? inkTool;
  final bool isEraser;
  final double radius;
  final Color color;
  @override
  bool operator ==(Object other) =>
      other is StylusHoverState &&
      viewportPos == other.viewportPos &&
      inkTool == other.inkTool &&
      isEraser == other.isEraser &&
      radius == other.radius &&
      color == other.color;
  @override
  int get hashCode =>
      Object.hash(viewportPos, inkTool, isEraser, radius, color);
}

abstract interface class LiveInkStrokePainter {
  void paint(
    Canvas canvas, {
    required Color color,
    required double opacity,
    required bool isLightSurface,
    bool predictTip = true,
  });
}

class ActiveStylusStroke {
  const ActiveStylusStroke({
    required this.scope,
    this.anchorNodeId,
    this.pageIndex,
    required this.tool,
    required this.color,
    required this.strokeWidth,
    this.opacity = 1,
    required this.points,
    this.tessellator,
  });
  final InkStrokeScope scope;
  final String? anchorNodeId;
  final int? pageIndex;
  final InkToolKind tool;
  final Color color;
  final double strokeWidth, opacity;
  final List<InkPoint> points;
  final LiveInkStrokePainter? tessellator;
}

class ActiveBranchPullPreview {
  const ActiveBranchPullPreview({
    required this.sourceNodeId,
    required this.startViewport,
    required this.endViewport,
    required this.accentColor,
  });
  final String sourceNodeId;
  final Offset startViewport, endViewport;
  final Color accentColor;
}

class ActiveRelationshipPullPreview extends ActiveBranchPullPreview {
  const ActiveRelationshipPullPreview({
    required super.sourceNodeId,
    required super.startViewport,
    required super.endViewport,
    required super.accentColor,
    this.hoverTargetNodeId,
  });
  final String? hoverTargetNodeId;
}

const _keep = Object();

class ActiveStylusOverlay {
  const ActiveStylusOverlay({
    this.activeStroke,
    this.lassoPoints,
    this.branchPull,
    this.relationshipPull,
    this.hover,
    this.eraserPath,
  });
  static const empty = ActiveStylusOverlay();
  final ActiveStylusStroke? activeStroke;
  final List<Offset>? lassoPoints, eraserPath;
  final ActiveBranchPullPreview? branchPull;
  final ActiveRelationshipPullPreview? relationshipPull;
  final StylusHoverState? hover;
  ActiveStylusOverlay copyWith({
    Object? activeStroke = _keep,
    Object? lassoPoints = _keep,
    Object? branchPull = _keep,
    Object? relationshipPull = _keep,
    Object? hover = _keep,
    Object? eraserPath = _keep,
  }) => ActiveStylusOverlay(
    activeStroke: identical(activeStroke, _keep)
        ? this.activeStroke
        : activeStroke as ActiveStylusStroke?,
    lassoPoints: identical(lassoPoints, _keep)
        ? this.lassoPoints
        : lassoPoints as List<Offset>?,
    branchPull: identical(branchPull, _keep)
        ? this.branchPull
        : branchPull as ActiveBranchPullPreview?,
    relationshipPull: identical(relationshipPull, _keep)
        ? this.relationshipPull
        : relationshipPull as ActiveRelationshipPullPreview?,
    hover: identical(hover, _keep) ? this.hover : hover as StylusHoverState?,
    eraserPath: identical(eraserPath, _keep)
        ? this.eraserPath
        : eraserPath as List<Offset>?,
  );
}

class StylusController extends ChangeNotifier {
  StylusController({
    bool persistPreferences = false,
    SharedPreferences? preferences,
  }) : _persistent = persistPreferences || preferences != null {
    if (_persistent) {
      unawaited(_load(preferences));
    }
  }
  final bool _persistent;
  SharedPreferences? _prefs;
  final _pending = <String, Object>{};
  bool _disposed = false;
  static const _prefix = 'exmind.stylus.';
  Future<void> _load(SharedPreferences? preferences) async {
    try {
      final prefs = preferences ?? await SharedPreferences.getInstance();
      _prefs = prefs;
      // 加载完成前的用户操作优先于旧偏好。
      Object? read(String key) =>
          _pending.containsKey(key) ? null : prefs.get('$_prefix$key');
      _mode = StylusInteractionMode.values.firstWhere(
        (v) => v.name == read('mode'),
        orElse: () => _mode,
      );
      _activeTool = InkToolKind.values.firstWhere(
        (v) => v.name == read('activeTool'),
        orElse: () => _activeTool,
      );
      if (read('penColorHex') case final String value
          when NodePalette.parseHex(value) != null) {
        _penColorHex = value;
      }
      if (read('penWidth') case final double value
          when value.isFinite && value > 0) {
        _penWidth = value;
      }
      if (read('highlighterColorHex') case final String value
          when NodePalette.parseHex(value) != null) {
        _highlighterColorHex = value;
      }
      if (read('highlighterWidth') case final double value
          when value.isFinite && value > 0) {
        _highlighterWidth = value;
      }
      if (read('stylusOnlyDrawing') case final bool value) {
        _stylusOnlyDrawing = value;
      }
      if (read('scribbleEraseEnabled') case final bool value) {
        _scribbleEraseEnabled = value;
      }
      if (read('inkVisible') case final bool value) _inkVisible = value;
      if (read('toolbarCollapsed') case final bool value) {
        _toolbarCollapsed = value;
      }
      _pending.forEach(_save);
      _pending.clear();
      if (!_disposed) notifyListeners();
    } catch (e) {
      debugPrint('无法读取手写偏好 $e');
    }
  }

  void _save(String name, Object value) {
    if (!_persistent) return;
    final prefs = _prefs;
    if (prefs == null) {
      _pending[name] = value;
      return;
    }
    final key = '$_prefix$name';
    final write = switch (value) {
      bool v => prefs.setBool(key, v),
      double v => prefs.setDouble(key, v),
      _ => prefs.setString(key, value.toString()),
    };
    unawaited(
      write.catchError((Object e) {
        debugPrint('无法保存手写偏好 $e');
        return false;
      }),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  StylusInteractionMode _mode = StylusInteractionMode.navigate;
  StylusInteractionMode get mode => _mode;
  void setMode(StylusInteractionMode value) {
    if (value == _mode) return;
    _mode = value;
    _save('mode', value.name);
    notifyListeners();
  }

  InkToolKind _activeTool = InkToolKind.pen;
  InkToolKind get activeTool => _activeTool;
  void setActiveTool(InkToolKind value) {
    if (value == _activeTool) return;
    _activeTool = value;
    _save('activeTool', value.name);
    notifyListeners();
  }

  String _penColorHex = '#2563EB';
  String get penColorHex => _penColorHex;
  void setPenColorHex(String value) {
    if (value == _penColorHex || NodePalette.parseHex(value) == null) return;
    _penColorHex = value;
    _save('penColorHex', value);
    notifyListeners();
  }

  double _penWidth = 3.0;
  double get penWidth => _penWidth;
  void setPenWidth(double value) {
    if (value == _penWidth || !value.isFinite || value <= 0) return;
    _penWidth = value;
    _save('penWidth', value);
    notifyListeners();
  }

  String _highlighterColorHex = '#FDE047';
  String get highlighterColorHex => _highlighterColorHex;
  void setHighlighterColorHex(String value) {
    if (value == _highlighterColorHex || NodePalette.parseHex(value) == null) {
      return;
    }
    _highlighterColorHex = value;
    _save('highlighterColorHex', value);
    notifyListeners();
  }

  double _highlighterWidth = defaultHighlighterWidth;
  double get highlighterWidth => _highlighterWidth;
  void setHighlighterWidth(double value) {
    if (value == _highlighterWidth || !value.isFinite || value <= 0) return;
    _highlighterWidth = value;
    _save('highlighterWidth', value);
    notifyListeners();
  }

  bool _stylusOnlyDrawing = true;
  bool get stylusOnlyDrawing => _stylusOnlyDrawing;
  void setStylusOnlyDrawing(bool value) {
    if (value == _stylusOnlyDrawing) return;
    _stylusOnlyDrawing = value;
    _save('stylusOnlyDrawing', value);
    notifyListeners();
  }

  void toggleStylusOnlyDrawing() => setStylusOnlyDrawing(!stylusOnlyDrawing);
  bool _scribbleEraseEnabled = true;
  bool get scribbleEraseEnabled => _scribbleEraseEnabled;
  void setScribbleEraseEnabled(bool value) {
    if (value == _scribbleEraseEnabled) return;
    _scribbleEraseEnabled = value;
    _save('scribbleEraseEnabled', value);
    notifyListeners();
  }

  void toggleScribbleEraseEnabled() =>
      setScribbleEraseEnabled(!scribbleEraseEnabled);
  bool _inkVisible = true;
  bool get inkVisible => _inkVisible;
  void setInkVisible(bool value) {
    if (value == _inkVisible) return;
    _inkVisible = value;
    _save('inkVisible', value);
    notifyListeners();
  }

  void toggleInkVisible() => setInkVisible(!inkVisible);
  bool _toolbarCollapsed = false;
  bool get toolbarCollapsed => _toolbarCollapsed;
  void setToolbarCollapsed(bool value) {
    if (value == _toolbarCollapsed) return;
    _toolbarCollapsed = value;
    _save('toolbarCollapsed', value);
    notifyListeners();
  }

  void toggleToolbarCollapsed() => setToolbarCollapsed(!toolbarCollapsed);
  bool _drawing = false;
  bool get isActivelyDrawing => _drawing;
  void setActivelyDrawing(bool value) {
    if (_drawing == value || _disposed) return;
    _drawing = value;
    notifyListeners();
  }

  bool get _highlight => activeTool == InkToolKind.highlighter;
  String get activeStrokeColorHex =>
      _highlight ? highlighterColorHex : penColorHex;
  double get activeStrokeWidth => _highlight ? highlighterWidth : penWidth;
  double get activeStrokeOpacity => _highlight ? 0.58 : 1;
  static Color resolveDisplayColor(
    String hex, {
    required bool isDark,
    required InkToolKind tool,
  }) {
    final color = NodePalette.parseHex(hex) ?? const Color(0xff2563eb);
    if (tool != InkToolKind.pen && tool != InkToolKind.ballpoint) return color;
    const dark = Color(0xff1e293b), light = Color(0xfff1f5f9);
    if (isDark && (color == dark || color == const Color(0xff1f2937))) {
      return light;
    }
    if (!isDark && (color == light || color == const Color(0xffe5e7eb))) {
      return dark;
    }
    return color;
  }
}
