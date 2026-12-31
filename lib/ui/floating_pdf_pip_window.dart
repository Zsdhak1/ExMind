import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/ink_layer_painter.dart';
import '../canvas/local_image_provider.dart';
import '../canvas/stylus_state.dart';
import '../models/mind_ink_stroke.dart';
import '../models/mind_node.dart';
import '../services/media_preview_service.dart';
import 'exmind_glyphs.dart';
import 'exmind_tooltip.dart';

/// 直接作为视口 Stack 的子项，窗口外不参与命中测试。
class FloatingPdfPipWindow extends StatefulWidget {
  const FloatingPdfPipWindow({
    super.key,
    required this.node,
    required this.viewportSize,
    required this.pdfStrokes,
    this.stylusController,
    required this.onChangePage,
    required this.onAddStroke,
    required this.onEraseStrokes,
    required this.onCreateNodeFromPage,
    required this.onExpandLightbox,
    required this.onClose,
    this.onResolveOnlineFileBytes,
    this.allowOfficeAutomation = true,
    this.topSafeInset = 56,
    this.bottomSafeInset = 68,
    this.leftSafeInset = 0,
    this.rightSafeInset = 0,
  });
  final MindNode node;
  final Size viewportSize;
  final List<MindInkStroke> pdfStrokes;
  final StylusController? stylusController;
  final void Function(int page, {int? pageCount, double? aspectRatio})
  onChangePage;
  final ValueChanged<MindInkStroke> onAddStroke;
  final ValueChanged<List<String>> onEraseStrokes;
  final ValueChanged<int> onCreateNodeFromPage;
  final VoidCallback onExpandLightbox, onClose;
  final Future<Uint8List?> Function(MindNode node)? onResolveOnlineFileBytes;
  final bool allowOfficeAutomation;
  final double topSafeInset, bottomSafeInset;
  final double leftSafeInset, rightSafeInset;
  @override
  State<FloatingPdfPipWindow> createState() => _FloatingPdfPipWindowState();
}

class _FloatingPdfPipWindowState extends State<FloatingPdfPipWindow> {
  Size _size = const Size(360, 480);
  Offset? _offset;
  int _page = 1, _totalPages = 1, _request = 0;
  FilePreviewResult? _result;
  Future<Uint8List?>? _online;
  static String _source(MindNode node) {
    final p = node.payload;
    return [
      p?.remoteContentHash ?? '',
      p?.remoteFileSha ?? '',
      p?.remoteFileId ?? '',
      p?.onlineDownloadUrl ?? '',
      p?.onlineViewUrl ?? '',
      p?.remoteRepoPath ?? '',
      p?.fileRef?.name ?? node.title,
    ].join('|');
  }

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(FloatingPdfPipWindow old) {
    super.didUpdateWidget(old);
    final a = old.node, b = widget.node;
    if (a.id != b.id ||
        _source(a) != _source(b) ||
        a.payload?.fileRef?.localPath != b.payload?.fileRef?.localPath) {
      _open();
    } else if (a.payload?.previewPage != b.payload?.previewPage &&
        b.payload?.previewPage != _page) {
      _load(b.payload?.previewPage ?? 1);
    }
  }

  void _open() {
    _online = null;
    final p = widget.node.payload;
    _totalPages = math.max(p?.pageCount ?? 1, p?.previewPage ?? 1);
    _load(p?.previewPage ?? 1);
  }

  Future<FilePreviewResult> _fetch(int page) async {
    final node = widget.node, p = node.payload, ref = p?.fileRef;
    final path = ref?.localPath?.trim(), name = ref?.name ?? node.title;
    final service = MediaPreviewService.instance;
    final resolve = widget.onResolveOnlineFileBytes;
    if (service.supportsLocalMedia &&
        path != null &&
        path.isNotEmpty &&
        await localFileExistsAsync(path)) {
      return service.loadFilePreview(
        localPath: path,
        fileName: name,
        mimeType: ref?.mimeType,
        page: page,
        targetWidth: 1280,
        allowOfficeAutomation: widget.allowOfficeAutomation,
      );
    }
    if (p?.onlineViewable == true &&
        p?.hasOnlineSource == true &&
        resolve != null) {
      final key = _source(node);
      final cached = service.getCachedBytesPreviewSync(
        cacheKey: key,
        page: page,
        targetWidth: 1280,
      );
      if (cached != null && cached.status == FilePreviewStatus.readyImage) {
        return cached;
      }
      final bytes = await (_online ??= resolve(node));
      if (bytes != null && bytes.isNotEmpty) {
        return service.loadFilePreviewFromBytes(
          cacheKey: key,
          bytes: bytes,
          fileName: name,
          mimeType: ref?.mimeType,
          page: page,
          targetWidth: 1280,
        );
      }
    }
    return const FilePreviewResult(status: FilePreviewStatus.missing);
  }

