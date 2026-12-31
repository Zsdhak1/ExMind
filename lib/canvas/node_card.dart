import 'dart:async';
import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import 'stylus_state.dart';
import '../theme/node_palette.dart';
import '../ui/exmind_tooltip.dart';
import '../ui/word_paste_helper.dart';
import 'functional_node_bodies.dart';
import 'markdown_node_content.dart';
import 'rich_node_body.dart';
import 'tree_layout_engine.dart';

enum NodeContextAction {
  addChild,
  addSibling,
  addSiblingAbove,
  insertParent,
  connectToParent,
  connectToRoot,
  moveToNode,
  detachFromParent,
  addRelationship,
  addBoundary,
  addSummary,
  drillDownBranch,
  insertFromTemplate,
  insertImageChild,
  insertFileChild,
  rename,
  editRichContent,
  convertNodeKind,
  saveAsTemplate,
  toggleContentCollapse,
  toggleFileDisplayMode,
  openMediaLightbox,
  toggleTask,
  toggleDeliverable,
  editStyle,
  copyStyle,
  pasteStyle,
  editNote,
  aiDecompose,
  aiExtractFromDocument,
  aiChat,
  harnessLink,
  copy,
  cut,
  paste,
  copyNodeId,
  duplicateSubtree,
  splitBranchToNewSheet,
  removeKeepingChildren,
  alignLeft,
  alignCenterX,
  alignRight,
  alignTop,
  alignCenterY,
  alignBottom,
  distributeHorizontal,
  distributeVertical,
  toggleCollapse,
  resetToAutoLayout,
  delete,
}

/// 胶囊节点最大圆角半径：单行节点保持完整半圆胶囊，展开长备注或变高时封顶，防止畸变成圆把四角按钮挤出底色。
const double kNodeCapsuleMaxCornerRadius =
    NodeShapeGeometry.capsuleMaxCornerRadius;

/// 单个思维导图节点卡片：支持 9 种节点形状、独立填充/边框、编号、对齐、
/// Markdown 富文本渲染与多行 IME 安全行内编辑。
class NodeCard extends StatefulWidget {
  const NodeCard({
    super.key,
    required this.node,
    required this.depth,
    required this.accentColor,
    required this.canvasStyle,
    required this.progress,
    required this.hiddenDescendantCount,
    this.numberLabel,
    required this.isSelected,
    this.selectedCount = 1,
    required this.isEditing,
    required this.isDimmed,
    required this.isBeingDragged,
    this.isPendingAi = false,
    this.isPendingAiKept = true,
    this.onTogglePendingAiKeep,
    this.hasCopiedStyle = false,
    this.expandLeft = false,
    required this.onTap,
    required this.onDoubleTap,
    required this.onToggleDone,
    required this.onToggleCollapse,
    this.onToggleNoteExpanded,
    required this.onCommitEdit,
    required this.onCancelEdit,
    this.onCommitAndAddChild,
    this.onAttachEditorHandlers,
    this.onDetachEditorHandlers,
    this.onAdjustFontSize,
    this.editReplaceInitialText,
    required this.onContextAction,
    this.onOpenContextMenu,
    this.onTapHarness,
    this.onToggleContentCollapsed,
    this.onSetFileDisplayMode,
    this.onOpenPdfPip,
    this.stylusController,
    this.pdfPageStrokes = const <MindInkStroke>[],
    this.onAddPdfStroke,
    this.onErasePdfStrokes,
    this.onChangeFilePage,
    this.onOpenFileExternal,
    this.onOpenMediaLightbox,
    this.onRelocateMedia,
    this.onResolveOnlineFileBytes,
    this.allowOfficeAutomation = true,
    this.onToggleChecklistItem,
    this.onEditRichContent,
    this.onOpenLinkExternal,
    this.onCodeCopied,
    this.isMultiTouchActive,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
    this.minEditHeight,
    this.wrapFooterMeta,
  });

  final VoidCallback? onOpenPdfPip;
  final StylusController? stylusController;
  final List<MindInkStroke> pdfPageStrokes;
  final ValueChanged<MindInkStroke>? onAddPdfStroke;
  final ValueChanged<List<String>>? onErasePdfStrokes;
  final MindNode node;
  final int depth;
  final Color accentColor;
  final CanvasStyle canvasStyle;
  final TaskProgress progress;
  final int hiddenDescendantCount;
  final String? numberLabel;
  final bool isSelected;
  final int selectedCount;
  final bool isEditing;
  final bool isDimmed;
  final bool isBeingDragged;
  final bool isPendingAi;
  final bool isPendingAiKept;
  final VoidCallback? onTogglePendingAiKeep;
  final bool hasCopiedStyle;
  final bool expandLeft;
  final bool allowOfficeAutomation;
  final double? minEditHeight;
  final bool? wrapFooterMeta;

  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback onToggleDone;
  final VoidCallback onToggleCollapse;
  final VoidCallback? onToggleNoteExpanded;
  final ValueChanged<String> onCommitEdit;
  final VoidCallback onCancelEdit;
  final ValueChanged<String>? onCommitAndAddChild;
  final void Function({
    bool Function(MdInlineFormat format)? applyInlineFormat,
    bool Function()? commitAndAddChild,
  })? onAttachEditorHandlers;
  final void Function({
    bool Function(MdInlineFormat format)? applyInlineFormat,
    bool Function()? commitAndAddChild,
  })? onDetachEditorHandlers;
  final ValueChanged<int>? onAdjustFontSize;
  final String? editReplaceInitialText;
  final ValueChanged<NodeContextAction> onContextAction;
  final ValueChanged<Offset>? onOpenContextMenu;
  final VoidCallback? onTapHarness;
  final VoidCallback? onToggleContentCollapsed;
  final ValueChanged<FileNodeDisplayMode>? onSetFileDisplayMode;
  final void Function(int page, {int? pageCount, double? aspectRatio})?
      onChangeFilePage;
  final VoidCallback? onOpenFileExternal;
  final VoidCallback? onOpenMediaLightbox;
  final VoidCallback? onRelocateMedia;
  final Future<Uint8List?> Function(MindNode node)? onResolveOnlineFileBytes;
  final ValueChanged<String>? onToggleChecklistItem;
  final VoidCallback? onEditRichContent;
  final VoidCallback? onOpenLinkExternal;
  final VoidCallback? onCodeCopied;
  final bool Function()? isMultiTouchActive;

  final ValueChanged<Offset> onDragStart;
  final ValueChanged<DragUpdateDetails> onDragUpdate;
  final VoidCallback onDragEnd;
  final VoidCallback onDragCancel;

  @override
  State<NodeCard> createState() => _NodeCardState();
}

class _NodeCardState extends State<NodeCard> {
  static const Duration _doubleTapThreshold = Duration(milliseconds: 360);

  TextEditingController? _textController;
  FocusNode? _focusNode;
  ScrollController? _inlineNoteScrollController;

  ScrollController _ensureInlineNoteScrollController() =>
      _inlineNoteScrollController ??= ScrollController();
  bool Function(MdInlineFormat format)? _activeApplyInlineFormat;
  bool Function()? _activeCommitAndAddChild;
  bool _editFinalized = false;
  bool _handledSelectOnDown = false;
  DateTime? _lastTapAt;
  Offset? _secondaryDownGlobalPos;

  void _handleTap({bool preferLightboxOnDoubleTap = false}) {
    if (widget.isMultiTouchActive?.call() == true) {
      _handledSelectOnDown = false;
      return;
    }
    final now = DateTime.now();
    final wasHandledOnDown = _handledSelectOnDown;
    _handledSelectOnDown = false;
    final hw = HardwareKeyboard.instance;
    final hasModifier =
        hw.isControlPressed || hw.isMetaPressed || hw.isShiftPressed;
    if (!hasModifier &&
        _lastTapAt != null &&
        now.difference(_lastTapAt!) <= _doubleTapThreshold) {
      _lastTapAt = null;
      if (preferLightboxOnDoubleTap && widget.onOpenMediaLightbox != null) {
        widget.onOpenMediaLightbox!();
      } else {
        widget.onDoubleTap();
      }
      return;
    }
    _lastTapAt = hasModifier ? null : now;
    // 鼠标按下时已零延迟触发过选中/Ctrl切换，松开时不再重复调用，避免 Ctrl+单击被抵消
    if (!wasHandledOnDown) {
      widget.onTap();
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.isEditing) {
      _setupEditor();
    }
  }

