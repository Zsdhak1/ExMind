part of 'mind_map_canvas.dart';

extension _MindMapCanvasStylusExt on _MindMapCanvasState {
  bool _isFingerTouch(PointerDeviceKind? kind) =>
      kind == PointerDeviceKind.touch;
  bool _isStylusKind(PointerDeviceKind? kind) =>
      kind == PointerDeviceKind.stylus ||
      kind == PointerDeviceKind.invertedStylus;
  bool _isTouchLike(PointerDeviceKind? kind) =>
      _isFingerTouch(kind) || _isStylusKind(kind);

  bool get _isPalmRejected =>
      _activeStylusPointerId != null ||
      (_lastStylusUpAt != null &&
          DateTime.now().difference(_lastStylusUpAt!) <
              const Duration(milliseconds: 220));

  Rect _localInkBounds(MindInkStroke stroke) {
    final cached = _strokeBounds[stroke];
    if (cached != null) return cached;
    final first = stroke.points.first.toOffset();
    var bounds = Rect.fromPoints(first, first);
    for (final point in stroke.points.skip(1)) {
      final p = point.toOffset();
      bounds = bounds.expandToInclude(Rect.fromPoints(p, p));
    }
    return _strokeBounds[stroke] = bounds.inflate(stroke.strokeWidth);
  }

  Offset _inkWorld(Offset local) => (local - _panOffset) / _scale;
  String? _inkNodeAt(Offset local) {
    final world = _inkWorld(local);
    for (final entry in _latestLayout.nodeRects.entries) {
      if (entry.value.contains(world)) return entry.key;
    }
    return null;
  }

  bool _isInsideInlinePdfPreviewArea(String id, Offset local) {
    final node = widget.controller.activeProject?.nodes[id];
    if (node == null ||
        node.kind != NodeKind.file ||
        node.isContentCollapsed ||
        node.payload?.fileDisplayMode != FileNodeDisplayMode.inlinePreview) {
      return false;
    }
    final ref = node.payload?.fileRef;
    final rect = _latestLayout.nodeRects[id]!;
    return describeFileType(ref?.name ?? node.title, ref?.mimeType).category ==
            'pdf' &&
        Rect.fromLTRB(
          rect.left,
          rect.top + 34,
          rect.right,
          rect.bottom - 28,
        ).contains(_inkWorld(local));
  }

  bool _sideButton(PointerEvent e) =>
      e.buttons & (kPrimaryStylusButton | kSecondaryStylusButton) != 0;

  void _hoverPen(PointerHoverEvent? e) {
    final c = widget.stylusController;
    final old = _stylusOverlayNotifier.value;
    if (widget.controller.isPresenting ||
        e == null ||
        c == null ||
        (!_isStylusKind(e.kind) &&
            !(e.kind == PointerDeviceKind.mouse &&
                c.mode == StylusInteractionMode.ink))) {
      if (old.hover != null) {
        _stylusOverlayNotifier.value = old.copyWith(hover: null);
      }
      return;
    }
    final ink = c.mode == StylusInteractionMode.ink;
    final erase =
        e.kind == PointerDeviceKind.invertedStylus ||
        (ink && (_sideButton(e) || c.activeTool == InkToolKind.eraser));
    final theme = Theme.of(context);
    _stylusOverlayNotifier.value = old.copyWith(
      hover: StylusHoverState(
        viewportPos: e.localPosition,
        isEraser: erase,
        // 使用普通圆环，避免导航光标额外绘制十字线。
        inkTool: ink ? c.activeTool : InkToolKind.pen,
        radius: erase
            ? 10
            : ink
            ? c.activeStrokeWidth / 2
            : 7,
        color: erase
            ? const Color(0xffab6262)
            : ink
            ? StylusController.resolveDisplayColor(
                c.activeStrokeColorHex,
                isDark: theme.brightness == Brightness.dark,
                tool: c.activeTool,
              )
            : theme.colorScheme.primary,
      ),
    );
  }

  // Listener 仍接收原始事件，已接管的指针退出卡片拖动和空白菜单竞争。
  void _claimPointer(int pointer) {
    GestureBinding.instance.gestureArena
        .add(pointer, const _PenArenaMember())
        .resolve(GestureDisposition.accepted);
  }

