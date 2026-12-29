part of 'workbench_page.dart';

class _AddChildNodeIntent extends Intent {
  const _AddChildNodeIntent();
}

class _InsertParentNodeIntent extends Intent {
  const _InsertParentNodeIntent();
}

class _AddSiblingNodeIntent extends Intent {
  const _AddSiblingNodeIntent({this.insertBefore = false});

  final bool insertBefore;
}

class _StartNodeEditIntent extends Intent {
  const _StartNodeEditIntent();
}

class _DeleteSelectedNodesIntent extends Intent {
  const _DeleteSelectedNodesIntent();
}

class _ToggleSelectedTaskDoneIntent extends Intent {
  const _ToggleSelectedTaskDoneIntent();
}

class _NavigateCanvasDirectionIntent extends Intent {
  const _NavigateCanvasDirectionIntent(this.direction);

  final LogicalKeyboardKey direction;
}

class _ExtendSiblingSelectionIntent extends Intent {
  const _ExtendSiblingSelectionIntent(this.delta);

  final int delta;
}

class _OpenCommandPaletteIntent extends Intent {
  const _OpenCommandPaletteIntent();
}

class _OpenGlobalSearchIntent extends Intent {
  const _OpenGlobalSearchIntent();
}

class _UndoIntent extends Intent {
  const _UndoIntent();
}

class _RedoIntent extends Intent {
  const _RedoIntent();
}

class _DismissEscapeIntent extends Intent {
  const _DismissEscapeIntent();
}

class _GuardedAction<T extends Intent> extends Action<T> {
  _GuardedAction({
    required this.isEnabledCallback,
    required this.onInvokeCallback,
  });

  final bool Function(T intent) isEnabledCallback;
  final void Function(T intent) onInvokeCallback;

  @override
  bool isEnabled(T intent) => isEnabledCallback(intent);

  @override
  Object? invoke(T intent) {
    onInvokeCallback(intent);
    return null;
  }
}