  @override
  void didUpdateWidget(covariant NodeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isSelected && !widget.isSelected) {
      _lastTapAt = null;
    }
    if (widget.isEditing &&
        (!oldWidget.isEditing || widget.node.id != oldWidget.node.id)) {
      _setupEditor();
    } else if (!widget.isEditing && oldWidget.isEditing) {
      _teardownEditor();
    }
  }

  void _insertNewlineAtSelection(TextEditingController controller) {
    final value = controller.value;
    final text = value.text;
    final sel = value.selection;
    final start = sel.isValid
        ? math.min(sel.start, sel.end).clamp(0, text.length)
        : text.length;
    final end = sel.isValid
        ? math.max(sel.start, sel.end).clamp(0, text.length)
        : text.length;
    final nextText = '${text.substring(0, start)}\n${text.substring(end)}';
    controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + 1),
      composing: TextRange.empty,
    );
  }

  void _setupEditor() {
    _teardownEditor();
    _editFinalized = false;
    final replaceText = widget.editReplaceInitialText;
    final controller = TextEditingController(
      text: replaceText ?? widget.node.title,
    );
    controller.selection = replaceText != null
        ? TextSelection.collapsed(offset: replaceText.length)
        : TextSelection(
            baseOffset: 0,
            extentOffset: widget.node.title.length,
          );
    final focusNode = FocusNode(
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        // 输入法组词期间（composing 非空）严格放行按键给 IME，杜绝未上屏误提交或误取消
        final composing = controller.value.composing;
        final isComposing = composing.isValid && !composing.isCollapsed;
        if (isComposing) return KeyEventResult.ignored;

        final hw = HardwareKeyboard.instance;
        final isPrimaryMod = hw.isControlPressed || hw.isMetaPressed;
        final isShift = hw.isShiftPressed;
        final isAlt = hw.isAltPressed;
        final key = event.logicalKey;
        final phys = event.physicalKey;

        if (!isPrimaryMod &&
            !isAlt &&
            !isShift &&
            key == LogicalKeyboardKey.tab &&
            widget.onCommitAndAddChild != null) {
          if (!_editFinalized) {
            _editFinalized = true;
            final text = controller.text;
            widget.onCommitAndAddChild!(text);
          }
          return KeyEventResult.handled;
        }

        if (isPrimaryMod && !isAlt) {
          final MdInlineFormat? inlineFmt;
          if (!isShift && key == LogicalKeyboardKey.keyB) {
            inlineFmt = MdInlineFormat.bold;
          } else if (!isShift && key == LogicalKeyboardKey.keyI) {
            inlineFmt = MdInlineFormat.italic;
          } else if (!isShift && key == LogicalKeyboardKey.keyU) {
            inlineFmt = MdInlineFormat.underline;
          } else if (isShift && key == LogicalKeyboardKey.keyX) {
            inlineFmt = MdInlineFormat.strikethrough;
          } else if (!isShift &&
              (key == LogicalKeyboardKey.backquote ||
                  phys == PhysicalKeyboardKey.backquote)) {
            inlineFmt = MdInlineFormat.code;
          } else {
            inlineFmt = null;
          }
          if (inlineFmt != null) {
            controller.value = applyInlineMarkdownToTextSelection(
              controller.value,
              inlineFmt,
            );
            return KeyEventResult.handled;
          }

          if (key == LogicalKeyboardKey.keyV) {
            unawaited(
              pasteWordAwareIntoController(
                controller,
                toastContext: mounted ? context : null,
                rawPlainText: isShift,
              ),
            );
            return KeyEventResult.handled;
          }

          if (widget.onAdjustFontSize != null) {
            final isDecreaseFont = (!isShift &&
                    (key == LogicalKeyboardKey.bracketLeft ||
                        phys == PhysicalKeyboardKey.bracketLeft)) ||
                (isShift &&
                    (key == LogicalKeyboardKey.comma ||
                        phys == PhysicalKeyboardKey.comma));
            if (isDecreaseFont) {
              widget.onAdjustFontSize!(-1);
              return KeyEventResult.handled;
            }
            final isIncreaseFont = (!isShift &&
                    (key == LogicalKeyboardKey.bracketRight ||
                        phys == PhysicalKeyboardKey.bracketRight)) ||
                (isShift &&
                    (key == LogicalKeyboardKey.period ||
                        phys == PhysicalKeyboardKey.period));
            if (isIncreaseFont) {
              widget.onAdjustFontSize!(1);
              return KeyEventResult.handled;
            }
          }
        }

        if (key == LogicalKeyboardKey.escape) {
          _cancel();
          return KeyEventResult.handled;
        }
        final isEnter = key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter;
        if (isEnter) {
          final isNewlineCombo = isPrimaryMod || isShift;
          if (isNewlineCombo) {
            _insertNewlineAtSelection(controller);
            return KeyEventResult.handled;
          }
          _commit();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    focusNode.addListener(() {
      if (!focusNode.hasFocus && widget.isEditing && !_editFinalized) {
        _commit();
      }
    });
    _textController = controller;
    _focusNode = focusNode;
    bool applyInlineFormat(MdInlineFormat format) {
      if (!mounted || !widget.isEditing || _editFinalized) return false;
      if (!identical(_textController, controller)) return false;
      controller.value = applyInlineMarkdownToTextSelection(
        controller.value,
        format,
      );
      return true;
    }

    bool commitAndAddChild() {
      if (!mounted || !widget.isEditing || _editFinalized) return false;
      if (!identical(_textController, controller)) return false;
      if (widget.onCommitAndAddChild == null) return false;
      _editFinalized = true;
      final text = controller.text;
      widget.onCommitAndAddChild!(text);
      return true;
    }

    _activeApplyInlineFormat = applyInlineFormat;
    _activeCommitAndAddChild = commitAndAddChild;
    widget.onAttachEditorHandlers?.call(
      applyInlineFormat: applyInlineFormat,
      commitAndAddChild: commitAndAddChild,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusNode != null && !_focusNode!.hasFocus) {
        _focusNode!.requestFocus();
      }
    });
  }

  void _teardownEditor() {
    final applyInline = _activeApplyInlineFormat;
    final commitAddChild = _activeCommitAndAddChild;
    _activeApplyInlineFormat = null;
    _activeCommitAndAddChild = null;
    if (applyInline != null || commitAddChild != null) {
      widget.onDetachEditorHandlers?.call(
        applyInlineFormat: applyInline,
        commitAndAddChild: commitAddChild,
      );
    }
    _textController?.dispose();
    _focusNode?.dispose();
    _textController = null;
    _focusNode = null;
  }

  void _commit() {
    if (_editFinalized) return;
    _editFinalized = true;
    final text = _textController?.text ?? widget.node.title;
    widget.onCommitEdit(text);
  }

  void _cancel() {
    if (_editFinalized) return;
    _editFinalized = true;
    widget.onCancelEdit();
  }

  @override
  void dispose() {
    _teardownEditor();
    _inlineNoteScrollController?.dispose();
    _inlineNoteScrollController = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isRoot = widget.depth == 0;
    final style = widget.node.style;
    final accent = widget.accentColor;
    final shape = NodePalette.resolveShape(widget.node, widget.depth);
    final fillMode = NodePalette.resolveFillMode(widget.node, widget.depth);
    final borderStyle = NodePalette.resolveBorderStyle(widget.node, widget.depth);
    final variant = NodePalette.resolveVariant(widget.node, widget.depth);
    final isUnderline =
        shape == NodeShape.underline || shape == NodeShape.doubleUnderline;
    final isSolid = fillMode == NodeFillMode.solid && !isUnderline;

    final surfaceBase = isDark ? const Color(0xFF1A2230) : Colors.white;
    final rawFillColor = NodePalette.parseHex(style.fillColorHex) ?? accent;
    final Color fillColor = switch (fillMode) {
      NodeFillMode.solid => rawFillColor,
      NodeFillMode.soft => Color.alphaBlend(
          rawFillColor.withValues(alpha: isDark ? 0.2 : 0.095),
          surfaceBase,
        ),
      NodeFillMode.none => (isUnderline && widget.isSelected)
          ? accent.withValues(alpha: isDark ? 0.14 : 0.08)
          : (isUnderline ? Colors.transparent : surfaceBase),
    };

    final rawBorderColor = NodePalette.parseHex(style.borderColorHex) ??
        (isUnderline
            ? accent
            : (variant == NodeCardVariant.accentBar
                ? scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.72)
                : accent.withValues(alpha: isDark ? 0.45 : 0.34)));
    final selectedBorderColor =
        isSolid && fillColor.computeLuminance() < 0.45
            ? scheme.primary
            : accent;
    final restBorderWidth =
        style.borderWidth?.strokeWidth ?? (isUnderline ? 1.8 : 1.15);
    final selectedBorderWidth =
        math.max(2.0, (style.borderWidth?.strokeWidth ?? 1.2) + 0.5);
    final reduceMotion = AetherTheme.motionOf(context).reduceMotion;

    final fontSize = style.fontSize ?? (isRoot ? 15.5 : 13.5);
    final fontWeight =
        NodePalette.resolveFontWeight(style.fontWeightName, isRoot: isRoot);
    final textAlign = NodePalette.resolveTextAlign(style.textAlign);
    final fontFamily =
        NodePalette.resolveFontFamily(widget.canvasStyle.globalFontFamily);
    final fontFallback =
        NodePalette.resolveFontFallback(widget.canvasStyle.globalFontFamily);
    final cardRadius = style.borderRadius ?? (isRoot ? 16.0 : 10.0);

    final schemePalette = NodePalette.schemeById(widget.canvasStyle.colorSchemeId);
    final canvasBg = NodePalette.parseHex(widget.canvasStyle.backgroundColorHex) ??
        (isDark ? schemePalette.canvasBgDark : schemePalette.canvasBgLight);
    final effectiveTextBg = isUnderline && fillMode == NodeFillMode.none
        ? (fillColor.a == 1
            ? fillColor
            : Color.alphaBlend(fillColor, canvasBg))
        : (fillColor.a == 1 ? fillColor : surfaceBase);
    final autoTextColor = isSolid
        ? (fillColor.computeLuminance() > 0.62
            ? const Color(0xFF0F172A)
            : Colors.white)
        : (widget.node.isDone
            ? AetherColorMath.ensureContrast(
                scheme.onSurfaceVariant,
                effectiveTextBg,
                4.5,
              )
            : scheme.onSurface);
    final textColor = NodePalette.parseHex(style.textColorHex) ?? autoTextColor;

    final hasFooterMeta = widget.progress.hasTasks ||
        widget.node.hasNote ||
        widget.node.dueDate != null ||
        widget.node.attachments.isNotEmpty ||
        widget.node.customProps.isNotEmpty;
    final isExpandedCallout =
        widget.node.kind == NodeKind.callout && !widget.node.isContentCollapsed;
    final showInlineNote = widget.node.hasNote &&
        !isExpandedCallout &&
        (widget.node.isNoteExpanded || widget.canvasStyle.showAllNotes);

    final baseTextStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: textColor,
      decoration: widget.node.isDone ? TextDecoration.lineThrough : null,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
    );

    final contentChild = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.node.isTask) ...[
          Padding(
            padding: const EdgeInsets.only(top: 1.5),
            child: _TaskCheckbox(
              checked: widget.node.isDone,
              accentColor: isSolid ? textColor : accent,
              onTap: widget.onToggleDone,
            ),
          ),
          const SizedBox(width: 7),
        ],
        if (widget.node.isDeliverable) ...[
          Padding(
            padding: const EdgeInsets.only(top: 2.0),
            child: AetherIcon(
              AetherIcons.workspacePremium,
              size: 13.5,
              color: isSolid && fillColor.computeLuminance() > 0.55
                  ? const Color(0xFFB45309)
                  : const Color(0xFFD97706),
            ),
          ),
          const SizedBox(width: 4.5),
        ],
        if (widget.numberLabel != null && widget.numberLabel!.isNotEmpty) ...[
          Text(
            widget.numberLabel!,
            style: baseTextStyle.copyWith(
              color: isSolid ? textColor.withValues(alpha: 0.9) : accent,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 5),
        ],
        if (style.emoji != null && style.emoji!.isNotEmpty) ...[
          Text(
            style.emoji!,
            style: TextStyle(fontSize: fontSize, height: 1.25),
          ),
          const SizedBox(width: 5),
        ],
        Expanded(
          child: widget.isEditing
              ? ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: Listener(
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        GestureBinding.instance.pointerSignalResolver
                            .register(event, (_) {});
                      }
                    },
                    child: SingleChildScrollView(
                      child: TextField(
                        controller: _textController,
                        focusNode: _focusNode,
                        autofocus: true,
                        minLines: 1,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        textAlign: textAlign,
                        style: baseTextStyle.copyWith(height: 1.35),
                        cursorColor: isSolid ? textColor : scheme.primary,
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                        contextMenuBuilder: (menuContext, editableTextState) {
                          final items =
                              editableTextState.contextMenuButtonItems.map((item) {
                            if (item.type == ContextMenuButtonType.paste) {
                              return ContextMenuButtonItem(
                                type: ContextMenuButtonType.paste,
                                label: item.label,
                                onPressed: () {
                                  ContextMenuController.removeAny();
                                  unawaited(
                                    pasteWordAwareIntoController(
                                      _textController!,
                                      toastContext: mounted ? context : null,
                                    ),
                                  );
                                },
                              );
                            }
                            return item;
                          }).toList();
                          return AdaptiveTextSelectionToolbar.buttonItems(
                            anchors: editableTextState.contextMenuAnchors,
                            buttonItems: items,
                          );
                        },
                      ),
                    ),
                  ),
                )
              : MarkdownNodeContent(
                  source: widget.node.title,
                  baseStyle: baseTextStyle,
                  accentColor: isSolid ? textColor : accent,
                  isInverted: isSolid,
                  textAlign: textAlign,
                ),
        ),
      ],
    );

    final isRichNonEditing =
        !widget.isEditing && widget.node.kind != NodeKind.topic;
    Widget primaryBody;
    if (isRichNonEditing && widget.node.isContentCollapsed) {
      primaryBody = RichNodeCollapsedRow(
        node: widget.node,
        accentColor: accent,
        textColor: textColor,
        isInverted: isSolid,
        onToggleContentCollapsed: widget.onToggleContentCollapsed ?? () {},
      );
    } else if (isRichNonEditing && widget.node.kind == NodeKind.image) {
      primaryBody = ImageNodeBody(
        node: widget.node,
        accentColor: accent,
        textColor: textColor,
        isInverted: isSolid,
        onToggleContentCollapsed: widget.onToggleContentCollapsed ?? () {},
        onOpenLightbox: widget.onOpenMediaLightbox ?? () {},
        onTapPreview: () => _handleTap(preferLightboxOnDoubleTap: true),
        onRelocateMedia: widget.onRelocateMedia ?? () {},
      );
    } else if (isRichNonEditing && widget.node.kind == NodeKind.file) {
      primaryBody = FileNodeBody(
        onOpenPdfPip: widget.onOpenPdfPip,
        stylusController: widget.stylusController,
        pdfPageStrokes: widget.pdfPageStrokes,
        onAddPdfStroke: widget.onAddPdfStroke,
        onErasePdfStrokes: widget.onErasePdfStrokes,
        node: widget.node,
        accentColor: accent,
        textColor: textColor,
        isInverted: isSolid,
        onToggleContentCollapsed: widget.onToggleContentCollapsed ?? () {},
        onToggleDisplayMode: widget.onSetFileDisplayMode ?? (_) {},
        onChangePage: widget.onChangeFilePage ??
            (_, {int? pageCount, double? aspectRatio}) {},
        onOpenFile: widget.onOpenFileExternal ?? () {},
        onOpenLightbox: widget.onOpenMediaLightbox ?? () {},
        onTapPreview: () => _handleTap(preferLightboxOnDoubleTap: true),
        onRelocateMedia: widget.onRelocateMedia ?? () {},
        onResolveOnlineFileBytes: widget.onResolveOnlineFileBytes,
        allowOfficeAutomation: widget.allowOfficeAutomation,
      );
    } else if (isRichNonEditing && widget.node.kind == NodeKind.checklist) {
      primaryBody = ChecklistNodeBody(
        node: widget.node,
        accentColor: accent,
        textColor: textColor,
        isInverted: isSolid,
        onToggleContentCollapsed: widget.onToggleContentCollapsed ?? () {},
        onToggleItem: widget.onToggleChecklistItem ?? (_) {},
        onEditContent: widget.onEditRichContent ?? () {},
      );
    } else if (isRichNonEditing && widget.node.kind == NodeKind.code) {
      primaryBody = CodeNodeBody(
        node: widget.node,
        accentColor: accent,
        textColor: textColor,
        isInverted: isSolid,
        onToggleContentCollapsed: widget.onToggleContentCollapsed ?? () {},
        onEditContent: widget.onEditRichContent ?? () {},
        onCopiedToast: widget.onCodeCopied ?? () {},
      );
    } else if (isRichNonEditing && widget.node.kind == NodeKind.link) {
      primaryBody = LinkNodeBody(
        node: widget.node,
        accentColor: accent,
        textColor: textColor,
        isInverted: isSolid,
        onToggleContentCollapsed: widget.onToggleContentCollapsed ?? () {},
        onOpenLink: widget.onOpenLinkExternal ?? () {},
        onEditContent: widget.onEditRichContent ?? () {},
      );
    } else if (isRichNonEditing && widget.node.kind == NodeKind.metric) {
      primaryBody = MetricNodeBody(
        node: widget.node,
        accentColor: accent,
        textColor: textColor,
        isInverted: isSolid,
        onToggleContentCollapsed: widget.onToggleContentCollapsed ?? () {},
        onEditContent: widget.onEditRichContent ?? () {},
      );
    } else if (isRichNonEditing && widget.node.kind == NodeKind.callout) {
      primaryBody = CalloutNodeBody(
        node: widget.node,
        textColor: textColor,
        isInverted: isSolid,
        onToggleContentCollapsed: widget.onToggleContentCollapsed ?? () {},
        onEditContent: widget.onEditRichContent ?? () {},
      );
    } else {
      primaryBody = contentChild;
    }

    final bool richNeedsExpand = isRichNonEditing &&
        !widget.node.isContentCollapsed &&
        (widget.node.kind == NodeKind.image ||
            widget.node.kind == NodeKind.file ||
            widget.node.kind == NodeKind.checklist ||
            widget.node.kind == NodeKind.code);

    final harness = widget.node.harness;
    final minCardH = math.max(
      0.0,
      (widget.minEditHeight ?? 0.0) - (harness != null ? 28.0 : 0.0),
    );

    final useEllipseBandedLayout = shape == NodeShape.ellipse &&
        !isRichNonEditing &&
        !widget.isEditing &&
        showInlineNote;

    final Widget innerBody;
    if (useEllipseBandedLayout) {
      final hasTitlePrefix = widget.node.isTask ||
          widget.node.isDeliverable ||
          (widget.numberLabel != null && widget.numberLabel!.isNotEmpty) ||
          (style.emoji != null && style.emoji!.isNotEmpty);
      final resolvedTitleAlign = style.textAlign == null
          ? (hasTitlePrefix ? TextAlign.left : TextAlign.center)
          : textAlign;
      final ellipseTitleChild = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.node.isTask) ...[
            Padding(
              padding: const EdgeInsets.only(top: 1.5),
              child: _TaskCheckbox(
                checked: widget.node.isDone,
                accentColor: isSolid ? textColor : accent,
                onTap: widget.onToggleDone,
              ),
            ),
            const SizedBox(width: 7),
          ],
          if (widget.node.isDeliverable) ...[
            Padding(
              padding: const EdgeInsets.only(top: 2.0),
              child: AetherIcon(
                AetherIcons.workspacePremium,
                size: 13.5,
                color: isSolid && fillColor.computeLuminance() > 0.55
                    ? const Color(0xFFB45309)
                    : const Color(0xFFD97706),
              ),
            ),
            const SizedBox(width: 4.5),
          ],
          if (widget.numberLabel != null && widget.numberLabel!.isNotEmpty) ...[
            Text(
              widget.numberLabel!,
              style: baseTextStyle.copyWith(
                color: isSolid ? textColor.withValues(alpha: 0.9) : accent,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 5),
          ],
          if (style.emoji != null && style.emoji!.isNotEmpty) ...[
            Text(
              style.emoji!,
              style: TextStyle(fontSize: fontSize, height: 1.25),
            ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: MarkdownNodeContent(
              source: widget.node.title,
              baseStyle: baseTextStyle,
              accentColor: isSolid ? textColor : accent,
              isInverted: isSolid,
              textAlign: resolvedTitleAlign,
            ),
          ),
        ],
      );

      final ellipseNoteScrollChild = KeyedSubtree(
        key: ValueKey('node_inline_note_${widget.node.id}'),
        child: Listener(
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent) return;
            final sc = _inlineNoteScrollController;
            final canScroll = sc != null &&
                sc.hasClients &&
                sc.position.maxScrollExtent > 0;
            if (widget.node.isNoteExpanded || canScroll) {
              GestureBinding.instance.pointerSignalResolver
                  .register(event, (_) {});
            }
          },
          child: SingleChildScrollView(
            controller: _ensureInlineNoteScrollController(),
            padding: const EdgeInsets.symmetric(
              horizontal: kNodeInlineNotePadH,
              vertical: kNodeInlineNotePadV,
            ),
            child: MarkdownNodeContent(
              source: widget.node.note.trim(),
              baseStyle: TextStyle(
                fontSize: kNodeInlineNoteFontSize,
                fontWeight: FontWeight.w400,
                color: isSolid
                    ? textColor.withValues(alpha: 0.92)
                    : scheme.onSurface.withValues(alpha: 0.88),
                fontFamily: fontFamily,
                fontFamilyFallback: fontFallback,
              ),
              accentColor: isSolid ? textColor : accent,
              isInverted: isSolid,
              textAlign: TextAlign.left,
            ),
          ),
        ),
      );

      final ellipseFooterChild = _NodeMetaRow(
        nodeId: widget.node.id,
        progress: widget.progress,
        hasNote: widget.node.hasNote,
        isNoteExpanded: showInlineNote,
        isGlobalShowAllNotes: widget.canvasStyle.showAllNotes,
        onToggleNoteExpanded: widget.onToggleNoteExpanded == null
            ? null
            : () {
                _lastTapAt = null;
                _handledSelectOnDown = false;
                widget.onToggleNoteExpanded!();
              },
        attachmentCount: widget.node.attachments.length,
        customPropCount: widget.node.customProps.length,
        dueDate: widget.node.dueDate,
        isInverted: isSolid,
        invertedFg: textColor,
        accentColor: accent,
        useWrap: widget.wrapFooterMeta ??
            _shouldWrapEllipseFooterMeta(
              context,
              fontFamily: fontFamily,
              fontFallback: fontFallback,
            ),
        noteToggleFallbackBackdrop:
            isSolid ? fillColor.withValues(alpha: 0.92) : null,
      );

      innerBody = _EllipseBandedCard(
        noteFillColor: isSolid
            ? Colors.black.withValues(alpha: 0.14)
            : (isDark
                ? scheme.surfaceContainerHighest.withValues(alpha: 0.45)
                : scheme.surfaceContainerLowest.withValues(alpha: 0.86)),
        noteBorderColor: isSolid
            ? textColor.withValues(alpha: 0.24)
            : scheme.outlineVariant.withValues(alpha: 0.46),
        topGap: kNodeInlineNoteTopGap,
        bottomGap: 5.0,
        maxNoteHeight: kNodeInlineNoteMaxHeight +
            kNodeInlineNotePadV * 2 +
            kNodeInlineNoteBorderChrome,
        children: [
          ellipseTitleChild,
          ellipseNoteScrollChild,
          ellipseFooterChild,
        ],
      );
    } else {
      innerBody = LayoutBuilder(
        builder: (context, constraints) {
          final effectiveCardW =
              constraints.hasBoundedWidth ? constraints.maxWidth : 220.0;
          final effectiveCardH = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : math.max(minCardH, 56.0);
          final shapeInsets = NodeShapeGeometry.perSideInsets(
            shape,
            width: effectiveCardW,
            height: effectiveCardH,
          );
          final basePadH =
              isRichNonEditing ? 10.0 : (isRoot ? 14.0 : 11.0) + 2.2;
          final basePadV =
              isRichNonEditing ? 8.0 : (hasFooterMeta ? 6.0 : 8.0) + 2.2;
          final content = Padding(
            padding: EdgeInsets.symmetric(
              horizontal: basePadH + shapeInsets.horizontal,
              vertical: basePadV + shapeInsets.vertical,
            ),
            child: Column(
              mainAxisSize:
                  widget.isEditing ? MainAxisSize.min : MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.isEditing)
                  primaryBody
                else if (richNeedsExpand)
                  Expanded(child: primaryBody)
                else
                  Flexible(child: primaryBody),
                if (showInlineNote) ...[
                  const SizedBox(height: kNodeInlineNoteTopGap),
                  Container(
                    key: ValueKey('node_inline_note_${widget.node.id}'),
                    width: double.infinity,
                    constraints: const BoxConstraints(
                      maxHeight: kNodeInlineNoteMaxHeight +
                          kNodeInlineNotePadV * 2 +
                          kNodeInlineNoteBorderChrome,
                    ),
                    decoration: BoxDecoration(
                      color: isSolid
                          ? Colors.black.withValues(alpha: 0.14)
                          : (isDark
                              ? scheme.surfaceContainerHighest
                                  .withValues(alpha: 0.45)
                              : scheme.surfaceContainerLowest
                                  .withValues(alpha: 0.86)),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSolid
                            ? textColor.withValues(alpha: 0.22)
                            : scheme.outlineVariant.withValues(alpha: 0.42),
                        width: 1,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: Listener(
                        onPointerSignal: (event) {
                          if (event is! PointerScrollEvent) return;
                          final sc = _inlineNoteScrollController;
                          final canScroll = sc != null &&
                              sc.hasClients &&
                              sc.position.maxScrollExtent > 0;
                          if (widget.node.isNoteExpanded || canScroll) {
                            GestureBinding.instance.pointerSignalResolver
                                .register(event, (_) {});
                          }
                        },
                        child: SingleChildScrollView(
                          controller: _ensureInlineNoteScrollController(),
                          padding: const EdgeInsets.symmetric(
                            horizontal: kNodeInlineNotePadH,
                            vertical: kNodeInlineNotePadV,
                          ),
                          child: MarkdownNodeContent(
                            source: widget.node.note.trim(),
                            baseStyle: TextStyle(
                              fontSize: kNodeInlineNoteFontSize,
                              fontWeight: FontWeight.w400,
                              color: isSolid
                                  ? textColor.withValues(alpha: 0.92)
                                  : scheme.onSurface.withValues(alpha: 0.88),
                              fontFamily: fontFamily,
                              fontFamilyFallback: fontFallback,
                            ),
                            accentColor: isSolid ? textColor : accent,
                            isInverted: isSolid,
                            textAlign: TextAlign.left,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (hasFooterMeta) ...[
                  const SizedBox(height: 5),
                  _NodeMetaRow(
                    nodeId: widget.node.id,
                    progress: widget.progress,
                    hasNote: widget.node.hasNote,
                    isNoteExpanded: showInlineNote,
                    isGlobalShowAllNotes: widget.canvasStyle.showAllNotes,
                    onToggleNoteExpanded: widget.onToggleNoteExpanded == null
                        ? null
                        : () {
                            _lastTapAt = null;
                            _handledSelectOnDown = false;
                            widget.onToggleNoteExpanded!();
                          },
                    attachmentCount: widget.node.attachments.length,
                    customPropCount: widget.node.customProps.length,
                    dueDate: widget.node.dueDate,
                    isInverted: isSolid,
                    invertedFg: textColor,
                    accentColor: accent,
                    useWrap: widget.wrapFooterMeta ??
                        _shouldWrapFooterMeta(
                          context,
                          availableInnerWidth: math.max(
                            48.0,
                            effectiveCardW -
                                (basePadH + shapeInsets.horizontal) * 2 -
                                4.0,
                          ),
                          isRichNonEditing: isRichNonEditing,
                          fontFamily: fontFamily,
                          fontFallback: fontFallback,
                        ),
                    noteToggleFallbackBackdrop: (isSolid &&
                            (shape == NodeShape.ellipse ||
                                shape == NodeShape.diamond))
                        ? fillColor.withValues(alpha: 0.92)
                        : null,
                  ),
                ],
              ],
            ),
          );
          if (constraints.hasBoundedWidth &&
              !widget.isEditing &&
              constraints.hasBoundedHeight) {
            return SizedBox(
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              child: content,
            );
          }
          return content;
        },
      );
    }

    final cardStack = Stack(
        clipBehavior: Clip.none,
        children: [
          Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              // 鼠标左键保持按下瞬间零延迟选中；触控/手写笔交由 onTap 选中，避免双指捏合缩放时误选节点
              if (!widget.isEditing &&
                  event.kind == PointerDeviceKind.mouse &&
                  event.buttons == kPrimaryButton) {
                _handledSelectOnDown = true;
                widget.onTap();
              } else {
                _handledSelectOnDown = false;
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.isEditing ? null : _handleTap,
              onTapCancel: () => _handledSelectOnDown = false,
              onLongPressStart: widget.isEditing
                  ? null
                  : (details) {
                      if (widget.isMultiTouchActive?.call() == true) return;
                      HapticFeedback.mediumImpact();
                      if (!widget.isSelected) {
                        widget.onTap();
                      }
                      widget.onOpenContextMenu?.call(details.globalPosition);
                    },
              onSecondaryTapDown: (details) {
                _secondaryDownGlobalPos = details.globalPosition;
              },
              onSecondaryTapUp: (details) {
                final origin = _secondaryDownGlobalPos;
                _secondaryDownGlobalPos = null;
                if (origin == null ||
                    (details.globalPosition - origin).distance < 6.0) {
                  widget.onOpenContextMenu?.call(details.globalPosition);
                }
              },
              onSecondaryTapCancel: () => _secondaryDownGlobalPos = null,
              onPanStart: widget.isEditing
                  ? null
                  : (details) => widget.onDragStart(details.globalPosition),
              onPanUpdate: widget.isEditing ? null : widget.onDragUpdate,
              onPanEnd: widget.isEditing ? null : (_) => widget.onDragEnd(),
              onPanCancel: widget.isEditing ? null : widget.onDragCancel,
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: widget.isSelected ? 1.0 : 0.0),
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 145),
                curve: Curves.easeOutCubic,
                child: variant == NodeCardVariant.accentBar &&
                        shape == NodeShape.roundedRect
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(
                          math.max(0.0, cardRadius - 1),
                        ),
                        child: Stack(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(left: 4.5),
                              child: innerBody,
                            ),
                            Positioned(
                              left: 0,
                              top: 0,
                              bottom: 0,
                              width: 4.5,
                              child: ColoredBox(
                                color: widget.node.isDone
                                    ? accent.withValues(alpha: 0.38)
                                    : accent,
                              ),
                            ),
                          ],
                        ),
                      )
                    : innerBody,
                builder: (context, selT, cardChild) {
                  final pendingAccent = widget.isPendingAiKept
                      ? scheme.primary
                      : scheme.outlineVariant;
                  final effectiveBaseBorder =
                      widget.isPendingAi ? pendingAccent : rawBorderColor;
                  final animBorderColor = Color.lerp(
                        effectiveBaseBorder,
                        selectedBorderColor,
                        selT,
                      ) ??
                      selectedBorderColor;
                  final animBorderWidth = widget.isPendingAi
                      ? math.max(1.8, restBorderWidth)
                      : restBorderWidth +
                          (selectedBorderWidth - restBorderWidth) * selT;
                  final effectiveBorderStyle = widget.isPendingAi
                      ? NodeBorderStyle.dashed
                      : (selT > 0.05 && borderStyle == NodeBorderStyle.none
                          ? NodeBorderStyle.solid
                          : borderStyle);
                  final shadowAlpha = isDark
                      ? (0.24 + 0.10 * selT)
                      : (0.06 + 0.11 * selT);
                  return Opacity(
                    opacity: (widget.isPendingAi && !widget.isPendingAiKept)
                        ? 0.44
                        : 1.0,
                    child: CustomPaint(
                      painter: _NodeShapePainter(
                        shape: shape,
                        fillColor: fillColor,
                        borderColor: animBorderColor,
                        borderStyle: effectiveBorderStyle,
                        borderWidth: animBorderWidth,
                        radius: cardRadius,
                        drawShadow: !isUnderline &&
                            (fillMode != NodeFillMode.none ||
                                effectiveBorderStyle != NodeBorderStyle.none),
                        shadowColor: (isSolid ? fillColor : Colors.black)
                            .withValues(alpha: shadowAlpha),
                      ),
                      child: cardChild,
                    ),
                  );
                },
              ),
            ),
          ),
          if (widget.isPendingAi && !widget.isEditing)
            Positioned(
              right: -6,
              top: -10,
              child: ExMindTooltip(
                message: widget.isPendingAiKept
                    ? 'AI 新节点（已勾选保留，点击取消保留）'
                    : 'AI 新节点（将丢弃，点击重新勾选保留）',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: ValueKey('pending_ai_toggle_${widget.node.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onTogglePendingAiKeep,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: widget.isPendingAiKept
                            ? scheme.primary
                            : (isDark
                                ? const Color(0xFF27272A)
                                : const Color(0xFFF4F4F5)),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: widget.isPendingAiKept
                              ? scheme.primary
                              : scheme.outlineVariant,
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.16),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 3,
                        children: [
                          AetherIcon(
                            widget.isPendingAiKept
                                ? AetherIcons.check
                                : AetherIcons.close,
                            size: 10.5,
                            color: widget.isPendingAiKept
                                ? scheme.onPrimary
                                : scheme.onSurfaceVariant,
                          ),
                          Text(
                            widget.isPendingAiKept ? '保留' : '丢弃',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: widget.isPendingAiKept
                                  ? scheme.onPrimary
                                  : scheme.onSurfaceVariant,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (widget.node.isFreePositioned)
            Positioned(
              right: -5,
              top: -6,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: accent.withValues(alpha: 0.65),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 3,
                      ),
                    ],
                  ),
                  child: AetherIcon(AetherIcons.pushPin, size: 10, color: accent),
                ),
              ),
            ),
          if (widget.isEditing &&
              MediaQuery.sizeOf(context).width >= 600.0 &&
              MediaQuery.viewInsetsOf(context).bottom <= 80.0)
            Positioned(
              left: 0,
              bottom: -24,
              child: IgnorePointer(
                child: Container(
                  key: const ValueKey('inline_edit_hint'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: (isDark
                            ? const Color(0xFF1F1F22)
                            : const Color(0xFF18181B))
                        .withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'Enter 提交 · Ctrl+Enter 换行 · Esc 取消',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: Color(0xFFE4E4E7),
                      height: 1.2,
                    ),
                  ),
                ),
              ),
            ),
        ],
    );

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 140),
      opacity: widget.isBeingDragged ? 0.32 : (widget.isDimmed ? 0.22 : 1.0),
      child: Column(
        mainAxisSize: widget.isEditing ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            fit: widget.isEditing ? FlexFit.loose : FlexFit.tight,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: widget.isEditing ? minCardH : 0.0,
              ),
              child: cardStack,
            ),
          ),
          if (harness != null) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 22,
              child: Center(
                child: _NodeHarnessCapsule(
                  binding: harness,
                  onTap: widget.onTapHarness,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  bool _shouldWrapFooterMeta(
    BuildContext context, {
    required double availableInnerWidth,
    required bool isRichNonEditing,
    required String? fontFamily,
    required List<String>? fontFallback,
  }) {
    final explicitWidth = isRichNonEditing
        ? (widget.node.payload?.displayWidth ?? widget.node.style.fixedWidth)
        : widget.node.style.fixedWidth;
    final textScaler = MediaQuery.textScalerOf(context);
    if (explicitWidth == null && textScaler == TextScaler.noScaling) {
      // Auto-sized nodes at 1.0x scale widen in TreeLayoutEngine to fit single-row
      // metadata without wrapping.
      return false;
    }
    final metrics = TreeLayoutEngine.measureFooterMeta(
      progress: widget.progress,
      hasNote: widget.node.hasNote,
      attachmentCount: widget.node.attachments.length,
      customPropCount: widget.node.customProps.length,
      dueDate: widget.node.dueDate,
      textScaler: textScaler,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
    );
    return !metrics.fitsSingleRow(availableInnerWidth);
  }

  bool _shouldWrapEllipseFooterMeta(
    BuildContext context, {
    required String? fontFamily,
    required List<String>? fontFallback,
  }) {
    final fixedW = widget.node.style.fixedWidth;
    if (fixedW == null) return false;
    final effRim = math.min(
      NodeShapeGeometry.ellipseBandedRim,
      fixedW * 0.08,
    );
    final aIn = math.max(16.0, fixedW / 2 - effRim);
    final capChordW = math.max(
      48.0,
      2.0 *
          aIn *
          NodeShapeGeometry.ellipseChordRatio(
            NodeShapeGeometry.ellipseBandedCapRatio,
          ),
    );
    final metrics = TreeLayoutEngine.measureFooterMeta(
      progress: widget.progress,
      hasNote: widget.node.hasNote,
      attachmentCount: widget.node.attachments.length,
      customPropCount: widget.node.customProps.length,
      dueDate: widget.node.dueDate,
      textScaler: MediaQuery.textScalerOf(context),
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
    );
    return !metrics.fitsSingleRow(capChordW);
  }
}

/// 统一绘制全部 9 种节点形状及实线/虚线边框。
class _NodeShapePainter extends CustomPainter {
  const _NodeShapePainter({
    required this.shape,
    required this.fillColor,
    required this.borderColor,
    required this.borderStyle,
    required this.borderWidth,
    required this.radius,
    required this.drawShadow,
    required this.shadowColor,
  });

  final NodeShape shape;
  final Color fillColor;
  final Color borderColor;
  final NodeBorderStyle borderStyle;
  final double borderWidth;
  final double radius;
  final bool drawShadow;
  final Color shadowColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final inset = borderWidth / 2;
    final innerRect = rect.deflate(inset);

    if (shape == NodeShape.underline || shape == NodeShape.doubleUnderline) {
      if (fillColor.a > 0) {
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            rect,
            topLeft: const Radius.circular(6),
            topRight: const Radius.circular(6),
          ),
          Paint()..color = fillColor,
        );
      }
      if (borderStyle != NodeBorderStyle.none) {
        final linePaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth
          ..strokeCap = StrokeCap.round
          ..color = borderColor;
        final y1 = size.height - inset;
        final p1 = Path()
          ..moveTo(0, y1)
          ..lineTo(size.width, y1);
        _strokeWithStyle(canvas, p1, linePaint);
        if (shape == NodeShape.doubleUnderline) {
          final y2 = y1 - math.max(3.5, borderWidth + 1.5);
          final p2 = Path()
            ..moveTo(0, y2)
            ..lineTo(size.width, y2);
          _strokeWithStyle(canvas, p2, linePaint);
        }
      }
      return;
    }

    final path = _buildPath(innerRect);
    if (drawShadow) {
      canvas.drawShadow(path, shadowColor, 6, false);
    }
    if (fillColor.a > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.fill
          ..color = fillColor,
      );
    }
    if (borderStyle != NodeBorderStyle.none) {
      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = borderColor;
      _strokeWithStyle(canvas, path, strokePaint);
    }
  }

  Path _buildPath(Rect r) {
    switch (shape) {
      case NodeShape.rect:
        return Path()
          ..addRRect(RRect.fromRectAndRadius(r, const Radius.circular(2.5)));
      case NodeShape.roundedRect:
        return Path()
          ..addRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)));
      case NodeShape.capsule:
        final capRadius = math.min(r.height / 2, kNodeCapsuleMaxCornerRadius);
        return Path()
          ..addRRect(
            RRect.fromRectAndRadius(r, Radius.circular(capRadius)),
          );
      case NodeShape.ellipse:
        return Path()..addOval(r);
      case NodeShape.diamond:
        return Path()
          ..moveTo(r.center.dx, r.top)
          ..lineTo(r.right, r.center.dy)
          ..lineTo(r.center.dx, r.bottom)
          ..lineTo(r.left, r.center.dy)
          ..close();
      case NodeShape.parallelogram:
        final skew = math.min(13.0, r.width * 0.14);
        return Path()
          ..moveTo(r.left + skew, r.top)
          ..lineTo(r.right, r.top)
          ..lineTo(r.right - skew, r.bottom)
          ..lineTo(r.left, r.bottom)
          ..close();
      case NodeShape.hexagon:
        final inset = math.min(14.0, r.width * 0.16);
        return Path()
          ..moveTo(r.left + inset, r.top)
          ..lineTo(r.right - inset, r.top)
          ..lineTo(r.right, r.center.dy)
          ..lineTo(r.right - inset, r.bottom)
          ..lineTo(r.left + inset, r.bottom)
          ..lineTo(r.left, r.center.dy)
          ..close();
      case NodeShape.underline:
      case NodeShape.doubleUnderline:
        return Path()..addRect(r);
    }
  }

  void _strokeWithStyle(Canvas canvas, Path path, Paint paint) {
    if (borderStyle == NodeBorderStyle.dashed) {
      for (final metric in path.computeMetrics()) {
        var distance = 0.0;
        while (distance < metric.length) {
          final next = math.min(distance + 5.5, metric.length);
          canvas.drawPath(metric.extractPath(distance, next), paint);
          distance += 9.5;
        }
      }
      return;
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _NodeShapePainter oldDelegate) {
    return oldDelegate.shape != shape ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.borderStyle != borderStyle ||
        oldDelegate.borderWidth != borderWidth ||
        oldDelegate.radius != radius ||
        oldDelegate.drawShadow != drawShadow ||
        oldDelegate.shadowColor != shadowColor;
  }
}