  Future<void> _load(int page) async {
    final token = ++_request;
    _page = math.max(1, page);
    _result = null;
    FilePreviewResult result;
    try {
      result = await _fetch(_page);
    } catch (_) {
      result = const FilePreviewResult(status: FilePreviewStatus.error);
    }
    if (!mounted || token != _request) return;
    final ready =
        result.status == FilePreviewStatus.readyImage &&
        result.imageBytes != null;
    setState(() {
      _result = result;
      if (ready) {
        _totalPages = math.max(1, result.pageCount);
        _page = result.pageIndex.clamp(1, _totalPages);
      }
    });
    if (ready) {
      widget.onChangePage(
        _page,
        pageCount: _totalPages,
        aspectRatio: result.aspectRatio,
      );
    }
  }

  void _flip(int delta) {
    final next = _page + delta;
    if (next < 1 || next > _totalPages) return;
    setState(() {
      _load(next);
    });
  }

  Widget _content() {
    final result = _result;
    if (result == null) {
      return const Center(
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    final bytes = result.imageBytes;
    if (result.status != FilePreviewStatus.readyImage || bytes == null) {
      return Center(
        child: AetherButton(
          label: result.status == FilePreviewStatus.missing
              ? '文件不可用，重试'
              : '加载失败，重试',
          variant: AetherButtonVariant.text,
          onPressed: () => setState(() {
            _online = null;
            _load(_page);
          }),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.memory(
          bytes,
          fit: BoxFit.contain,
          errorBuilder: (_, error, stack) =>
              const Center(child: Text('无法显示此页')),
        ),
        PdfPageInkOverlay(
          nodeId: widget.node.id,
          pageIndex: _page,
          strokes: [
            for (final s in widget.pdfStrokes)
              if (s.pageIndex == _page &&
                  s.anchorNodeId == widget.node.id &&
                  s.scope == InkStrokeScope.pdfPage)
                s,
          ],
          // 预览服务会限制渲染高度，页面比例不一定等于输出图像比例。
          imageNaturalSize: null,
          imageBytes: bytes,
          stylusController: widget.stylusController,
          onFlipPage: _flip,
          onAddStroke: widget.onAddStroke,
          onEraseStrokes: widget.onEraseStrokes,
          onTapFallback: widget.onExpandLightbox,
        ),
      ],
    );
  }

  Widget _button(
    String key,
    String label,
    AetherIconName icon,
    VoidCallback? action,
  ) => SizedBox.square(
    dimension: 32,
    child: ExMindTooltip(
      message: label,
      child: AetherIconButton(
        key: ValueKey(key),
        icon: icon,
        semanticLabel: label,
        size: AetherControlSize.small,
        onPressed: action,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final view = widget.viewportSize;
    if (view.isEmpty) return const SizedBox.shrink();
    final colors = AetherTheme.colorsOf(context);
    final left = widget.leftSafeInset.clamp(0.0, view.width).toDouble();
    final right = (view.width - widget.rightSafeInset)
        .clamp(left, view.width)
        .toDouble();
    final availWidth = math.max(0.0, right - left);
    final maxWidth = availWidth > 0
        ? math.min(view.width * 0.72, availWidth)
        : math.min(view.width * 0.72, view.width);
    final maxHeight = view.height * 0.82;
    final minWidth = math.min(260.0, maxWidth),
        minHeight = math.min(300.0, maxHeight);
    final top = widget.topSafeInset
        .clamp(0.0, math.max(0.0, view.height - minHeight))
        .toDouble();
    final bottom = (view.height - widget.bottomSafeInset)
        .clamp(top + minHeight, math.max(top + minHeight, view.height))
        .toDouble();
    final width = _size.width.clamp(minWidth, maxWidth).toDouble(),
        height = _size.height
            .clamp(
              minHeight,
              math.min(maxHeight, math.max(minHeight, bottom - top)),
            )
            .toDouble();
    final minX = left;
    final maxX = math.max(minX, right - width);
    Offset bound(Offset p) => Offset(
      p.dx.clamp(minX, maxX).toDouble(),
      p.dy.clamp(top, math.max(top, bottom - height)).toDouble(),
    );
    final position = bound(_offset ?? Offset(right - width - 16, top + 8));
    void applySizePreset(Size preset) {
      final nextW = preset.width.clamp(minWidth, maxWidth).toDouble();
      final nextH = preset.height
          .clamp(
            minHeight,
            math.min(maxHeight, math.max(minHeight, bottom - top)),
          )
          .toDouble();
      final nextMaxX = math.max(minX, right - nextW);
      final curPos = _offset ?? position;
      setState(() {
        _size = Size(nextW, nextH);
        _offset = Offset(
          curPos.dx.clamp(minX, nextMaxX).toDouble(),
          curPos.dy.clamp(top, math.max(top, bottom - nextH)).toDouble(),
        );
      });
    }

    void snapToCorner(Offset target) {
      setState(() {
        _offset = bound(target);
      });
    }

    void nudgePosition(Offset delta) {
      setState(() {
        _offset = bound((_offset ?? position) + delta);
      });
    }

    final windowControlItems = <AetherMenuEntry>[
      AetherMenuItem(
        '移至左上角',
        onPressed: () => snapToCorner(Offset(left + 16, top + 8)),
      ),
      AetherMenuItem(
        '移至右上角',
        onPressed: () => snapToCorner(Offset(right - width - 16, top + 8)),
      ),
      AetherMenuItem(
        '移至左下角',
        onPressed: () => snapToCorner(Offset(left + 16, bottom - height - 8)),
      ),
      AetherMenuItem(
        '移至右下角',
        onPressed: () =>
            snapToCorner(Offset(right - width - 16, bottom - height - 8)),
      ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '上移',
        icon: AetherIcons.arrowUpward,
        keepOpen: true,
        onPressed: () => nudgePosition(const Offset(0, -32)),
      ),
      AetherMenuItem(
        '下移',
        icon: AetherIcons.arrowDownward,
        keepOpen: true,
        onPressed: () => nudgePosition(const Offset(0, 32)),
      ),
      AetherMenuItem(
        '左移',
        icon: AetherIcons.arrowBack,
        keepOpen: true,
        onPressed: () => nudgePosition(const Offset(-32, 0)),
      ),
      AetherMenuItem(
        '右移',
        icon: AetherIcons.arrowForward,
        keepOpen: true,
        onPressed: () => nudgePosition(const Offset(32, 0)),
      ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '紧凑 (280 × 360)',
        checked: (width - 280).abs() < 2 && (height - 360).abs() < 2,
        onPressed: () => applySizePreset(const Size(280, 360)),
      ),
      AetherMenuItem(
        '标准 (360 × 480)',
        checked: (width - 360).abs() < 2 && (height - 480).abs() < 2,
        onPressed: () => applySizePreset(const Size(360, 480)),
      ),
      AetherMenuItem(
        '大号 (480 × 620)',
        checked: (width - 480).abs() < 2 && (height - 620).abs() < 2,
        onPressed: () => applySizePreset(const Size(480, 620)),
      ),
    ];
    final radius = BorderRadius.circular(16);
    final title = widget.node.payload?.fileRef?.name ?? widget.node.title;
    final barHeight = math.min(40.0, height / 3);
    final gripWidth = math.min(width * 0.25, 32.0);
    final compactHeader = width < 320.0;
    final headerTitleContent = Row(
      children: [
        const ExMindGlyphIcon(ExMindGlyph.pdfPipWindow, size: 16),
        SizedBox(width: compactHeader ? 2 : 8),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        if (compactHeader)
          AetherIcon(
            AetherIcons.expandMore,
            size: 12,
            color: colors.onSurfaceVariant,
          ),
      ],
    );
    return Positioned(
      left: position.dx,
      top: position.dy,
      width: width,
      height: height,
      child: AetherSurfaceBox(
        key: const ValueKey('floating_pdf_pip_window'),
        borderRadius: radius,
        fill: colors.surfaceContainerLowest,
        elevation: 3,
        child: ClipRRect(
          borderRadius: radius,
          child: Column(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => _offset = position,
                onPanUpdate: (d) => setState(() {
                  _offset = bound((_offset ?? position) + d.delta);
                }),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: width,
                    minHeight: barHeight,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        SizedBox(width: compactHeader ? 4 : 8),
                        Expanded(
                          child: compactHeader
                              ? AetherMenu(
                                  adaptToMobileSheet: true,
                                  width: 224,
                                  items: windowControlItems,
                                  trigger: (_, open) => ExMindTooltip(
                                    message: '小窗位置与尺寸',
                                    child: _CompactPipControlsTrigger(
                                      key: const ValueKey(
                                        'pip_window_controls_btn',
                                      ),
                                      label: '小窗位置与尺寸',
                                      onPressed: open,
                                      child: headerTitleContent,
                                    ),
                                  ),
                                )
                              : headerTitleContent,
                        ),
                        _button(
                          'pip_prev_page_btn',
                          '上一页',
                          AetherIcons.chevronLeft,
                          _page > 1 ? () => _flip(-1) : null,
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: compactHeader ? 2 : 4,
                          ),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: math.min(
                                72.0,
                                math.max(
                                  32.0,
                                  width - (compactHeader ? 204.0 : 236.0),
                                ),
                              ),
                            ),
                            child: Text(
                              '$_page/$_totalPages',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                        _button(
                          'pip_next_page_btn',
                          '下一页',
                          AetherIcons.chevronRight,
                          _page < _totalPages ? () => _flip(1) : null,
                        ),
                        if (!compactHeader)
                          SizedBox.square(
                            dimension: 32,
                            child: AetherMenu(
                              adaptToMobileSheet: true,
                              width: 224,
                              items: windowControlItems,
                              trigger: (_, open) => ExMindTooltip(
                                message: '小窗位置与尺寸',
                                child: AetherIconButton(
                                  key: const ValueKey(
                                    'pip_window_controls_btn',
                                  ),
                                  icon: AetherIcons.moreVert,
                                  semanticLabel: '小窗位置与尺寸',
                                  size: AetherControlSize.small,
                                  onPressed: open,
                                ),
                              ),
                            ),
                          ),
                        _button(
                          'pip_expand_btn',
                          '全屏查看',
                          AetherIcons.fullscreen,
                          widget.onExpandLightbox,
                        ),
                        _button(
                          'pip_close_btn',
                          '关闭小窗',
                          AetherIcons.close,
                          widget.onClose,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ColoredBox(
                  color: colors.surfaceContainer,
                  child: SizedBox.expand(child: _content()),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: barHeight),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            '手指滑翻页 · 笔尖直批注',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: math.max(0.0, width - gripWidth),
                        ),
                        child: AetherButton(
                          key: const ValueKey('pip_create_node_btn'),
                          label: '从当前页新建节点',
                          size: AetherControlSize.small,
                          variant: AetherButtonVariant.text,
                          onPressed: () => widget.onCreateNodeFromPage(_page),
                        ),
                      ),
                      GestureDetector(
                        key: const ValueKey('pip_resize_handle'),
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (_) {
                          _offset = position;
                          _size = Size(width, height);
                        },
                        onPanUpdate: (d) => setState(() {
                          _size = Size(
                            (_size.width + d.delta.dx).clamp(
                              minWidth,
                              math.min(
                                maxWidth,
                                math.max(minWidth, right - position.dx),
                              ),
                            ),
                            (_size.height + d.delta.dy).clamp(
                              minHeight,
                              math.min(
                                maxHeight,
                                math.max(minHeight, bottom - position.dy),
                              ),
                            ),
                          );
                        }),
                        child: CustomPaint(
                          size: Size(gripWidth, barHeight),
                          painter: _Grip(colors.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Grip extends CustomPainter {
  const _Grip(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = size.bottomRight(Offset.zero) - const Offset(8, 8);
    canvas.drawPath(
      Path()
        ..moveTo(p.dx - 10, p.dy)
        ..lineTo(p.dx, p.dy - 10)
        ..lineTo(p.dx, p.dy)
        ..close(),
      Paint()..color = color.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(_Grip old) => color != old.color;
}

class _CompactPipControlsTrigger extends StatefulWidget {
  const _CompactPipControlsTrigger({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
  });

  final String label;
  final VoidCallback onPressed;
  final Widget child;

  @override
  State<_CompactPipControlsTrigger> createState() =>
      _CompactPipControlsTriggerState();
}

class _CompactPipControlsTriggerState
    extends State<_CompactPipControlsTrigger> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(6);
    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: FocusableActionDetector(
          onShowHoverHighlight: (v) => setState(() => _hovered = v),
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onPressed();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            onLongPress: widget.onPressed,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            child: AetherFocusRing(
              focused: _focused,
              borderRadius: borderRadius,
              child: AetherStateLayer(
                hovered: _hovered,
                pressed: _pressed,
                borderRadius: borderRadius,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 28),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