  bool _startPen(PointerDownEvent e) {
    _hoverPen(null);
    final pen = _isStylusKind(e.kind);
    final finger = _isFingerTouch(e.kind);
    final c = widget.stylusController;
    final mouse = c?.mode == StylusInteractionMode.ink &&
        e.kind == PointerDeviceKind.mouse &&
        e.buttons == kPrimaryMouseButton;
    if (!pen && !finger && !mouse) return false;
    if (finger) {
      if (_isPalmRejected) {
        _claimPointer(e.pointer);
        return true;
      }
      _activeTouchPointers[e.pointer] = e.localPosition;
      if (_activeTouchPointers.length >= 2) {
        _cancelPen();
        _syncPinchStart();
        return true;
      }
      if (widget.controller.isPresenting) return false;
    } else if (widget.controller.isPresenting) {
      return false;
    } else if (mouse) {
      if (_gesture != null || _activeStylusPointerId != null) {
        _claimPointer(e.pointer);
        return true;
      }
    } else {
      if (_activeStylusPointerId != null) {
        _claimPointer(e.pointer);
        return true;
      }
      _cancelPen();
      _activeStylusPointerId = e.pointer;
      if (_activeTouchPointers.isNotEmpty) {
        _suppressTouchAfterPinch = true;
        _isMultiTouchActive = false;
      }
    }
    final start = e.localPosition;
    final source = _inkNodeAt(start);
    if (source != null && _isInsideInlinePdfPreviewArea(source, start)) {
      // 子层 Listener 已收到原始事件。只阻止外层卡片拖动，不创建画布笔势。
      _claimPointer(e.pointer);
      return true;
    }
    final ink = c?.mode == StylusInteractionMode.ink;
    if (finger &&
        (!ink ||
            c!.stylusOnlyDrawing ||
            _isMultiTouchActive ||
            _suppressTouchAfterPinch)) {
      return false;
    }

    final rect = _latestLayout.nodeRects[source];
    final _PenAction action;
    if (e.kind == PointerDeviceKind.invertedStylus ||
        (ink && (_sideButton(e) || c!.activeTool == InkToolKind.eraser))) {
      action = _PenAction.erase;
    } else if (ink) {
      action = _PenAction.write;
    } else if (_isAddingRelationship || _isConnectingToParent) {
      return false;
    } else if (source == null) {
      action = _PenAction.lasso;
    } else if (_sideButton(e)) {
      action = _PenAction.relationship;
    } else if (!rect!.deflate(14 / _scale).contains(_inkWorld(start))) {
      action = _PenAction.branch;
    } else {
      return false;
    }

    _claimPointer(e.pointer);
    final theme = Theme.of(context);
    final rootId = widget.controller.activeProject?.rootNodeId;
    _inkSmoother.reset();
    final g = _gesture = _PenGesture(
      pointer: e.pointer,
      action: action,
      source: source,
      start: start,
      origin:
          rect?.topLeft ??
          _latestLayout.nodeRects[rootId]?.center ??
          Offset.zero,
      accent: theme.colorScheme.primary,
      ink: ink,
      controller: c,
      dark: theme.brightness == Brightness.dark,
    );
    if (ink || action == _PenAction.erase) c?.setActivelyDrawing(true);
    _samplePen(g, e);
    return true;
  }

  void _samplePen(_PenGesture g, PointerEvent e) {
    final p = e.localPosition;
    final previous = g.path.lastOrNull ?? p;
    final finishing = e is PointerUpEvent && g.action == _PenAction.write;
    if (g.path.isNotEmpty && p == previous && !finishing) return;
    g.path.add(p);
    final distance = (p - g.start).distance;
    final notifier = _stylusOverlayNotifier;
    switch (g.action) {
      case _PenAction.write:
        final sample = finishing
            ? InkPoint(p.dx, p.dy, p: g.points.last.p)
            : _inkSmoother.sampleFromEvent(e, p);
        final point = _inkWorld(sample.toOffset()) - g.origin;
        if (g.points.lastOrNull?.toOffset() == point) return;
        final inkPoint = InkPoint(point.dx, point.dy, p: sample.p);
        g.points.add(inkPoint);
        g.tessellator?.addPoint(inkPoint);
        notifier.value = ActiveStylusOverlay(
          activeStroke: ActiveStylusStroke(
            scope: g.scope,
            anchorNodeId: g.source,
            tool: g.tool,
            color: g.color,
            strokeWidth: g.width,
            opacity: g.opacity,
            points: g.points,
            tessellator: g.tessellator,
          ),
        );
      case _PenAction.erase:
        _collectInkHits(g, previous, p);
        notifier.value = ActiveStylusOverlay(eraserPath: g.path);
      case _PenAction.lasso:
        if (distance > 10 || notifier.value.lassoPoints != null) {
          notifier.value = ActiveStylusOverlay(lassoPoints: g.path);
        }
      case _PenAction.branch:
        notifier.value = distance > 36 && _inkNodeAt(p) == null
            ? ActiveStylusOverlay(
                branchPull: ActiveBranchPullPreview(
                  sourceNodeId: g.source!,
                  startViewport: g.start,
                  endViewport: p,
                  accentColor: g.accent,
                ),
              )
            : ActiveStylusOverlay.empty;
      case _PenAction.relationship:
        final target = _inkNodeAt(p);
        final rects = _latestLayout.nodeRects;
        Offset anchor(String id, Offset local) {
          final rect = rects[id]!;
          final a = MindRelationship.normalizeAnchorOnRect(
            rect,
            _inkWorld(local),
          );
          return _panOffset +
              MindRelationship.resolveAnchorPoint(rect, a) * _scale;
        }
        if (rects[g.source] == null) return;
        final hit = target == g.source ? null : target;
        notifier.value = ActiveStylusOverlay(
          relationshipPull: ActiveRelationshipPullPreview(
            sourceNodeId: g.source!,
            startViewport: anchor(g.source!, p),
            endViewport: hit == null ? p : anchor(hit, p),
            hoverTargetNodeId: hit,
            accentColor: g.accent,
          ),
        );
    }
  }

