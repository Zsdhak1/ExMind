import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../theme/theme.dart';

/// Subtree-wide rendering preference. Local opt-outs take precedence.
class AetherShaderScope extends InheritedWidget {
  const AetherShaderScope({
    super.key,
    required this.forceFallback,
    required super.child,
  });
  final bool forceFallback;
  @override
  bool updateShouldNotify(AetherShaderScope oldWidget) =>
      forceFallback != oldWidget.forceFallback;
}

/// Share compiled programs only. Each widget owns mutable uniforms.
mixin RuntimeShader<T extends StatefulWidget> on State<T> {
  static final _programs = <String, Future<FragmentProgram>>{};
  static final _ready = <String, FragmentProgram>{};
  static Future<void> preload(
    String asset, {
    String prefix = 'packages/aether_ui/',
  }) async {
    final key = '$prefix$asset';
    final future = _programs.putIfAbsent(
      key,
      () => FragmentProgram.fromAsset('${prefix}shaders/$asset.frag'),
    );
    try {
      _ready[asset] = await future;
    } catch (_) {
      if (identical(_programs[key], future)) {
        unawaited(_programs.remove(key));
      }
      rethrow;
    }
  }

  FragmentShader? _shader;
  bool _requested = false, _failed = false;
  FragmentShader? _create(String asset, FragmentProgram program) {
    try {
      return program.fragmentShader();
    } on Object catch (error) {
      _failed = true;
      debugPrint('Aether Canvas fallback ($asset): $error');
      return null;
    }
  }

  FragmentShader? shaderFor(String asset, {required bool forceFallback}) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AetherShaderScope>();
    final themeFallback =
        scope == null &&
        (AetherTheme.maybeOf(
              context,
              AetherThemeAspect.performance,
            )?.performance.forceShaderFallback ??
            false);
    if (_failed ||
        forceFallback ||
        (scope?.forceFallback ?? false) ||
        themeFallback) {
      return null;
    }
    final ready = _ready[asset];
    if (ready != null) return _shader ??= _create(asset, ready);
    if (WidgetsBinding.instance is! WidgetsFlutterBinding) {
      return null;
    }
    if (!_requested) {
      _requested = true;
      unawaited(_load(asset));
    }
    return _shader;
  }

  Future<void> _load(String asset) async {
    try {
      await preload(asset);
      if (mounted && _shader == null) {
        setState(() => _shader = _create(asset, _ready[asset]!));
      }
    } on Object catch (error) {
      _failed = true;
      debugPrint('Aether Canvas fallback ($asset): $error');
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }
}

extension ShaderColors on FragmentShader {
  void setColor(int offset, Color color) {
    setFloat(offset, color.r);
    setFloat(offset + 1, color.g);
    setFloat(offset + 2, color.b);
    setFloat(offset + 3, color.a);
  }
}