extension _WorkbenchCommandsExt on _WorkbenchPageState {
  Future<void> _openGlobalSearch({String initialQuery = ''}) async {
    if (_hasModalAbove) return;
    final ctrl = widget.controller;
    final hit = await showGlobalSearchDialog(
      context,
      controller: ctrl,
      initialQuery: initialQuery,
    );
    if (!mounted || hit == null) return;
    try {
      if (ctrl.activeProject?.id != hit.projectId) {
        await ctrl.switchProject(hit.projectId);
      }
      if (!mounted) return;
      if (ctrl.activeProject?.id != hit.projectId) {
        throw StateError('项目不存在');
      }
      if (ctrl.activeProject?.activeSheetId != hit.sheetId) {
        _handleSelectSheet(hit.sheetId);
      }
      if (ctrl.activeProject?.activeSheetId != hit.sheetId ||
          !ctrl.activeProject!.nodes.containsKey(hit.nodeId)) {
        throw StateError('节点不存在');
      }
      if (ctrl.isDrilledDown) ctrl.exitDrillDown();
      if (_showHomePage) _setHomePageVisible(false);
      // 等新画布完成布局后，再按目标节点坐标居中。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ctrl.activeProject?.id == hit.projectId &&
            ctrl.activeProject?.activeSheetId == hit.sheetId) {
          _focusAndRevealNode(hit.nodeId);
        }
      });
    } catch (_) {
      if (mounted) {
        AetherToastManager.of(context).show('无法打开搜索结果，请检查项目保存状态后重试');
      }
    }
  }

  bool _isTextInputFocused() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus.context == null) return false;
    final ctx = focus.context!;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _isWorkbenchShortcutBlocked() {
    return !mounted ||
        _hasModalAbove ||
        _activeCenterOverlay != null ||
        _showHomePage ||
        _isProjectMenuOpen ||
        _isCanvasContextMenuOpen ||
        _paletteController.isOpen ||
        widget.controller.isEditing ||
        _isTextInputFocused();
  }

  bool _isCanvasShortcutContextReady() {
    if (_isWorkbenchShortcutBlocked()) return false;
    return _canvasFocusNode.hasPrimaryFocus;
  }

  Map<ShortcutActivator, Intent> _buildCanvasShortcuts() =>
      const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.insert, includeRepeats: false):
            _AddChildNodeIntent(),
        SingleActivator(
          LogicalKeyboardKey.enter,
          control: true,
          shift: true,
          includeRepeats: false,
        ): _AddChildNodeIntent(),
        SingleActivator(
          LogicalKeyboardKey.enter,
          meta: true,
          shift: true,
          includeRepeats: false,
        ): _AddChildNodeIntent(),
        SingleActivator(
          LogicalKeyboardKey.numpadEnter,
          control: true,
          shift: true,
          includeRepeats: false,
        ): _AddChildNodeIntent(),
        SingleActivator(
          LogicalKeyboardKey.numpadEnter,
          meta: true,
          shift: true,
          includeRepeats: false,
        ): _AddChildNodeIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyP,
          control: true,
          shift: true,
          includeRepeats: false,
        ): _InsertParentNodeIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyP,
          meta: true,
          shift: true,
          includeRepeats: false,
        ): _InsertParentNodeIntent(),
        SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false):
            _AddSiblingNodeIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter, includeRepeats: false):
            _AddSiblingNodeIntent(),
        SingleActivator(
          LogicalKeyboardKey.enter,
          shift: true,
          includeRepeats: false,
        ): _AddSiblingNodeIntent(insertBefore: true),
        SingleActivator(
          LogicalKeyboardKey.numpadEnter,
          shift: true,
          includeRepeats: false,
        ): _AddSiblingNodeIntent(insertBefore: true),
        SingleActivator(LogicalKeyboardKey.f2, includeRepeats: false):
            _StartNodeEditIntent(),
        SingleActivator(LogicalKeyboardKey.delete):
            _DeleteSelectedNodesIntent(),
        SingleActivator(LogicalKeyboardKey.backspace):
            _DeleteSelectedNodesIntent(),
        SingleActivator(LogicalKeyboardKey.space, includeRepeats: false):
            _ToggleSelectedTaskDoneIntent(),
        SingleActivator(LogicalKeyboardKey.arrowUp):
            _NavigateCanvasDirectionIntent(LogicalKeyboardKey.arrowUp),
        SingleActivator(LogicalKeyboardKey.arrowDown):
            _NavigateCanvasDirectionIntent(LogicalKeyboardKey.arrowDown),
        SingleActivator(LogicalKeyboardKey.arrowLeft):
            _NavigateCanvasDirectionIntent(LogicalKeyboardKey.arrowLeft),
        SingleActivator(LogicalKeyboardKey.arrowRight):
            _NavigateCanvasDirectionIntent(LogicalKeyboardKey.arrowRight),
        SingleActivator(LogicalKeyboardKey.arrowUp, shift: true):
            _ExtendSiblingSelectionIntent(-1),
        SingleActivator(LogicalKeyboardKey.arrowDown, shift: true):
            _ExtendSiblingSelectionIntent(1),
      };

  Map<Type, Action<Intent>> _buildCanvasActions() => <Type, Action<Intent>>{
        _AddChildNodeIntent: _GuardedAction<_AddChildNodeIntent>(
          isEnabledCallback: (_) =>
              _isCanvasShortcutContextReady() &&
              widget.controller.selectedNodeId != null,
          onInvokeCallback: (_) {
            final selectedId = widget.controller.selectedNodeId;
            if (selectedId != null) {
              widget.controller.addChildNode(selectedId);
            }
          },
        ),
        _InsertParentNodeIntent: _GuardedAction<_InsertParentNodeIntent>(
          isEnabledCallback: (_) =>
              _isCanvasShortcutContextReady() &&
              widget.controller.selectedNodeId != null,
          onInvokeCallback: (_) {
            final selectedId = widget.controller.selectedNodeId;
            if (selectedId != null) {
              widget.controller.insertParentNode(selectedId);
            }
          },
        ),
        _AddSiblingNodeIntent: _GuardedAction<_AddSiblingNodeIntent>(
          isEnabledCallback: (_) =>
              _isCanvasShortcutContextReady() &&
              widget.controller.selectedNodeId != null,
          onInvokeCallback: (intent) {
            final selectedId = widget.controller.selectedNodeId;
            if (selectedId != null) {
              widget.controller.addSiblingNode(
                selectedId,
                insertBefore: intent.insertBefore,
              );
            }
          },
        ),
        _StartNodeEditIntent: _GuardedAction<_StartNodeEditIntent>(
          isEnabledCallback: (_) =>
              _isCanvasShortcutContextReady() &&
              widget.controller.selectedNodeId != null,
          onInvokeCallback: (_) {
            final selectedId = widget.controller.selectedNodeId;
            if (selectedId != null) {
              widget.controller.startEditing(selectedId);
            }
          },
        ),
        _DeleteSelectedNodesIntent: _GuardedAction<_DeleteSelectedNodesIntent>(
          isEnabledCallback: (_) =>
              _isCanvasShortcutContextReady() &&
              (_viewportController.selectedEdgeChildIdListenable.value !=
                      null ||
                  widget.controller.selectedCount > 0),
          onInvokeCallback: (_) {
            if (_viewportController.detachSelectedEdge()) return;
            widget.controller.deleteSelectedNodes();
          },
        ),
        _ToggleSelectedTaskDoneIntent:
            _GuardedAction<_ToggleSelectedTaskDoneIntent>(
          isEnabledCallback: (_) {
            if (!_isCanvasShortcutContextReady()) return false;
            final node = widget.controller.selectedNode;
            return node != null && node.isTask;
          },
          onInvokeCallback: (_) {
            final selectedId = widget.controller.selectedNodeId;
            if (selectedId != null) {
              widget.controller.toggleDone(selectedId);
            }
          },
        ),
        _NavigateCanvasDirectionIntent:
            _GuardedAction<_NavigateCanvasDirectionIntent>(
          isEnabledCallback: (_) => _isCanvasShortcutContextReady(),
          onInvokeCallback: (intent) {
            _viewportController.navigateDirection(intent.direction);
          },
        ),
        _ExtendSiblingSelectionIntent:
            _GuardedAction<_ExtendSiblingSelectionIntent>(
          isEnabledCallback: (_) => _isCanvasShortcutContextReady(),
          onInvokeCallback: (intent) {
            widget.controller.extendSiblingSelection(intent.delta);
          },
        ),
      };

  /// 仅用于处理中文输入法下的 Process 键（严格限定画布主焦点且开启单字符打字）与
  /// 物理键位兜底组合键（仅限带 Ctrl/Meta/Alt 修饰键），绝不拦截 Tab / Space / 常规导航键。
  bool _handleImeHardwareKeyFallback(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    final hw = HardwareKeyboard.instance;
    final isPrimaryMod = hw.isControlPressed || hw.isMetaPressed;
    final isShift = hw.isShiftPressed;
    final isAlt = hw.isAltPressed;
    final key = event.logicalKey;
    final phys = event.physicalKey;

    if (key == LogicalKeyboardKey.process) {
      if (!_isCanvasShortcutContextReady()) return false;
      final ctrl = widget.controller;
      final selectedId = ctrl.selectedNodeId;
      if (!ctrl.singleCharTypeToEditEnabled ||
          selectedId == null ||
          ctrl.selectedCount != 1 ||
          isPrimaryMod ||
          isAlt) {
        return false;
      }
      ctrl.startEditing(selectedId, replaceInitialText: '');
      return true;
    }

    if (!isPrimaryMod && !isAlt) return false;
    if (_isWorkbenchShortcutBlocked()) return false;

    final ctrl = widget.controller;
    if (isPrimaryMod && !isAlt) {
      final activeTargetId = ctrl.selectedNodeId ??
          (ctrl.selectedNodeIds.isNotEmpty ? ctrl.selectedNodeIds.first : null);
      if (activeTargetId != null) {
        if (!isShift &&
            phys == PhysicalKeyboardKey.backquote &&
            key != LogicalKeyboardKey.backquote) {
          ctrl.toggleNodeMarkdownFormat(activeTargetId, MdInlineFormat.code);
          return true;
        }
        if (((!isShift &&
                    phys == PhysicalKeyboardKey.bracketLeft &&
                    key != LogicalKeyboardKey.bracketLeft) ||
                (isShift &&
                    phys == PhysicalKeyboardKey.comma &&
                    key != LogicalKeyboardKey.comma))) {
          ctrl.adjustNodeFontSize(activeTargetId, -1);
          return true;
        }
        if (((!isShift &&
                    phys == PhysicalKeyboardKey.bracketRight &&
                    key != LogicalKeyboardKey.bracketRight) ||
                (isShift &&
                    phys == PhysicalKeyboardKey.period &&
                    key != LogicalKeyboardKey.period))) {
          ctrl.adjustNodeFontSize(activeTargetId, 1);
          return true;
        }
      }
      return false;
    }

    if (isAlt && isShift && !isPrimaryMod) {
      final level = _resolveOutlineLevelKey(key, phys);
      if (level != null) {
        ctrl.expandToLevel(level);
        return true;
      }
    }

    return false;
  }

  KeyEventResult _handleCanvasKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (!_isCanvasShortcutContextReady()) return KeyEventResult.ignored;
    final ctrl = widget.controller;
    if (!ctrl.singleCharTypeToEditEnabled) return KeyEventResult.ignored;
    final selectedId = ctrl.selectedNodeId;
    if (selectedId == null || ctrl.selectedCount != 1) {
      return KeyEventResult.ignored;
    }
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.process) {
      ctrl.startEditing(selectedId, replaceInitialText: '');
      return KeyEventResult.handled;
    }
    final ch = event.character;
    if (ch != null &&
        ch.isNotEmpty &&
        ch != ' ' &&
        ch.codeUnits.every((c) => c >= 0x20 && c != 0x7F)) {
      ctrl.startEditing(selectedId, replaceInitialText: ch);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Map<ShortcutActivator, Intent> _buildWorkbenchGlobalShortcuts() =>
      const <ShortcutActivator, Intent>{
        SingleActivator(
          LogicalKeyboardKey.keyK,
          control: true,
          includeRepeats: false,
        ): _OpenCommandPaletteIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyK,
          meta: true,
          includeRepeats: false,
        ): _OpenCommandPaletteIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyK,
          control: true,
          shift: true,
          includeRepeats: false,
        ): _OpenGlobalSearchIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyK,
          meta: true,
          shift: true,
          includeRepeats: false,
        ): _OpenGlobalSearchIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          includeRepeats: false,
        ): _UndoIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyZ,
          meta: true,
          includeRepeats: false,
        ): _UndoIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          shift: true,
          includeRepeats: false,
        ): _RedoIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyZ,
          meta: true,
          shift: true,
          includeRepeats: false,
        ): _RedoIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyY,
          control: true,
          includeRepeats: false,
        ): _RedoIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyY,
          meta: true,
          includeRepeats: false,
        ): _RedoIntent(),
        SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
            _DismissEscapeIntent(),
      };

  bool _canHandleEscapeDismissal() {
    if (!mounted || _hasModalAbove) return false;
    final onboardingMode = _onboardingController.activeMode;
    if (onboardingMode == OnboardingMode.featureSpotlight ||
        onboardingMode == OnboardingMode.productTour ||
        onboardingMode == OnboardingMode.coachMark) {
      return true;
    }
    if (_activeCenterOverlay != null) return true;
    if (_showHomePage) {
      return !_isTextInputFocused() && widget.controller.activeProject != null;
    }
    if (_isWorkbenchShortcutBlocked()) return false;
    return _immersiveMode ||
        _showFindBar ||
        _viewportController.isAddingRelationship ||
        _viewportController.isConnectingToParent ||
        _viewportController.selectedEdgeChildIdListenable.value != null ||
        widget.controller.isDrilledDown ||
        widget.controller.selectedCount > 0;
  }

  void _handleEscapeDismissal() {
    if (!mounted || _hasModalAbove) return;
    if (_onboardingController.activeMode == OnboardingMode.featureSpotlight) {
      _onboardingController.dismissSpotlight();
      return;
    }
    if (_onboardingController.activeMode == OnboardingMode.productTour) {
      _onboardingController.skipProductTour(enterWalkthrough: false);
      return;
    }
    if (_onboardingController.activeMode == OnboardingMode.coachMark) {
      _onboardingController.dismissCoachMark();
      return;
    }
    if (_activeCenterOverlay != null) {
      _closeCenterOverlay();
      return;
    }
    if (_showHomePage) {
      if (!_isTextInputFocused() && widget.controller.activeProject != null) {
        _setHomePageVisible(false);
      }
      return;
    }
    if (_isWorkbenchShortcutBlocked()) return;
    final ctrl = widget.controller;
    if (_immersiveMode) {
      _toggleImmersiveMode(forceValue: false);
      return;
    }
    if (_showFindBar) {
      _updateWorkbenchState(() => _showFindBar = false);
      ctrl.clearSearchHighlights();
      return;
    }
    if (_viewportController.cancelAddRelationship()) return;
    if (_viewportController.cancelConnectToParent()) return;
    if (_viewportController.clearEdgeSelection()) return;
    if (ctrl.exitDrillDown()) return;
    if (ctrl.selectedCount > 0) {
      ctrl.clearSelection();
    }
  }

  Map<Type, Action<Intent>> _buildWorkbenchGlobalActions() =>
      <Type, Action<Intent>>{
        _OpenCommandPaletteIntent: _GuardedAction<_OpenCommandPaletteIntent>(
          isEnabledCallback: (_) =>
              mounted &&
              !_hasModalAbove &&
              _activeCenterOverlay == null &&
              !_paletteController.isOpen,
          onInvokeCallback: (_) => _paletteController.open(),
        ),
        _OpenGlobalSearchIntent: _GuardedAction<_OpenGlobalSearchIntent>(
          isEnabledCallback: (_) =>
              mounted &&
              !_hasModalAbove &&
              _activeCenterOverlay == null &&
              !_paletteController.isOpen &&
              !_isProjectMenuOpen &&
              !_isCanvasContextMenuOpen,
          onInvokeCallback: (_) => unawaited(_openGlobalSearch()),
        ),
        _UndoIntent: _GuardedAction<_UndoIntent>(
          isEnabledCallback: (_) => !_isWorkbenchShortcutBlocked(),
          onInvokeCallback: (_) => widget.controller.undo(),
        ),
        _RedoIntent: _GuardedAction<_RedoIntent>(
          isEnabledCallback: (_) => !_isWorkbenchShortcutBlocked(),
          onInvokeCallback: (_) => widget.controller.redo(),
        ),
        _DismissEscapeIntent: _GuardedAction<_DismissEscapeIntent>(
          isEnabledCallback: (_) => _canHandleEscapeDismissal(),
          onInvokeCallback: (_) => _handleEscapeDismissal(),
        ),
      };

  KeyEventResult _handleWorkbenchRootKeyEvent(FocusNode node, KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_hasModalAbove || _activeCenterOverlay != null) {
      return KeyEventResult.ignored;
    }

    final hw = HardwareKeyboard.instance;
    final isPrimaryMod = hw.isControlPressed || hw.isMetaPressed;
    final isShift = hw.isShiftPressed;
    final isAlt = hw.isAltPressed;

    // 仅处理带修饰键的全局工作台快捷键，绝不拦截未修饰的 Tab / Shift+Tab / Space / 单字符键。
    if (!isPrimaryMod && !isAlt) {
      return KeyEventResult.ignored;
    }

    if (_showHomePage) {
      if (!_isTextInputFocused()) {
        if (isPrimaryMod &&
            !isShift &&
            !isAlt &&
            event.logicalKey == LogicalKeyboardKey.keyH) {
          _setHomePageVisible(false);
          return KeyEventResult.handled;
        }
        if (isPrimaryMod &&
            !isShift &&
            !isAlt &&
            event.logicalKey == LogicalKeyboardKey.keyN) {
          unawaited(_promptCreateProject(exitHomeOnCreate: true));
          return KeyEventResult.handled;
        }
        if (isPrimaryMod &&
            !isShift &&
            !isAlt &&
            event.logicalKey == LogicalKeyboardKey.comma) {
          _openSettings();
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    }

    if (_isWorkbenchShortcutBlocked()) {
      return KeyEventResult.ignored;
    }

    final ctrl = widget.controller;
    final key = event.logicalKey;
    final phys = event.physicalKey;

    if (isPrimaryMod && isAlt) {
      final selectedId = ctrl.selectedNodeId;
      if (key == LogicalKeyboardKey.keyM && selectedId != null) {
        _openInspectorAndFocusNote(selectedId);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyF) {
        _toggleImmersiveMode();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.slash ||
          key == LogicalKeyboardKey.numpadDivide) {
        ctrl.collapseToLevelOne();
        AetherToastManager.of(context).show(
          '已收起全部二级分支',
          tone: AetherFeedbackTone.info,
        );
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyC && selectedId != null) {
        if (ctrl.copyNodeStyle(selectedId)) {
          AetherToastManager.of(context).show(
            '已复制节点样式，选中其他节点按 Ctrl+Alt+V 粘贴',
            tone: AetherFeedbackTone.info,
          );
          return KeyEventResult.handled;
        }
      }
      if (key == LogicalKeyboardKey.keyV &&
          ctrl.hasCopiedNodeStyle &&
          ctrl.selectedCount > 0) {
        final pasted = ctrl.pasteNodeStyleToNodes(ctrl.selectedNodeIds);
        if (pasted > 0) {
          AetherToastManager.of(context).show(
            pasted > 1 ? '已将样式粘贴到 $pasted 个节点' : '已粘贴节点样式',
            tone: AetherFeedbackTone.success,
          );
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    }

    if (isPrimaryMod && !isAlt) {
      final activeTargetId = ctrl.selectedNodeId ??
          (ctrl.selectedNodeIds.isNotEmpty ? ctrl.selectedNodeIds.first : null);
      if (!isShift && key == LogicalKeyboardKey.keyB && activeTargetId != null) {
        ctrl.toggleNodeMarkdownFormat(activeTargetId, MdInlineFormat.bold);
        return KeyEventResult.handled;
      }
      if (!isShift && key == LogicalKeyboardKey.keyI && activeTargetId != null) {
        ctrl.toggleNodeMarkdownFormat(activeTargetId, MdInlineFormat.italic);
        return KeyEventResult.handled;
      }
      if (!isShift && key == LogicalKeyboardKey.keyU && activeTargetId != null) {
        ctrl.toggleNodeMarkdownFormat(activeTargetId, MdInlineFormat.underline);
        return KeyEventResult.handled;
      }
      if (isShift && key == LogicalKeyboardKey.keyX && activeTargetId != null) {
        ctrl.toggleNodeMarkdownFormat(
          activeTargetId,
          MdInlineFormat.strikethrough,
        );
        return KeyEventResult.handled;
      }
      if (!isShift &&
          key == LogicalKeyboardKey.backquote &&
          activeTargetId != null) {
        ctrl.toggleNodeMarkdownFormat(activeTargetId, MdInlineFormat.code);
        return KeyEventResult.handled;
      }
      if (((!isShift && key == LogicalKeyboardKey.bracketLeft) ||
              (isShift && key == LogicalKeyboardKey.comma)) &&
          activeTargetId != null) {
        ctrl.adjustNodeFontSize(activeTargetId, -1);
        return KeyEventResult.handled;
      }
      if (((!isShift && key == LogicalKeyboardKey.bracketRight) ||
              (isShift && key == LogicalKeyboardKey.period)) &&
          activeTargetId != null) {
        ctrl.adjustNodeFontSize(activeTargetId, 1);
        return KeyEventResult.handled;
      }
      if (isShift && key == LogicalKeyboardKey.space && activeTargetId != null) {
        ctrl.resetNodeStyle(activeTargetId);
        AetherToastManager.of(context).show(
          '已清除节点外观样式（Ctrl+Z 可撤销）',
          tone: AetherFeedbackTone.info,
        );
        return KeyEventResult.handled;
      }
      if (isShift &&
          (key == LogicalKeyboardKey.digit9 ||
              key == LogicalKeyboardKey.numpad9 ||
              phys == PhysicalKeyboardKey.digit9 ||
              phys == PhysicalKeyboardKey.numpad9) &&
          activeTargetId != null) {
        ctrl.toggleTask(activeTargetId);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.backspace && ctrl.selectedNodeId != null) {
        final removed = ctrl.removeNodeKeepingChildren(ctrl.selectedNodeId!);
        if (removed) {
          AetherToastManager.of(context).show(
            '已移除当前节点并保留子分支（Ctrl+Z 可撤销）',
            tone: AetherFeedbackTone.info,
          );
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }
      if (!isShift && key == LogicalKeyboardKey.keyD && ctrl.selectedCount > 0) {
        final cloned = ctrl.duplicateSelectedNodes();
        if (cloned.isNotEmpty) {
          AetherToastManager.of(context).show(
            cloned.length > 1
                ? '已克隆 ${cloned.length} 个节点副本'
                : '已克隆当前节点副本',
            tone: AetherFeedbackTone.success,
          );
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }
      if (!isShift && key == LogicalKeyboardKey.keyR) {
        _centerOnRootNode();
        return KeyEventResult.handled;
      }
      if (!isShift && key == LogicalKeyboardKey.keyH) {
        _setHomePageVisible(!_showHomePage);
        return KeyEventResult.handled;
      }
      if (!isShift && key == LogicalKeyboardKey.keyN) {
        unawaited(_promptCreateProject());
        return KeyEventResult.handled;
      }
      if (!isShift && key == LogicalKeyboardKey.comma) {
        _openSettings();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyA) {
        ctrl.selectAllVisibleNodes();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyC && ctrl.selectedCount > 0) {
        unawaited(_handleCopyNodes());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyX && ctrl.selectedCount > 0) {
        unawaited(_handleCutNodes());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyV) {
        unawaited(_handlePasteNodes());
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit0 ||
          key == LogicalKeyboardKey.numpad0) {
        _viewportController.fitToScreen();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit1 ||
          key == LogicalKeyboardKey.numpad1) {
        _viewportController.resetZoom();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.equal ||
          key == LogicalKeyboardKey.add ||
          key == LogicalKeyboardKey.numpadAdd) {
        _viewportController.zoomIn();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.minus ||
          key == LogicalKeyboardKey.numpadSubtract) {
        _viewportController.zoomOut();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.slash ||
          key == LogicalKeyboardKey.numpadDivide) {
        if (isShift) {
          _openShortcutsCheatsheet();
          return KeyEventResult.handled;
        }
        if (ctrl.selectedNodeId != null) {
          ctrl.toggleCollapse(ctrl.selectedNodeId!);
          return KeyEventResult.handled;
        }
      }
      if (key == LogicalKeyboardKey.backslash ||
          phys == PhysicalKeyboardKey.backslash) {
        if (isShift) {
          _setInspectorVisible(!_showInspector);
        } else {
          _setLeftSidebarVisible(!_showLeftSidebar);
        }
        return KeyEventResult.handled;
      }
      if (isShift && key == LogicalKeyboardKey.keyT) {
        _setFloatingTodoVisible(!_showFloatingTodoSidebar);
        return KeyEventResult.handled;
      }
      if (isShift && key == LogicalKeyboardKey.keyN) {
        unawaited(
          _handleInsertFromTemplate(
            targetParentId: ctrl.selectedNodeId,
            floatingRelativeToRoot: ctrl.selectedNodeId == null
                ? _viewportController.viewportCenterRelativeToRoot()
                : null,
          ),
        );
        return KeyEventResult.handled;
      }
      if (isShift && key == LogicalKeyboardKey.keyR && ctrl.selectedNodeId != null) {
        final started =
            _viewportController.startAddRelationship(ctrl.selectedNodeId!);
        if (started) {
          _maybePromptDeferredFeature(
            DeferredFeatureKind.relationshipAndAnnotations,
          );
        }
        return started ? KeyEventResult.handled : KeyEventResult.ignored;
      }
      if (isShift && key == LogicalKeyboardKey.keyB && ctrl.selectedCount > 0) {
        final id = ctrl.addBoundaryForNodes(ctrl.selectedNodeIds);
        if (id != null) {
          AetherToastManager.of(context).show(
            '已添加外框分组（点击标题可编辑或删除）',
            tone: AetherFeedbackTone.success,
          );
          _maybePromptDeferredFeature(
            DeferredFeatureKind.relationshipAndAnnotations,
          );
          return KeyEventResult.handled;
        }
      }
      if (isShift && key == LogicalKeyboardKey.keyS && ctrl.selectedCount > 0) {
        final id = ctrl.addSummaryForNodes(ctrl.selectedNodeIds);
        if (id != null) {
          AetherToastManager.of(context).show(
            '已添加分支概要（点击概要卡片可编辑或删除）',
            tone: AetherFeedbackTone.success,
          );
          _maybePromptDeferredFeature(
            DeferredFeatureKind.relationshipAndAnnotations,
          );
          return KeyEventResult.handled;
        }
      }
      if (isShift && key == LogicalKeyboardKey.keyE) {
        unawaited(_openImportExportHub());
        return KeyEventResult.handled;
      }
      if (!isShift && key == LogicalKeyboardKey.keyM) {
        _toggleMinimap();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyF) {
        if (isShift) {
          if (ctrl.isDrilledDown &&
              ctrl.selectedNodeId == ctrl.drillDownRootId) {
            ctrl.exitDrillDown();
            return KeyEventResult.handled;
          }
          final targetId = ctrl.selectedNodeId;
          if (targetId != null && ctrl.enterDrillDown(targetId)) {
            return KeyEventResult.handled;
          }
          if (ctrl.isDrilledDown) {
            ctrl.exitDrillDown();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }
        _setFindBarVisible(true);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (isAlt && !isPrimaryMod) {
      if (isShift && key == LogicalKeyboardKey.keyA) {
        ctrl.expandAllNodes();
        return KeyEventResult.handled;
      }
      final selectedId = ctrl.selectedNodeId;
      if (selectedId != null) {
        if (isShift && key == LogicalKeyboardKey.arrowLeft) {
          return ctrl.promoteNode(selectedId)
              ? KeyEventResult.handled
              : KeyEventResult.ignored;
        }
        if (isShift && key == LogicalKeyboardKey.arrowRight) {
          return ctrl.demoteNode(selectedId)
              ? KeyEventResult.handled
              : KeyEventResult.ignored;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          return ctrl.reorderNode(selectedId, -1)
              ? KeyEventResult.handled
              : KeyEventResult.ignored;
        }
        if (key == LogicalKeyboardKey.arrowDown) {
          return ctrl.reorderNode(selectedId, 1)
              ? KeyEventResult.handled
              : KeyEventResult.ignored;
        }
        if (key == LogicalKeyboardKey.keyE) {
          final node = ctrl.activeProject?.nodes[selectedId];
          if (node != null && node.supportsContentCollapse) {
            ctrl.toggleNodeContentCollapsed(selectedId);
            return KeyEventResult.handled;
          }
        }
        if (key == LogicalKeyboardKey.keyP) {
          final node = ctrl.activeProject?.nodes[selectedId];
          if (node != null && node.kind == NodeKind.file) {
            final cur =
                node.payload?.fileDisplayMode ?? FileNodeDisplayMode.badgeCard;
            ctrl.setFileNodeDisplayMode(
              selectedId,
              cur == FileNodeDisplayMode.inlinePreview
                  ? FileNodeDisplayMode.badgeCard
                  : FileNodeDisplayMode.inlinePreview,
            );
            return KeyEventResult.handled;
          }
        }
        if (key == LogicalKeyboardKey.keyL) {
          final project = ctrl.activeProject;
          final node = project?.nodes[selectedId];
          if (isShift) {
            final hasConnectedSelected = project != null &&
                ctrl.selectedNodeIds.any((id) {
                  final n = project.nodes[id];
                  return n != null && !n.isRoot && !n.isFloating;
                });
            if ((node != null && !node.isRoot && !node.isFloating) ||
                hasConnectedSelected) {
              return _viewportController.detachNodeFromParent(selectedId)
                  ? KeyEventResult.handled
                  : KeyEventResult.ignored;
            }
            return KeyEventResult.ignored;
          }
          final hasFloatingSelected = project != null &&
              ctrl.selectedNodeIds
                  .any((id) => project.nodes[id]?.isFloating ?? false);
          if ((node?.isFloating ?? false) || hasFloatingSelected) {
            return _viewportController.startConnectToParent(selectedId)
                ? KeyEventResult.handled
                : KeyEventResult.ignored;
          }
        }
      }
      return KeyEventResult.ignored;
    }

    return KeyEventResult.ignored;
  }

  int? _resolveOutlineLevelKey(
    LogicalKeyboardKey key,
    PhysicalKeyboardKey phys,
  ) {
    if (key == LogicalKeyboardKey.digit1 ||
        key == LogicalKeyboardKey.numpad1 ||
        phys == PhysicalKeyboardKey.digit1 ||
        phys == PhysicalKeyboardKey.numpad1) {
      return 1;
    }
    if (key == LogicalKeyboardKey.digit2 ||
        key == LogicalKeyboardKey.numpad2 ||
        phys == PhysicalKeyboardKey.digit2 ||
        phys == PhysicalKeyboardKey.numpad2) {
      return 2;
    }
    if (key == LogicalKeyboardKey.digit3 ||
        key == LogicalKeyboardKey.numpad3 ||
        phys == PhysicalKeyboardKey.digit3 ||
        phys == PhysicalKeyboardKey.numpad3) {
      return 3;
    }
    if (key == LogicalKeyboardKey.digit4 ||
        key == LogicalKeyboardKey.numpad4 ||
        phys == PhysicalKeyboardKey.digit4 ||
        phys == PhysicalKeyboardKey.numpad4) {
      return 4;
    }
    if (key == LogicalKeyboardKey.digit5 ||
        key == LogicalKeyboardKey.numpad5 ||
        phys == PhysicalKeyboardKey.digit5 ||
        phys == PhysicalKeyboardKey.numpad5) {
      return 5;
    }
    if (key == LogicalKeyboardKey.digit6 ||
        key == LogicalKeyboardKey.numpad6 ||
        phys == PhysicalKeyboardKey.digit6 ||
        phys == PhysicalKeyboardKey.numpad6) {
      return 6;
    }
    if (key == LogicalKeyboardKey.digit7 ||
        key == LogicalKeyboardKey.numpad7 ||
        phys == PhysicalKeyboardKey.digit7 ||
        phys == PhysicalKeyboardKey.numpad7) {
      return 7;
    }
    if (key == LogicalKeyboardKey.digit8 ||
        key == LogicalKeyboardKey.numpad8 ||
        phys == PhysicalKeyboardKey.digit8 ||
        phys == PhysicalKeyboardKey.numpad8) {
      return 8;
    }
    if (key == LogicalKeyboardKey.digit9 ||
        key == LogicalKeyboardKey.numpad9 ||
        phys == PhysicalKeyboardKey.digit9 ||
        phys == PhysicalKeyboardKey.numpad9) {
      return 9;
    }
    return null;
  }

  Future<void> _handleCopyNodes() async {
    final ctrl = widget.controller;
    final count = ctrl.topLevelSelectedNodeIds().length;
    final md = ctrl.copySelectedNodes();
    if (md == null) return;
    await Clipboard.setData(ClipboardData(text: md));
    if (!mounted) return;
    AetherToastManager.of(context).show(
      count > 1 ? '已复制 $count 个节点及分支' : '已复制节点/子树',
      tone: AetherFeedbackTone.info,
    );
  }

  Future<void> _handleCutNodes() async {
    final ctrl = widget.controller;
    final count = ctrl.topLevelSelectedNodeIds(excludeRoot: true).length;
    if (count == 0) {
      if (ctrl.selectedNode?.isRoot == true && mounted) {
        AetherToastManager.of(context).show(
          '中心根节点不可剪切',
          tone: AetherFeedbackTone.warning,
        );
      }
      return;
    }
    final md = ctrl.cutSelectedNodes();
    if (md == null) return;
    await Clipboard.setData(ClipboardData(text: md));
    if (!mounted) return;
    AetherToastManager.of(context).show(
      count > 1 ? '已剪切 $count 个节点及分支（Ctrl+Z 可撤销）' : '已剪切节点/子树（Ctrl+Z 可撤销）',
      tone: AetherFeedbackTone.info,
    );
  }

  Future<void> _handlePasteNodes({
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) async {
    final ctrl = widget.controller;
    if (ctrl.activeProject == null) return;

    final String? resolvedParentId;
    final Offset? resolvedFloatingPos;
    if (targetParentId != null) {
      resolvedParentId = targetParentId;
      resolvedFloatingPos = null;
    } else if (floatingRelativeToRoot != null) {
      resolvedParentId = null;
      resolvedFloatingPos = floatingRelativeToRoot;
    } else if (ctrl.selectedNodeId != null) {
      resolvedParentId = ctrl.selectedNodeId;
      resolvedFloatingPos = null;
    } else {
      resolvedParentId = null;
      resolvedFloatingPos = _viewportController.viewportCenterRelativeToRoot();
    }

    ClipboardData? clipData;
    try {
      clipData = await Clipboard.getData(Clipboard.kTextPlain);
    } catch (_) {
      clipData = null;
    }
    if (!mounted) return;

    final clipText = clipData?.text ?? '';
    final trimmed = clipText.trim();

    // 当剪贴板无文本时，优先探测系统剪贴板位图（截图直接粘贴为独立图片节点）
    if (trimmed.isEmpty &&
        !ctrl.hasInternalClipboard &&
        MediaPreviewService.instance.supportsLocalMedia) {
      final pastedImg = await MediaPreviewService.instance
          .readClipboardImageToFile(ctrl.activeProject!.id);
      if (!mounted) return;
      if (pastedImg != null) {
        final createdId = ctrl.addRichNode(
          parentId: resolvedParentId,
          floatingRelativeToRoot: resolvedFloatingPos,
          kind: NodeKind.image,
          title: pastedImg.name,
          payload: NodePayload(
            imageLocalPath: pastedImg.localPath,
            imageManagedPath: pastedImg.managedPath,
            imageNaturalWidth: pastedImg.naturalWidth,
            imageNaturalHeight: pastedImg.naturalHeight,
            displayWidth: 248.0,
            thumbnailBase64: pastedImg.thumbnailBase64,
            thumbnailMime: pastedImg.thumbnailMime,
            thumbnailWidth: pastedImg.thumbnailWidth,
            thumbnailHeight: pastedImg.thumbnailHeight,
            thumbnailSourceKey: pastedImg.thumbnailSourceKey,
          ),
        );
        if (createdId != null &&
            pastedImg.thumbnailBase64 == null &&
            pastedImg.localPath != null) {
          unawaited(
            _attachThumbnailInBackground(
              createdId,
              localPath: pastedImg.localPath!,
              fileName: pastedImg.name,
              mimeType: 'image/png',
            ),
          );
        }
        AetherToastManager.of(context).show(
          '已从剪贴板粘贴为图片节点',
          tone: AetherFeedbackTone.success,
        );
        return;
      }
    }

    if (ctrl.hasInternalClipboard &&
        (trimmed.isEmpty ||
            trimmed == ctrl.lastCopiedPlainText?.trim())) {
      final pasted = ctrl.pasteInternalSubtrees(
        targetParentId: resolvedParentId,
        floatingRelativeToRoot: resolvedFloatingPos,
      );
      if (pasted > 0 && mounted) {
        AetherToastManager.of(context).show(
          pasted > 1 ? '已粘贴 $pasted 个节点及分支' : '已粘贴节点/子树',
          tone: AetherFeedbackTone.success,
        );
      }
      return;
    }

    if (trimmed.isEmpty) return;

    // 单条 http(s) 网址直接智能生成网页书签节点
    final singleUrlUri = (!trimmed.contains('\n') && !trimmed.contains(' '))
        ? Uri.tryParse(trimmed)
        : null;
    if (singleUrlUri != null &&
        (singleUrlUri.scheme == 'http' || singleUrlUri.scheme == 'https') &&
        singleUrlUri.host.isNotEmpty) {
      ctrl.addRichNode(
        parentId: resolvedParentId,
        floatingRelativeToRoot: resolvedFloatingPos,
        kind: NodeKind.link,
        title: singleUrlUri.host,
        payload: NodePayload(
          linkUrl: trimmed,
          linkDomain: singleUrlUri.host,
        ),
      );
      if (mounted) {
        AetherToastManager.of(context).show(
          '已识别网址并创建网页书签节点',
          tone: AetherFeedbackTone.success,
        );
      }
      return;
    }

    if (shouldPromptMarkdownPasteChoice(clipText)) {
      final drafts = parseMarkdownOutlineForPaste(clipText);
      final splitCount = countDraftNodes(drafts);
      if (splitCount <= 0) return;

      final choice = await showMarkdownPasteChoiceDialog(
        context,
        rawText: clipText,
        splitNodeCount: splitCount,
      );
      if (choice == null || !mounted) return;

      if (choice == MarkdownPasteMode.split) {
        final added = ctrl.pasteMarkdownSplitAsNodes(
          clipText,
          targetParentId: resolvedParentId,
          floatingRelativeToRoot: resolvedFloatingPos,
        );
        if (added > 0 && mounted) {
          AetherToastManager.of(context).show(
            '已自动分段粘贴 $added 个节点（Ctrl+Z 可撤销）',
            tone: AetherFeedbackTone.success,
          );
        }
      } else {
        final id = ctrl.pasteRawTextAsNode(
          clipText,
          targetParentId: resolvedParentId,
          floatingRelativeToRoot: resolvedFloatingPos,
        );
        if (id != null && mounted) {
          AetherToastManager.of(context).show(
            '已按原文粘贴为 1 个节点',
            tone: AetherFeedbackTone.success,
          );
        }
      }
      return;
    }

    final id = ctrl.pasteRawTextAsNode(
      clipText,
      targetParentId: resolvedParentId,
      floatingRelativeToRoot: resolvedFloatingPos,
    );
    if (id != null && mounted) {
      AetherToastManager.of(context).show(
        '已粘贴为新节点',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  void _openQuickSearch() {
    if (_hasModalAbove ||
        _activeCenterOverlay != null ||
        widget.controller.activeProject == null) {
      return;
    }
    _paletteController.open();
  }

  void _openShortcutsCheatsheet() {
    if (_hasModalAbove) return;
    if (widget.controller.isEditing) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _updateWorkbenchState(() {
      _returnToDeliverablesAfterSettings = false;
      _activeCenterOverlay = _CenterOverlayKind.shortcuts;
      _renderedCenterOverlay = _CenterOverlayKind.shortcuts;
    });
    if (_reduceMotion) {
      _centerOverlayAnim.value = 1.0;
    } else {
      _centerOverlayAnim.forward();
    }
    _scheduleHitRegionsReport();
  }

  AetherCommandModel _buildCommandModel(MindMapController ctrl) {
    final project = ctrl.activeProject;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_cachedCommandModel != null &&
        identical(_cmdCacheProject, project) &&
        _cmdCacheSelectedId == ctrl.selectedNodeId &&
        _cmdCacheIsDark == isDark &&
        _cmdCacheFocusMode == ctrl.isFocusBranchMode &&
        _cmdCacheLighting == ctrl.surfaceLightingEnabled &&
        _cmdCacheUiScale == ctrl.uiScale &&
        _cmdCacheDensity == ctrl.density &&
        _cmdCacheLeftSidebar == _showLeftSidebar &&
        _cmdCacheFloatingTodo == _showFloatingTodoSidebar &&
        _cmdCacheMinimap == _showMinimap &&
        _cmdCacheImmersiveMode == _immersiveMode) {
      return _cachedCommandModel!;
    }
    _cmdCacheProject = project;
    _cmdCacheSelectedId = ctrl.selectedNodeId;
    _cmdCacheIsDark = isDark;
    _cmdCacheFocusMode = ctrl.isFocusBranchMode;
    _cmdCacheLighting = ctrl.surfaceLightingEnabled;
    _cmdCacheUiScale = ctrl.uiScale;
    _cmdCacheDensity = ctrl.density;
    _cmdCacheLeftSidebar = _showLeftSidebar;
    _cmdCacheFloatingTodo = _showFloatingTodoSidebar;
    _cmdCacheMinimap = _showMinimap;
    _cmdCacheImmersiveMode = _immersiveMode;
    final model = AetherCommandModel([
      AetherCommandItem(
        '跨项目全局搜索',
        group: '检索',
        subtitle: '在所有项目和画布中查找节点内容',
        icon: AetherIcons.search,
        shortcut: 'Ctrl+Shift+K',
        onPressed: () => _openGlobalSearch(),
      ),
      if (project != null)
        for (final node in project.nodes.values)
          AetherCommandItem(
            extractPlainFirstLine(node.title),
            group: '节点定位',
            subtitle: node.hasNote ? stripMarkdownToPlainText(node.note) : '',
            keywords: node.title,
            icon: node.isRoot
                ? AetherIcons.hub
                : (node.isTask ? AetherIcons.taskAlt : AetherIcons.label),
            onPressed: () {
              ctrl.selectNode(node.id);
              _viewportController.centerOnNode(node.id);
            },
          ),
      AetherCommandItem(
        '项目历史快照',
        group: '整库备份与历史',
        subtitle: '比较并恢复此前保存的版本',
        icon: AetherIcons.history,
        onPressed: () => _runImportExportAction(ImportExportAction.openProjectHistory),
      ),
      AetherCommandItem(
        '导出整库备份 (.zip)',
        group: '整库备份与历史',
        subtitle: '包含回收站项目和节点对话',
        icon: AetherIcons.download,
        onPressed: () => _runImportExportAction(ImportExportAction.exportWorkspaceBackup),
      ),
      AetherCommandItem(
        '恢复整库备份 (.zip)',
        group: '整库备份与历史',
        subtitle: '预览后选择合并或覆盖同 ID 项目',
        icon: AetherIcons.upload,
        onPressed: () => _runImportExportAction(ImportExportAction.restoreWorkspaceBackup),
      ),
      AetherCommandItem(
        '跨项目核心交付物汇总与 STAR 总结',
        group: 'AI 助手',
        subtitle: '汇总所有项目的核心交付物与自定义属性，生成 STAR 复盘或离线 Markdown',
        keywords: 'deliverables star summary portfolio 交付物 成果 汇总 总结 简历',
        icon: AetherIcons.workspacePremium,
        onPressed: _openDeliverablesHub,
      ),
      AetherCommandItem(
        'AI 一句话生成项目导图',
        group: 'AI 助手',
        subtitle: '根据一句话目标自动生成多级项目框架与可执行任务',
        keywords: 'ai generate mindmap outline 生成 导图 框架',
        icon: AetherIcons.autoAwesome,
        onPressed: _promptAiGenerateProject,
      ),
      if (ctrl.selectedNodeId != null) ...[
        AetherCommandItem(
          'AI 拆解当前节点为子任务',
          group: 'AI 助手',
          subtitle: '结合父级路径与备注，一键生成 3~6 个可执行子任务',
          keywords: 'ai decompose split tasks 拆解 子任务',
          icon: AetherIcons.accountTree,
          onPressed: () => unawaited(_runAiDecomposeFor(ctrl.selectedNodeId!)),
        ),
        AetherCommandItem(
          '围绕当前节点进行 AI 对话',
          group: 'AI 助手',
          subtitle: '在右侧 AI 页围绕节点上下文讨论，并一键转为子节点',
          keywords: 'ai chat assistant 对话 问答 助手',
          icon: AetherIcons.chatBubble,
          onPressed: () =>
              _openInspectorFor(ctrl.selectedNodeId!, tabIndex: 3),
        ),
      ],
      AetherCommandItem(
        'AI 模型配置',
        group: 'AI 助手',
        subtitle: '配置 DeepSeek / OpenAI / 硅基流动 / 本地 Ollama 接口与密钥',
        keywords: 'ai config api key model deepseek openai ollama 模型 密钥',
        icon: AetherIcons.smartToy,
        onPressed: () => _openSettings(focusAiSection: true),
      ),
      AetherCommandItem(
        '本地 MCP 与 Hook 服务设置',
        group: 'AI 助手',
        subtitle: '查看 127.0.0.1 本地 MCP 地址并一键复制 Antigravity / Codex 接入配置',
        keywords: 'mcp hook harness antigravity codex deepseek 本地 服务 联动',
        icon: AetherIcons.hub,
        onPressed: () => _openSettings(focusMcpSection: true),
      ),
      AetherCommandItem(
        '外观与光影设置',
        group: '快捷操作',
        subtitle: '开关立体光影、材质模式、阻尼手感、界面缩放与强调色',
        keywords: 'settings appearance lighting scale zoom 主题 光影 设置 缩放',
        icon: AetherIcons.settings,
        onPressed: _openSettings,
      ),
      AetherCommandItem(
        '放大界面整体缩放 (+10%)',
        group: '快捷操作',
        keywords: 'ui scale zoom in 界面 放大 缩放',
        icon: AetherIcons.zoomIn,
        onPressed: () => ctrl.setUiScale(ctrl.uiScale + 0.10),
      ),
      AetherCommandItem(
        '缩小界面整体缩放 (-10%)',
        group: '快捷操作',
        keywords: 'ui scale zoom out 界面 缩小 缩放',
        icon: AetherIcons.zoomOut,
        onPressed: () => ctrl.setUiScale(ctrl.uiScale - 0.10),
      ),
      AetherCommandItem(
        '恢复界面整体缩放为 100%',
        group: '快捷操作',
        keywords: 'ui scale reset 100 界面 缩放 重置',
        icon: AetherIcons.restartAlt,
        onPressed: () => ctrl.setUiScale(1.0),
      ),
      AetherCommandItem(
        isDark ? '切换为浅色主题' : '切换为深色主题',
        group: '快捷操作',
        keywords: 'theme dark light 深色 浅色 主题',
        icon: isDark ? AetherIcons.lightMode : AetherIcons.darkMode,
        onPressed: () => ctrl.setThemeMode(
          isDark ? ThemeMode.light : ThemeMode.dark,
        ),
      ),
      AetherCommandItem(
        ctrl.layoutMode == LayoutMode.auto ? '切换到自由拖动模式' : '切换到自动排版模式',
        group: '快捷操作',
        keywords: 'layout auto free 排版 自由 自动',
        icon: ctrl.layoutMode == LayoutMode.auto
            ? AetherIcons.openWith
            : AetherIcons.accountTree,
        onPressed: () {
          final nextMode = ctrl.layoutMode == LayoutMode.auto
              ? LayoutMode.free
              : LayoutMode.auto;
          ctrl.setLayoutMode(nextMode);
          if (nextMode == LayoutMode.free) {
            _maybePromptDeferredFeature(DeferredFeatureKind.freeLayoutMode);
          }
        },
      ),
      AetherCommandItem(
        '在线分享当前导图...',
        group: '快捷操作',
        subtitle: '生成临时分享链接，他人打开后可直接保存到自己的 ExMind',
        keywords: 'share link online relay 分享 链接 在线',
        icon: AetherIcons.link,
        onPressed: () => unawaited(_openShareCurrentProject()),
      ),
      AetherCommandItem(
        '打开在线分享链接...',
        group: '快捷操作',
        subtitle: '粘贴他人分享的 ExMind 链接，预览或保存到本地',
        keywords: 'open share link import 打开 分享 链接',
        icon: AetherIcons.openInNew,
        onPressed: () => unawaited(_openSharedLinkFromDialog()),
      ),
      AetherCommandItem(
        '适应屏幕居中',
        group: '快捷操作',
        keywords: 'fit zoom center 居中 适应 缩放',
        icon: AetherIcons.fitScreen,
        shortcut: 'Ctrl+0',
        onPressed: _viewportController.fitToScreen,
      ),
      AetherCommandItem(
        '恢复 100% 画布缩放',
        group: '快捷操作',
        keywords: 'reset zoom 100 缩放 复原',
        icon: AetherIcons.restartAlt,
        shortcut: 'Ctrl+1',
        onPressed: _viewportController.resetZoom,
      ),
      AetherCommandItem(
        '展开全部节点',
        group: '快捷操作',
        keywords: 'expand all unfold 展开 全部 分支',
        icon: AetherIcons.unfoldMore,
        onPressed: ctrl.expandAllNodes,
      ),
      AetherCommandItem(
        '收起全部二级分支',
        group: '快捷操作',
        keywords: 'collapse fold level 折叠 收起 一级 二级',
        icon: AetherIcons.unfoldLess,
        shortcut: 'Ctrl+Alt+/',
        onPressed: ctrl.collapseToLevelOne,
      ),
      AetherCommandItem(
        '回到核心节点',
        group: '快捷操作',
        keywords: 'center root home 回到 核心 居中 根',
        icon: AetherIcons.myLocation,
        shortcut: 'Ctrl+R',
        onPressed: _centerOnRootNode,
      ),
      AetherCommandItem(
        _immersiveMode ? '退出沉浸画布模式' : '进入沉浸画布模式',
        group: '快捷操作',
        subtitle: '隐藏工具栏与双侧栏，专注导图创作（按 Esc 退出）',
        keywords: 'immersive focus canvas fullscreen 沉浸 画布 全屏 专注',
        icon: _immersiveMode ? AetherIcons.fullscreenExit : AetherIcons.fullscreen,
        shortcut: 'Ctrl+Alt+F',
        onPressed: _toggleImmersiveMode,
      ),
      if (ctrl.selectedNode != null && !ctrl.selectedNode!.isRoot) ...[
        AetherCommandItem(
          '克隆所选节点副本',
          group: '快捷操作',
          keywords: 'duplicate clone copy 克隆 副本',
          icon: AetherIcons.contentCopy,
          shortcut: 'Ctrl+D',
          onPressed: () {
            final cloned = ctrl.duplicateSelectedNodes();
            if (cloned.isNotEmpty) {
              AetherToastManager.of(context).show(
                cloned.length > 1
                    ? '已克隆 ${cloned.length} 个节点副本'
                    : '已克隆当前节点副本',
                tone: AetherFeedbackTone.success,
              );
            }
          },
        ),
        AetherCommandItem(
          '仅移除当前节点（子分支自动上提）',
          group: '快捷操作',
          keywords: 'remove node keep children promote 移除 节点 保留 子节点 上提',
          icon: AetherIcons.backspace,
          shortcut: 'Ctrl+Backspace',
          onPressed: () {
            if (ctrl.removeNodeKeepingChildren(ctrl.selectedNodeId!)) {
              AetherToastManager.of(context).show(
                '已移除当前节点并保留子分支（Ctrl+Z 可撤销）',
                tone: AetherFeedbackTone.info,
              );
            }
          },
        ),
        AetherCommandItem(
          '将当前分支拆分为独立子图',
          group: '快捷操作',
          subtitle: '提取所选分支及其子层级到同项目新画布标签页',
          keywords: 'split branch sheet submap 拆分 独立 子图 新画布',
          icon: AetherIcons.splitscreen,
          onPressed: () {
            final newSheetId = ctrl.splitBranchToNewSheet(ctrl.selectedNodeId!);
            if (newSheetId != null) {
              AetherToastManager.of(context).show(
                '已将当前分支拆分为独立子图（Ctrl+Z 可撤销）',
                tone: AetherFeedbackTone.success,
              );
              _maybePromptDeferredFeature(DeferredFeatureKind.multiSheetTabs);
            }
          },
        ),
      ],
      AetherCommandItem(
        _showLeftSidebar ? '收起左侧全局导航栏' : '展开左侧全局导航栏（大纲 / AI 监视 / 资料）',
        group: '快捷操作',
        keywords: 'sidebar outline monitor materials 左侧 导航栏 大纲 监视 资料',
        icon: AetherIcons.dockToLeft,
        shortcut: 'Ctrl+\\',
        onPressed: () => _setLeftSidebarVisible(!_showLeftSidebar),
      ),
      AetherCommandItem(
        _showFloatingTodoSidebar ? '收起左侧项目待办悬浮侧栏' : '展开左侧项目待办悬浮侧栏',
        group: '快捷操作',
        subtitle: '集中查看并勾选当前项目全部任务与微型清单项',
        keywords: 'todo task list floating 待办 任务 清单 悬浮 侧栏',
        icon: AetherIcons.taskAlt,
        shortcut: 'Ctrl+Shift+T',
        onPressed: () => _setFloatingTodoVisible(!_showFloatingTodoSidebar),
      ),
      AetherCommandItem(
        '打开上手示例导图',
        group: '快捷操作',
        subtitle: '在示例导图上按导览与清单完成 5 项核心编辑练习',
        keywords: 'tutorial walkthrough tour spotlight checklist 示例 教学 导览 清单',
        icon: AetherIcons.lightbulb,
        onPressed: () =>
            unawaited(_startInteractiveTutorial(startWithTour: true)),
      ),
      AetherCommandItem(
        '重置上手示例导图',
        group: '快捷操作',
        subtitle: '将示例项目恢复到初始状态并重新开始练习',
        keywords: 'reset tutorial practice 重置 示例 导图 重新 练习',
        icon: AetherIcons.restartAlt,
        onPressed: () => unawaited(
          _startInteractiveTutorial(
            resetProject: true,
            startWithTour: false,
            resetProgress: true,
          ),
        ),
      ),
      AetherCommandItem(
        '显示 / 隐藏上手清单',
        group: '快捷操作',
        subtitle: '切换画布右下角的上手任务清单',
        keywords: 'checklist onboarding progress 清单 进度 新手',
        icon: AetherIcons.taskAlt,
        onPressed: () => _onboardingController.setChecklistVisible(
          !_onboardingController.checklistVisible,
        ),
      ),
      AetherCommandItem(
        '新手引导与本地 Harness 接入',
        group: '快捷操作',
        subtitle: '30 秒上手画布操作、AI 预设配置与一键复制本地 Agent 自接入提示词',
        keywords: 'onboarding guide tutorial harness mcp prompt 新手 引导 教程 接入 提示词',
        icon: AetherIcons.help,
        onPressed: _openOnboarding,
      ),
      AetherCommandItem(
        '快捷键速查表',
        group: '快捷操作',
        keywords: 'shortcut hotkey keymap help 快捷键 速查 帮助',
        icon: AetherIcons.keyboard,
        shortcut: 'Ctrl+Shift+/',
        onPressed: _openShortcutsCheatsheet,
      ),
      AetherCommandItem(
        '打开左侧「AI 监视」面板',
        group: 'AI 助手',
        subtitle: '集中查看当前项目全部外部 AI Harness 会话状态与 TodoList',
        keywords: 'ai monitor harness watch 监视 外部 会话',
        icon: AetherIcons.monitorHeart,
        onPressed: () => _setLeftSidebarVisible(true, tabIndex: 1),
      ),
      AetherCommandItem(
        '打开左侧「资料库」面板',
        group: '快捷操作',
        subtitle: '集中检索、直开与定位全项目挂载的本地文件与在线链接',
        keywords: 'materials files attachments 资料 附件 文件',
        icon: AetherIcons.folderOpen,
        onPressed: () => _setLeftSidebarVisible(true, tabIndex: 2),
      ),
      AetherCommandItem(
        '全选当前可见节点',
        group: '快捷操作',
        keywords: 'select all 全选 节点',
        icon: AetherIcons.selectAll,
        shortcut: 'Ctrl+A',
        onPressed: ctrl.selectAllVisibleNodes,
      ),
      AetherCommandItem(
        '从模板插入节点...',
        group: '节点内容',
        subtitle: '选择单节点形态（清单 / 代码 / 书签 / 指标 / 标注）或常用子树结构模板',
        keywords: 'template insert checklist code link metric callout 模板 插入 清单 代码 书签 指标 决策',
        icon: AetherIcons.dashboardCustomize,
        shortcut: 'Ctrl+Shift+N',
        onPressed: () => unawaited(
          _handleInsertFromTemplate(
            targetParentId: ctrl.selectedNodeId,
            floatingRelativeToRoot: ctrl.selectedNodeId == null
                ? _viewportController.viewportCenterRelativeToRoot()
                : null,
          ),
        ),
      ),
      if (ctrl.selectedNodeId != null)
        AetherCommandItem(
          '转换当前节点类型...',
          group: '节点内容',
          subtitle: '无损切换为清单 / 代码 / 书签 / 指标 / 标注 / 文件 / 图片或普通主题',
          keywords: 'convert kind transform 转换 类型 格式',
          icon: AetherIcons.swapHoriz,
          onPressed: () => unawaited(_handleConvertNodeKind(ctrl.selectedNodeId!)),
        ),
      AetherCommandItem(
        '插入图片节点',
        group: '节点内容',
        subtitle: '从本地选取图片作为独立节点插入当前选中节点或画布',
        keywords: 'image photo picture 图片 插入 媒体',
        icon: AetherIcons.image,
        onPressed: () => unawaited(
          _handleInsertImageNode(
            targetParentId: ctrl.selectedNodeId,
            floatingRelativeToRoot: ctrl.selectedNodeId == null
                ? _viewportController.viewportCenterRelativeToRoot()
                : null,
          ),
        ),
      ),
      AetherCommandItem(
        '插入文件节点（卡片 / 内容预览）',
        group: '节点内容',
        subtitle: '选取 PDF、PPTX、文档或代码文件，自选文件卡片或内容直览形态',
        keywords: 'file pdf ppt pptx doc attachment 文件 预览 节点',
        icon: AetherIcons.attachFile,
        onPressed: () => unawaited(
          _handleInsertFileNode(
            targetParentId: ctrl.selectedNodeId,
            floatingRelativeToRoot: ctrl.selectedNodeId == null
                ? _viewportController.viewportCenterRelativeToRoot()
                : null,
          ),
        ),
      ),
      if (ctrl.selectedNode?.supportsContentCollapse == true)
        AetherCommandItem(
          ctrl.selectedNode!.isContentCollapsed ? '展开当前节点内容' : '收起收纳当前节点内容',
          group: '节点内容',
          keywords: 'collapse expand fold 收起 展开 收纳',
          icon: ctrl.selectedNode!.isContentCollapsed
              ? AetherIcons.expandMore
              : AetherIcons.expandLess,
          shortcut: 'Alt+E',
          onPressed: () =>
              ctrl.toggleNodeContentCollapsed(ctrl.selectedNodeId!),
        ),
      AetherCommandItem(
        '打开项目主页',
        group: '快捷操作',
        subtitle: '浏览全部项目预览卡片、星标收藏、导入文件与回收站',
        keywords: 'home workspace projects hub 主页 项目 管理 全部 回收站 收藏',
        icon: AetherIcons.home,
        shortcut: 'Ctrl+H',
        onPressed: () => _setHomePageVisible(true),
      ),
      AetherCommandItem(
        '新建项目',
        group: '快捷操作',
        keywords: 'new project 新建 项目',
        icon: AetherIcons.createNewFolder,
        onPressed: _promptCreateProject,
      ),
    ]);
    _cachedCommandModel = model;
    return model;
  }
}