  void _collectInkHits(
    _PenGesture g,
    Offset from,
    Offset to, {
    bool scribble = false,
  }) {
    final project = widget.controller.activeProject;
    if (project == null) return;
    final rects = _latestLayout.nodeRects;
    final steps = math.max(1, ((to - from).distance / 4).ceil());
    bool intersects(List<Offset> path, double radius) {
      for (var i = 0; i <= steps; i++) {
        if (MindInkStroke.hitTestPolyline(
          path,
          _inkWorld(Offset.lerp(from, to, i / steps)!),
          radius,
        )) {
          return true;
        }
      }
      return false;
    }

    for (final s in project.inkStrokes) {
      if (g.controller?.inkVisible == false) break;
      if (s.scope == InkStrokeScope.pdfPage || g.erased.contains(s.id)) {
        continue;
      }
      if (scribble && (s.scope != g.scope || s.anchorNodeId != g.source)) {
        continue;
      }
      final origin = s.scope == InkStrokeScope.canvas
          ? rects[project.rootNodeId]?.center ?? Offset.zero
          : rects[s.anchorNodeId]?.topLeft;
      if (origin == null) continue;
      if (s.points.isEmpty ||
          !_localInkBounds(s)
              .shift(origin)
              .overlaps(
                Rect.fromPoints(
                  _inkWorld(from),
                  _inkWorld(to),
                ).inflate(10 / _scale),
              )) {
        continue;
      }
      final path = g.paths.putIfAbsent(
        s.id,
        () => [for (final sample in s.points) origin + sample.toOffset()],
      );
      if (intersects(path, (scribble ? 3 : 10) / _scale + s.strokeWidth / 2)) {
        g.erased.add(s.id);
      }
    }
    if (g.ink) return;
    if (g.erased.isNotEmpty) {
      widget.controller.removeInkStrokesByIds(g.erased);
      g.erased.clear();
    }
    for (final r in _inkRelationships) {
      final id = r.relationship.id;
      if (g.deleted.contains(id)) continue;
      final path = g.curves.putIfAbsent(
        id,
        () => [for (var i = 0; i <= 48; i++) _curvePoint(r, i / 48)],
      );
      if (intersects(path, 10 / _scale)) {
        g.deleted.add(id);
        widget.controller.deleteRelationship(id);
      }
    }
  }

  Offset _curvePoint(ResolvedRelationshipGeometry r, double t) {
    final u = 1 - t;
    return r.start * (u * u * u) +
        r.control1 * (3 * u * u * t) +
        r.control2 * (3 * u * t * t) +
        r.end * (t * t * t);
  }