class _TaskCheckbox extends StatelessWidget {
  const _TaskCheckbox({
    required this.checked,
    required this.accentColor,
    required this.onTap,
  });

  final bool checked;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final touchFriendly = MediaQuery.sizeOf(context).width < 600.0 ||
        AetherTheme.modalityOf(context).hoverSuppressed;
    return AetherTouchHitArea(
      minHitSize: touchFriendly ? 40.0 : 24.0,
      hapticStyle: AetherHapticStyle.selection,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: checked ? accentColor : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: checked ? accentColor : accentColor.withValues(alpha: 0.65),
            width: 1.6,
          ),
        ),
        child: checked
            ? AetherIcon(
                AetherIcons.check,
                size: 13,
                color: accentColor.computeLuminance() > 0.65
                    ? Colors.black87
                    : Colors.white,
              )
            : null,
      ),
    );
  }
}

class _NodeMetaRow extends StatelessWidget {
  const _NodeMetaRow({
    required this.nodeId,
    required this.progress,
    required this.hasNote,
    required this.isNoteExpanded,
    required this.isGlobalShowAllNotes,
    this.onToggleNoteExpanded,
    required this.attachmentCount,
    required this.customPropCount,
    required this.dueDate,
    required this.isInverted,
    required this.invertedFg,
    required this.accentColor,
    this.useWrap = false,
    this.noteToggleFallbackBackdrop,
  });