  void _commitPen(_PenGesture g) {
    final ctrl = widget.controller;
    final overlay = _stylusOverlayNotifier.value;
    final rects = _latestLayout.nodeRects;
    switch (g.action) {
      case _PenAction.write:
        final world = g.path.map(_inkWorld).toList();
        if ((g.tool == InkToolKind.pen || g.tool == InkToolKind.ballpoint) &&
            g.controller!.scribbleEraseEnabled &&
            MindInkStroke.isScribbleEraseGesture(world)) {
          for (var i = 1; i < g.path.length; i++) {
            _collectInkHits(g, g.path[i - 1], g.path[i], scribble: true);
          }
          if (g.erased.isNotEmpty) {
            ctrl.removeInkStrokesByIds(g.erased.toList());
            return;
          }
        }
        final now = DateTime.now().toUtc();
        ctrl.addInkStroke(
          MindInkStroke(
            id: 'ink_${now.microsecondsSinceEpoch}_${_inkSeq++}',
            createdAt: now,
            scope: g.scope,
            anchorNodeId: g.source,
            tool: g.tool,
            colorHex: g.hex,
            strokeWidth: g.width,
            opacity: g.opacity,
            points: MindInkStroke.simplifyRdp(
              g.points,
              epsilon: 1.2 / _scale.clamp(0.4, 3.0),
            ),
          ),
        );
      case _PenAction.erase:
        if (g.erased.isNotEmpty) ctrl.removeInkStrokesByIds(g.erased);
      case _PenAction.lasso:
        final hits = overlay.lassoPoints == null
            ? <String>{}
            : MindInkStroke.hitTestLassoNodes(
                g.path.map(_inkWorld).toList(),
                rects,
              );
        ctrl.setSelectedNodes(hits, primaryId: hits.firstOrNull);
      case _PenAction.branch:
        if (overlay.branchPull != null) {
          ctrl.addChildNode(g.source!);
        } else if ((g.path.last - g.start).distance < 10) {
          ctrl.selectNode(g.source!);
        }
      case _PenAction.relationship:
        final pull = overlay.relationshipPull;
        final target = pull?.hoverTargetNodeId;
        if (target == null || rects[g.source] == null || rects[target] == null) {
          return;
        }
        ctrl.addRelationship(
          g.source!,
          target,
          sourceAnchor: MindRelationship.normalizeAnchorOnRect(
            rects[g.source]!,
            _inkWorld(pull!.startViewport),
          ),
          targetAnchor: MindRelationship.normalizeAnchorOnRect(
            rects[target]!,
            _inkWorld(pull.endViewport),
          ),
        );
    }
  }

  void _cancelPen({bool defer = false}) {
    final g = _gesture;
    _gesture = null;
    _stylusOverlayNotifier.value = ActiveStylusOverlay.empty;
    if (g == null || (!g.ink && g.action != _PenAction.erase)) return;
    if (defer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_gesture == null) g.controller?.setActivelyDrawing(false);
      });
    } else {
      g.controller?.setActivelyDrawing(false);
    }
  }

  void _endPen(PointerEvent event) {
    if (event.pointer == _activeStylusPointerId) {
      _activeStylusPointerId = null;
      _lastStylusUpAt = DateTime.now();
    }
    final g = _gesture;
    if (g == null || event.pointer != g.pointer) return;
    try {
      if (event is PointerUpEvent) {
        _samplePen(g, event);
        _commitPen(g);
      }
    } finally {
      _cancelPen();
    }
  }

  Widget? _relationshipCandidate(ActiveStylusOverlay overlay, Color accent) {
    final target = overlay.relationshipPull?.hoverTargetNodeId;
    final rect = _latestLayout.nodeRects[target];
    if (rect == null) return null;
    return Stack(
      children: [
        Positioned.fromRect(
          rect: Rect.fromPoints(
            _panOffset + rect.topLeft * _scale,
            _panOffset + rect.bottomRight * _scale,
          ).inflate(4),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.08),
              border: Border.all(color: accent, width: 2),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      ],
    );
  }
}

enum _PenAction { write, erase, lasso, branch, relationship }

class _PenArenaMember implements GestureArenaMember {
  const _PenArenaMember();
  @override
  void acceptGesture(int pointer) {}
  @override
  void rejectGesture(int pointer) {}
}

class _PenGesture {
  _PenGesture({
    required this.pointer,
    required this.action,
    required this.source,
    required this.start,
    required this.origin,
    required this.accent,
    required this.ink,
    required this.controller,
    required bool dark,
  }) : tool = controller?.activeTool ?? InkToolKind.pen,
       hex = controller?.activeStrokeColorHex ?? '#2563EB',
       width = controller?.activeStrokeWidth ?? 3,
       opacity = controller?.activeStrokeOpacity ?? 1 {
    color = StylusController.resolveDisplayColor(hex, isDark: dark, tool: tool);
    tessellator = action == _PenAction.write
        ? IncrementalInkStrokeTessellator(tool: tool, baseWidth: width)
        : null;
  }
  final int pointer;
  final _PenAction action;
  final String? source;
  final Offset start, origin;
  final Color accent;
  final bool ink;
  final StylusController? controller;
  final InkToolKind tool;
  final String hex;
  final double width, opacity;
  late final Color color;
  late final IncrementalInkStrokeTessellator? tessellator;
  InkStrokeScope get scope =>
      source == null ? InkStrokeScope.canvas : InkStrokeScope.node;
  final path = <Offset>[];
  final points = <InkPoint>[];
  final erased = <String>{}, deleted = <String>{};
  final paths = <String, List<Offset>>{}, curves = <String, List<Offset>>{};
}