  final String nodeId;
  final TaskProgress progress;
  final bool hasNote;
  final bool isNoteExpanded;
  final bool isGlobalShowAllNotes;
  final VoidCallback? onToggleNoteExpanded;
  final int attachmentCount;
  final int customPropCount;
  final String? dueDate;
  final bool isInverted;
  final Color invertedFg;
  final Color accentColor;
  final bool useWrap;
  final Color? noteToggleFallbackBackdrop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = isInverted
        ? invertedFg.withValues(alpha: 0.88)
        : scheme.onSurfaceVariant;
    final trackColor = isInverted
        ? invertedFg.withValues(alpha: 0.25)
        : scheme.outlineVariant.withValues(alpha: 0.45);
    final fillColor = isInverted
        ? invertedFg
        : (progress.isComplete ? const Color(0xFF10B981) : accentColor);

    if (useWrap) {
      return Wrap(
        spacing: NodeFooterMetaMetrics.wrapSpacing,
        runSpacing: NodeFooterMetaMetrics.wrapRunSpacing,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (progress.hasTasks)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${progress.done}/${progress.total}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 5),
                SizedBox(
                  width: 28,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      height: 4,
                      color: trackColor,
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: progress.ratio.clamp(0.0, 1.0),
                        child: Container(color: fillColor),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          if (hasNote)
            _NoteToggleButton(
              key: ValueKey('node_note_toggle_$nodeId'),
              expanded: isNoteExpanded,
              globalShowAllNotes: isGlobalShowAllNotes,
              fg: fg,
              accentColor: accentColor,
              isInverted: isInverted,
              invertedFg: invertedFg,
              fallbackBackdropColor: noteToggleFallbackBackdrop,
              onTap: onToggleNoteExpanded,
            ),
          if (attachmentCount > 0)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherIcon(AetherIcons.attachFile, size: 11.5, color: fg),
                const SizedBox(width: 1.5),
                Text(
                  '$attachmentCount',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          if (customPropCount > 0)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherIcon(AetherIcons.tag, size: 11, color: fg),
                const SizedBox(width: 1.5),
                Text(
                  '$customPropCount',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          if (dueDate != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherIcon(AetherIcons.calendarToday, size: 11.5, color: fg),
                const SizedBox(width: 2),
                Text(
                  dueDate!.length >= 10 ? dueDate!.substring(5, 10) : dueDate!,
                  style: TextStyle(
                    fontSize: 10,
                    color: fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
        ],
      );
    }

    return Row(
      children: [
        if (progress.hasTasks) ...[
          Text(
            '${progress.done}/${progress.total}',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: Container(
                height: 4,
                color: trackColor,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress.ratio.clamp(0.0, 1.0),
                  child: Container(color: fillColor),
                ),
              ),
            ),
          ),
        ] else
          const Spacer(),
        if (hasNote) ...[
          const SizedBox(width: 6),
          _NoteToggleButton(
            key: ValueKey('node_note_toggle_$nodeId'),
            expanded: isNoteExpanded,
            globalShowAllNotes: isGlobalShowAllNotes,
            fg: fg,
            accentColor: accentColor,
            isInverted: isInverted,
            invertedFg: invertedFg,
            fallbackBackdropColor: noteToggleFallbackBackdrop,
            onTap: onToggleNoteExpanded,
          ),
        ],
        if (attachmentCount > 0) ...[
          const SizedBox(width: 5),
          AetherIcon(AetherIcons.attachFile, size: 11.5, color: fg),
          const SizedBox(width: 1.5),
          Text(
            '$attachmentCount',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
        if (customPropCount > 0) ...[
          const SizedBox(width: 5),
          AetherIcon(AetherIcons.tag, size: 11, color: fg),
          const SizedBox(width: 1.5),
          Text(
            '$customPropCount',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
        if (dueDate != null) ...[
          const SizedBox(width: 5),
          AetherIcon(AetherIcons.calendarToday, size: 11.5, color: fg),
          const SizedBox(width: 2),
          Text(
            dueDate!.length >= 10 ? dueDate!.substring(5, 10) : dueDate!,
            style: TextStyle(
              fontSize: 10,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

/// 节点底部备注图标按钮：点击就地展开/收起当前节点内的 Markdown 备注。
class _NoteToggleButton extends StatefulWidget {
  const _NoteToggleButton({
    super.key,
    required this.expanded,
    required this.globalShowAllNotes,
    required this.fg,
    required this.accentColor,
    required this.isInverted,
    required this.invertedFg,
    this.fallbackBackdropColor,
    this.onTap,
  });

  final bool expanded;
  final bool globalShowAllNotes;
  final Color fg;
  final Color accentColor;
  final bool isInverted;
  final Color invertedFg;
  final Color? fallbackBackdropColor;
  final VoidCallback? onTap;

  @override
  State<_NoteToggleButton> createState() => _NoteToggleButtonState();
}

class _NoteToggleButtonState extends State<_NoteToggleButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final activeColor = widget.isInverted ? widget.invertedFg : widget.accentColor;
    final iconColor = widget.expanded || _hovered ? activeColor : widget.fg;
    final fallbackBg = widget.fallbackBackdropColor;
    final bgColor = fallbackBg != null
        ? (widget.expanded || _pressed
            ? Color.alphaBlend(
                activeColor.withValues(alpha: 0.16),
                fallbackBg,
              )
            : (_hovered
                ? Color.alphaBlend(
                    activeColor.withValues(alpha: 0.10),
                    fallbackBg,
                  )
                : fallbackBg))
        : (widget.expanded
            ? activeColor.withValues(alpha: widget.isInverted ? 0.22 : 0.14)
            : (_pressed
                ? activeColor.withValues(alpha: widget.isInverted ? 0.20 : 0.14)
                : (_hovered
                    ? activeColor.withValues(
                        alpha: widget.isInverted ? 0.14 : 0.09,
                      )
                    : Colors.transparent)));
    final tooltip = widget.globalShowAllNotes
        ? '全局已展开备注，点击编辑'
        : (widget.expanded ? '收起备注' : '展开查看备注');

    final touchFriendly = MediaQuery.sizeOf(context).width < 600.0 ||
        AetherTheme.modalityOf(context).hoverSuppressed;

    return ExMindTooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        toggled: widget.expanded,
        child: AetherTouchHitArea(
          minHitSize: touchFriendly ? 40.0 : 24.0,
          hapticStyle: enabled ? AetherHapticStyle.selection : null,
          onHover: (v) => setState(() => _hovered = v),
          onPressedChanged: (v) => setState(() => _pressed = v),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherIcon(
                  AetherIcons.stickyNote2,
                  size: 12,
                  color: iconColor,
                ),
                const SizedBox(width: 1),
                AetherIcon(
                  widget.expanded
                      ? AetherIcons.expandLess
                      : AetherIcons.expandMore,
                  size: 11,
                  color: iconColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 悬浮在对应节点正下方的独立外部 AI Harness 状态胶囊：
/// 展示状态灯、AI 来源、会话短标识与执行 Todo 进度，点击可查看 TodoList 或跳转现场。
class _NodeHarnessCapsule extends StatefulWidget {
  const _NodeHarnessCapsule({
    required this.binding,
    this.onTap,
  });

  final HarnessBinding binding;
  final VoidCallback? onTap;

  @override
  State<_NodeHarnessCapsule> createState() => _NodeHarnessCapsuleState();
}

class _NodeHarnessCapsuleState extends State<_NodeHarnessCapsule> {
  bool _hovered = false;

  Color _statusDotColor() {
    return switch (widget.binding.status) {
      'running' => const Color(0xFF22C55E),
      'waiting' => const Color(0xFFF59E0B),
      'done' => const Color(0xFF10B981),
      'error' => const Color(0xFFEF4444),
      _ => const Color(0xFF94A3B8),
    };
  }

  String _statusLabel() {
    return switch (widget.binding.status) {
      'running' => '执行中',
      'waiting' => '等待确认',
      'done' => '已完成',
      'error' => '异常中断',
      _ => '已关联',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = colors.scheme.brightness == Brightness.dark;
    final binding = widget.binding;
    final dotColor = _statusDotColor();

    final surface = isDark
        ? colors.surfaceContainerHigh
        : colors.surfaceContainerLowest;

    final hasTitle = (binding.sessionTitle ?? '').trim().isNotEmpty;
    final tooltipLines = <String>[
      '${binding.harnessName} · ${_statusLabel()}',
      if (hasTitle) '对话：${binding.sessionTitle!.trim()}',
      if (binding.sessionId.isNotEmpty) '会话 ID：${binding.sessionId}',
      if ((binding.summary ?? '').trim().isNotEmpty)
        '摘要：${binding.summary!.trim()}',
      '点击查看执行清单或跳转回原工作现场',
    ];

    final sessionDisplay = binding.displaySessionLabel;

    return ExMindTooltip(
      message: tooltipLines.join('\n'),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: _hovered
                    ? dotColor.withValues(alpha: 0.78)
                    : dotColor.withValues(alpha: isDark ? 0.42 : 0.34),
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.08),
                  blurRadius: _hovered ? 8 : 5,
                  offset: const Offset(0, 1.5),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: dotColor.withValues(alpha: 0.45),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  binding.harnessName,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurfaceVariant,
                    height: 1.0,
                  ),
                ),
                if (sessionDisplay.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3.5),
                    child: Text(
                      '·',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurfaceVariant.withValues(alpha: 0.65),
                        height: 1.0,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      sessionDisplay,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: hasTitle ? FontWeight.w700 : FontWeight.w500,
                        color: hasTitle
                            ? colors.onSurface
                            : colors.onSurfaceVariant,
                        height: 1.0,
                      ),
                    ),
                  ),
                ],
                if (binding.totalTodoCount > 0) ...[
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4.5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: dotColor.withValues(alpha: isDark ? 0.20 : 0.12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${binding.doneTodoCount}/${binding.totalTodoCount}',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: dotColor,
                        height: 1.0,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EllipseBandParentData extends ContainerBoxParentData<RenderBox> {}

/// 椭圆节点展开长备注时的同心弧形三段式布局与异形备注框容器。
/// 子节点固定为 `[title, scrollableNote, footer]`。
class _EllipseBandedCard extends MultiChildRenderObjectWidget {
  const _EllipseBandedCard({
    required this.noteFillColor,
    required this.noteBorderColor,
    required this.topGap,
    required this.bottomGap,
    required this.maxNoteHeight,
    required super.children,
  });

  final Color noteFillColor;
  final Color noteBorderColor;
  final double topGap;
  final double bottomGap;
  final double maxNoteHeight;

  @override
  _RenderEllipseBandedCard createRenderObject(BuildContext context) {
    return _RenderEllipseBandedCard(
      noteFillColor: noteFillColor,
      noteBorderColor: noteBorderColor,
      topGap: topGap,
      bottomGap: bottomGap,
      maxNoteHeight: maxNoteHeight,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderEllipseBandedCard renderObject,
  ) {
    renderObject
      ..noteFillColor = noteFillColor
      ..noteBorderColor = noteBorderColor
      ..topGap = topGap
      ..bottomGap = bottomGap
      ..maxNoteHeight = maxNoteHeight;
  }
}

class _RenderEllipseBandedCard extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _EllipseBandParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _EllipseBandParentData> {
  _RenderEllipseBandedCard({
    required this._noteFillColor,
    required this._noteBorderColor,
    required this._topGap,
    required this._bottomGap,
    required this._maxNoteHeight,
  });

  Color _noteFillColor;
  Color _noteBorderColor;
  double _topGap;
  double _bottomGap;
  double _maxNoteHeight;

  Path _noteBandPath = Path();
  final LayerHandle<ClipPathLayer> _clipLayer = LayerHandle<ClipPathLayer>();

  set noteFillColor(Color value) {
    if (_noteFillColor == value) return;
    _noteFillColor = value;
    markNeedsPaint();
  }

  set noteBorderColor(Color value) {
    if (_noteBorderColor == value) return;
    _noteBorderColor = value;
    markNeedsPaint();
  }

  set topGap(double value) {
    if (_topGap == value) return;
    _topGap = value;
    markNeedsLayout();
  }

  set bottomGap(double value) {
    if (_bottomGap == value) return;
    _bottomGap = value;
    markNeedsLayout();
  }

  set maxNoteHeight(double value) {
    if (_maxNoteHeight == value) return;
    _maxNoteHeight = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EllipseBandParentData) {
      child.parentData = _EllipseBandParentData();
    }
  }

  @override
  void dispose() {
    _clipLayer.layer = null;
    super.dispose();
  }

  @override
  void performLayout() {
    size = constraints.hasBoundedWidth && constraints.hasBoundedHeight
        ? constraints.biggest
        : const Size(360, 280);

    final titleChild = firstChild;
    final noteChild =
        titleChild == null ? null : childAfter(titleChild);
    final footerChild =
        noteChild == null ? null : childAfter(noteChild);
    if (titleChild == null || noteChild == null || footerChild == null) {
      _noteBandPath = Path();
      return;
    }

    final m = NodeShapeGeometry.ellipseBandedMetrics(
      width: size.width,
      height: size.height,
    );

    titleChild.layout(
      BoxConstraints(
        maxWidth: m.capChordWidth,
        maxHeight: math.max(20.0, size.height * 0.35),
      ),
      parentUsesSize: true,
    );
    final titleSize = titleChild.size;
    final maxFooterH = math.max(
      32.0,
      size.height - m.capPad * 2 - titleSize.height - _topGap - _bottomGap - 24.0,
    );
    footerChild.layout(
      BoxConstraints(
        maxWidth: m.capChordWidth,
        maxHeight: maxFooterH,
      ),
      parentUsesSize: true,
    );

    final footerSize = footerChild.size;
    final availNoteTop = m.capPad + titleSize.height + _topGap;
    final availNoteBot = size.height - m.capPad - footerSize.height - _bottomGap;
    final availNoteH = math.max(
      24.0,
      math.min(_maxNoteHeight, availNoteBot - availNoteTop),
    );
    final chordW = NodeShapeGeometry.ellipseBandNoteChordWidth(
      width: size.width,
      height: size.height,
      noteTop: availNoteTop,
      noteBottom: availNoteTop + availNoteH,
    );
    final safeNoteInnerW = math.max(
      48.0,
      chordW - NodeShapeGeometry.ellipseNoteFilletSafety,
    );

    noteChild.layout(
      BoxConstraints(
        minWidth: safeNoteInnerW,
        maxWidth: safeNoteInnerW,
        minHeight: 0.0,
        maxHeight: availNoteH,
      ),
      parentUsesSize: true,
    );

    final noteSize = noteChild.size;
    final usedH = titleSize.height +
        _topGap +
        noteSize.height +
        _bottomGap +
        footerSize.height;
    final startY = math.max(m.capPad, (size.height - usedH) / 2);

    (titleChild.parentData! as _EllipseBandParentData).offset = Offset(
      (size.width - titleSize.width) / 2,
      startY,
    );
    final noteTop = startY + titleSize.height + _topGap;
    final noteBot = noteTop + noteSize.height;
    (noteChild.parentData! as _EllipseBandParentData).offset = Offset(
      (size.width - noteSize.width) / 2,
      noteTop,
    );
    (footerChild.parentData! as _EllipseBandParentData).offset = Offset(
      (size.width - footerSize.width) / 2,
      noteBot + _bottomGap,
    );

    final ovalRect = Rect.fromLTWH(m.rim, m.rim, m.aIn * 2, m.bIn * 2);
    _noteBandPath = _buildEllipseBandPath(
      ovalRect: ovalRect,
      top: noteTop,
      bottom: noteBot,
      cornerRadius: math.min(10.0, noteSize.height * 0.25),
      fallbackWidth: noteSize.width,
    );
  }

  Path _buildEllipseBandPath({
    required Rect ovalRect,
    required double top,
    required double bottom,
    required double cornerRadius,
    required double fallbackWidth,
  }) {
    final cx = ovalRect.center.dx;
    final cy = ovalRect.center.dy;
    final a = ovalRect.width / 2;
    final b = ovalRect.height / 2;
    final bandH = bottom - top;
    if (bandH <= 2.0 || a <= 8.0 || b <= 8.0) {
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(cx, (top + bottom) / 2),
              width: fallbackWidth,
              height: math.max(2.0, bandH),
            ),
            Radius.circular(math.max(0.0, cornerRadius)),
          ),
        );
    }

    final uOuterTop = ((top - cy) / b).clamp(-0.96, 0.96);
    final uOuterBot = ((bottom - cy) / b).clamp(-0.96, 0.96);
    final rxTop = a * math.sqrt(math.max(0.0, 1.0 - uOuterTop * uOuterTop));
    final rxBot = a * math.sqrt(math.max(0.0, 1.0 - uOuterBot * uOuterBot));
    final cr = math.min(
      cornerRadius,
      math.min(bandH * 0.45, math.min(rxTop, rxBot) * 0.45),
    );
    final yArcTop = top + cr;
    final yArcBot = bottom - cr;
    final uTop = ((yArcTop - cy) / b).clamp(-0.96, 0.96);
    final uBot = ((yArcBot - cy) / b).clamp(-0.96, 0.96);
    if (uTop >= uBot || cr < 1.0) {
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(cx, (top + bottom) / 2),
              width: math.max(fallbackWidth, 2.0 * math.min(rxTop, rxBot)),
              height: bandH,
            ),
            Radius.circular(math.max(0.0, cr)),
          ),
        );
    }

    final tTop = math.asin(uTop);
    final tBot = math.asin(uBot);
    final sweep = tBot - tTop;
    final pRT = Offset(cx + a * math.cos(tTop), yArcTop);
    final pLB = Offset(cx - a * math.cos(tBot), yArcBot);

    return Path()
      ..moveTo(cx - rxTop + cr, top)
      ..lineTo(cx + rxTop - cr, top)
      ..quadraticBezierTo(cx + rxTop, top, pRT.dx, pRT.dy)
      ..arcTo(ovalRect, tTop, sweep, false)
      ..quadraticBezierTo(cx + rxBot, bottom, cx + rxBot - cr, bottom)
      ..lineTo(cx - rxBot + cr, bottom)
      ..quadraticBezierTo(cx - rxBot, bottom, pLB.dx, pLB.dy)
      ..arcTo(ovalRect, math.pi - tBot, sweep, false)
      ..quadraticBezierTo(cx - rxTop, top, cx - rxTop + cr, top)
      ..close();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final titleChild = firstChild;
    final noteChild =
        titleChild == null ? null : childAfter(titleChild);
    final footerChild =
        noteChild == null ? null : childAfter(noteChild);
    if (titleChild == null || noteChild == null || footerChild == null) return;

    final noteData = noteChild.parentData! as _EllipseBandParentData;
    final shiftedBandPath = _noteBandPath.shift(offset);

    if (_noteFillColor.a > 0) {
      context.canvas.drawPath(
        shiftedBandPath,
        Paint()
          ..style = PaintingStyle.fill
          ..color = _noteFillColor,
      );
    }

    _clipLayer.layer = context.pushClipPath(
      needsCompositing,
      offset,
      Offset.zero & size,
      _noteBandPath,
      (ctx, off) => ctx.paintChild(noteChild, off + noteData.offset),
      oldLayer: _clipLayer.layer,
    );

    if (_noteBorderColor.a > 0) {
      context.canvas.drawPath(
        shiftedBandPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..strokeJoin = StrokeJoin.round
          ..color = _noteBorderColor,
      );
    }

    final titleData = titleChild.parentData! as _EllipseBandParentData;
    context.paintChild(titleChild, offset + titleData.offset);
    final footerData = footerChild.parentData! as _EllipseBandParentData;
    context.paintChild(footerChild, offset + footerData.offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (defaultHitTestChildren(result, position: position)) {
      return true;
    }
    final titleChild = firstChild;
    final noteChild =
        titleChild == null ? null : childAfter(titleChild);
    if (noteChild == null || !_noteBandPath.contains(position)) {
      return false;
    }
    // 指针落在异形备注框左右弧形侧翼时，横向映射回备注滚动区以继续吸收滚轮并滚动备注。
    final noteData = noteChild.parentData! as _EllipseBandParentData;
    final noteRect = noteData.offset & noteChild.size;
    if (noteRect.width <= 2 || noteRect.height <= 2) return false;
    final clampedX = position.dx.clamp(noteRect.left + 1.0, noteRect.right - 1.0);
    final clampedY = position.dy.clamp(noteRect.top + 1.0, noteRect.bottom - 1.0);
    final localInNote = Offset(clampedX - noteData.offset.dx, clampedY - noteData.offset.dy);
    return noteChild.hitTest(result, position: localInNote);
  }
}
