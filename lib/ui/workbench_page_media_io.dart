part of 'workbench_page.dart';

extension _WorkbenchMediaIoExt on _WorkbenchPageState {
  Future<void> _exportProjectFromHome(String projectId) async {
    if (widget.controller.activeProject?.id != projectId) {
      await widget.controller.switchProject(projectId);
    }
    if (!mounted) return;
    await _openImportExportHub();
  }

  Future<void> _openImportExportHub() async {
    final project = widget.controller.activeProject;
    if (project == null || _hasModalAbove) return;
    final action = await showImportExportDialog(
      context,
      projectName: project.name,
    );
    if (!mounted || action == null) return;
    await _runImportExportAction(action);
  }

  Future<void> _runImportExportAction(ImportExportAction action) async {
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    if (project == null) return;

    switch (action) {
      case ImportExportAction.openProjectHistory:
        if (ctrl.isViewingSharedProject) {
          AetherToastManager.of(context).show('请先退出分享预览');
          return;
        }
        await showProjectHistoryDialog(context, controller: ctrl);
      case ImportExportAction.exportWorkspaceBackup:
      case ImportExportAction.restoreWorkspaceBackup:
        await _workspaceBackup(action);
      case ImportExportAction.exportPng:
        final bytes = await _viewportController.captureScenePngBytes(
          pixelRatio: 2.0,
        );
        if (!mounted) return;
        if (bytes == null || bytes.isEmpty) {
          AetherToastManager.of(context)
              .show('未能渲染高清导图图像', tone: AetherFeedbackTone.danger);
          return;
        }
        final saved = await ExportFileService.instance.saveBinaryFile(
          suggestedFileName: '${project.name}.png',
          bytes: bytes,
          filterLabel: 'PNG 高清图片',
          extension: 'png',
        );
        if (!mounted || saved == null) return;
        AetherToastManager.of(context)
            .show('已导出高清 PNG：$saved', tone: AetherFeedbackTone.success);
      case ImportExportAction.copyPng:
        final bytes = await _viewportController.captureScenePngBytes(
          pixelRatio: 2.0,
        );
        if (!mounted) return;
        if (bytes == null || bytes.isEmpty) {
          AetherToastManager.of(context)
              .show('未能渲染高清导图图像', tone: AetherFeedbackTone.danger);
          return;
        }
        final copied = await ExportFileService.instance.copyPngToClipboard(
          bytes,
        );
        if (!mounted) return;
        AetherToastManager.of(context).show(
          copied ? '已复制高清导图到剪贴板，可直接粘贴发送' : '当前平台暂不支持直接复制图片到剪贴板',
          tone: copied
              ? AetherFeedbackTone.success
              : AetherFeedbackTone.warning,
        );
      case ImportExportAction.exportSvg:
        await _exportProjectSvg(project);
      case ImportExportAction.exportPdf:
        await _exportProjectPdf(project);
      case ImportExportAction.exportMarkdown:
        final md = MindMapIoCodec.exportProjectToMarkdown(project);
        final saved = await ExportFileService.instance.saveTextFile(
          suggestedFileName: '${project.name}.md',
          content: md,
          filterLabel: 'Markdown 文档',
          extension: 'md',
        );
        if (!mounted) return;
        if (saved != null) {
          AetherToastManager.of(context)
              .show('已导出 Markdown：$saved', tone: AetherFeedbackTone.success);
        } else if (!ExportFileService.instance.supportsLocalDialogs) {
          await Clipboard.setData(ClipboardData(text: md));
          if (!mounted) return;
          AetherToastManager.of(context)
              .show('已复制导出 Markdown 到剪贴板', tone: AetherFeedbackTone.success);
        }
      case ImportExportAction.exportXmind:
        final xmindBytes = MindMapIoCodec.exportProjectToXmind(project);
        final saved = await ExportFileService.instance.saveBinaryFile(
          suggestedFileName: '${project.name}.xmind',
          bytes: xmindBytes,
          filterLabel: '通用导图包',
          extension: 'xmind',
        );
        if (!mounted || saved == null) return;
        AetherToastManager.of(context).show(
          '已导出 .xmind 导图包（${project.resolvedSheets.length} 张画布）：$saved',
          tone: AetherFeedbackTone.success,
        );
      case ImportExportAction.exportJson:
        final jsonText = MindMapIoCodec.exportProjectToJson(project);
        final saved = await ExportFileService.instance.saveTextFile(
          suggestedFileName: '${project.name}.json',
          content: jsonText,
          filterLabel: 'ExMind JSON 备份',
          extension: 'json',
        );
        if (!mounted) return;
        if (saved != null) {
          AetherToastManager.of(context)
              .show('已导出 JSON 备份：$saved', tone: AetherFeedbackTone.success);
        } else if (!ExportFileService.instance.supportsLocalDialogs) {
          await Clipboard.setData(ClipboardData(text: jsonText));
          if (!mounted) return;
          AetherToastManager.of(context)
              .show('已复制导出 JSON 到剪贴板', tone: AetherFeedbackTone.success);
        }
      case ImportExportAction.importFile:
        final picked = await ExportFileService.instance.pickImportFile();
        if (!mounted || picked == null) return;
        try {
          final lower = picked.name.toLowerCase();
          final baseName = picked.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
          final MindMapProject imported;
          if (lower.endsWith('.xmind')) {
            imported = MindMapIoCodec.importProjectFromXmindBytes(
              picked.bytes,
              fallbackName: baseName,
            );
          } else if (lower.endsWith('.json')) {
            imported = MindMapIoCodec.importProjectFromJson(
              utf8.decode(picked.bytes, allowMalformed: true),
              fallbackName: baseName,
            );
          } else {
            imported = MindMapIoCodec.importProjectFromMarkdown(
              utf8.decode(picked.bytes, allowMalformed: true),
              fallbackTitle: baseName,
            );
          }
          await ctrl.importProject(imported);
          if (!mounted) return;
          final sheetCount = imported.resolvedSheets.length;
          final sheetHint = sheetCount > 1 ? '，$sheetCount 张画布' : '';
          AetherToastManager.of(context).show(
            '已导入导图「${imported.name}」（共 ${imported.nodes.length} 个主题$sheetHint）',
            tone: AetherFeedbackTone.success,
          );
        } catch (e) {
          if (!mounted) return;
          AetherToastManager.of(context)
              .show('导入失败：$e', tone: AetherFeedbackTone.danger);
        }
    }
  }

  Future<void> _exportProjectSvg(MindMapProject project) async {
    final sheets = project.resolvedSheets;
    var exportAll = false;
    if (sheets.length > 1) {
      final choice = await showAetherDialog<bool>(
        context: context,
        width: 420,
        adaptToBottomSheet: true,
        header: const Text('导出矢量 SVG'),
        builder: (ctx) => AetherCard(
          variant: AetherCardVariant.outlined,
          padding: const EdgeInsets.all(4),
          magneticHover: false,
          elevateOnHover: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AetherListItem(
                key: const ValueKey('svg_scope_active'),
                title: '仅导出当前画布',
                subtitle: '生成单张矢量 SVG 文件，适合嵌入文档或演示稿',
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              const AetherDivider(insetStart: 12, insetEnd: 12),
              AetherListItem(
                key: const ValueKey('svg_scope_all'),
                title: '导出全部 ${sheets.length} 张画布',
                subtitle: '按画布顺序垂直拼合为单张完整矢量 SVG',
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ),
        footer: Builder(
          builder: (ctx) => Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              AetherButton(
                label: '取消',
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        ),
      );
      if (!mounted || choice == null) return;
      exportAll = choice;
    }

    final scheme = Theme.of(context).colorScheme;
    final svg = MindMapSvgExporter.exportProjectToSvg(
      project,
      options: SvgExportOptions(
        darkMode: scheme.brightness == Brightness.dark,
        rootPrimary: scheme.primary,
        exportAllSheets: exportAll,
      ),
    );
    final saved = await ExportFileService.instance.saveTextFile(
      suggestedFileName: '${project.name}.svg',
      content: svg,
      filterLabel: 'SVG 矢量图片',
      extension: 'svg',
    );
    if (!mounted) return;
    if (saved != null) {
      AetherToastManager.of(context)
          .show('已导出矢量 SVG：$saved', tone: AetherFeedbackTone.success);
    } else if (!ExportFileService.instance.supportsLocalDialogs) {
      await Clipboard.setData(ClipboardData(text: svg));
      if (!mounted) return;
      AetherToastManager.of(context)
          .show('已复制导出 SVG 代码到剪贴板', tone: AetherFeedbackTone.success);
    }
  }

  Future<Uint8List?> _loadBundledFontBytes(String assetPath) async {
    try {
      final data = await rootBundle.load(assetPath);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (_) {
      return null;
    }
  }

  Future<void> _exportProjectPdf(MindMapProject project) async {
    final sheets = project.resolvedSheets;
    var paginationMode = PdfPaginationMode.fitToPage;
    var orientation = PdfPageOrientation.auto;
    var exportAll = sheets.length > 1;

    final confirmed = await showAetherDialog<bool>(
      context: context,
      width: 440,
      adaptToBottomSheet: true,
      header: const Text('导出矢量 PDF'),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AetherCard(
                variant: AetherCardVariant.outlined,
                padding: const EdgeInsets.all(4),
                magneticHover: false,
                elevateOnHover: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AetherListItem(
                      key: const ValueKey('pdf_mode_fit'),
                      title: '单页自适应（每画布一页）',
                      subtitle: '自动缩放整张导图适配单页，适合屏幕阅读与归档',
                      trailing: paginationMode == PdfPaginationMode.fitToPage
                          ? const AetherIcon(AetherIcons.check, size: 16)
                          : null,
                      onPressed: () => setDialogState(
                        () => paginationMode = PdfPaginationMode.fitToPage,
                      ),
                    ),
                    const AetherDivider(insetStart: 12, insetEnd: 12),
                    AetherListItem(
                      key: const ValueKey('pdf_mode_tiled'),
                      title: '多页平铺打印（大图分块）',
                      subtitle: '将超宽导图按清晰比例切分多页，附页码与裁切参考线',
                      trailing: paginationMode == PdfPaginationMode.tiled
                          ? const AetherIcon(AetherIcons.check, size: 16)
                          : null,
                      onPressed: () => setDialogState(
                        () => paginationMode = PdfPaginationMode.tiled,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AetherCard(
                variant: AetherCardVariant.outlined,
                padding: const EdgeInsets.all(4),
                magneticHover: false,
                elevateOnHover: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AetherListItem(
                      title: '页面方向',
                      subtitle: switch (orientation) {
                        PdfPageOrientation.auto => '自动匹配画布宽高比',
                        PdfPageOrientation.landscape => '固定横向（Landscape）',
                        PdfPageOrientation.portrait => '固定纵向（Portrait）',
                      },
                      onPressed: () => setDialogState(() {
                        orientation = switch (orientation) {
                          PdfPageOrientation.auto =>
                            PdfPageOrientation.landscape,
                          PdfPageOrientation.landscape =>
                            PdfPageOrientation.portrait,
                          PdfPageOrientation.portrait =>
                            PdfPageOrientation.auto,
                        };
                      }),
                    ),
                    if (sheets.length > 1) ...[
                      const AetherDivider(insetStart: 12, insetEnd: 12),
                      AetherListItem(
                        title: '画布范围',
                        subtitle: exportAll
                            ? '全部 ${sheets.length} 张画布'
                            : '仅当前画布',
                        onPressed: () =>
                            setDialogState(() => exportAll = !exportAll),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      footer: Builder(
        builder: (ctx) => Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
            AetherButton(
              key: const ValueKey('pdf_export_confirm'),
              label: '导出 PDF',
              variant: AetherButtonVariant.filled,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true) return;

    final scheme = Theme.of(context).colorScheme;
    final regularFontBytes = await _loadBundledFontBytes(
      'assets/fonts/MiSans-Regular.subset.ttf',
    );
    final semiboldFontBytes = await _loadBundledFontBytes(
      'assets/fonts/MiSans-Semibold.subset.ttf',
    );
    if (!mounted) return;

    final result = MindMapPdfExporter.exportProjectToPdf(
      project,
      options: PdfExportOptions(
        pageFormat: PdfPageFormat.a4,
        orientation: orientation,
        paginationMode: paginationMode,
        exportAllSheets: exportAll,
        darkMode: scheme.brightness == Brightness.dark,
        rootPrimary: scheme.primary,
        regularFontBytes: regularFontBytes,
        semiboldFontBytes: semiboldFontBytes,
      ),
    );

    final saved = await ExportFileService.instance.saveBinaryFile(
      suggestedFileName: '${project.name}.pdf',
      bytes: result.bytes,
      filterLabel: 'PDF 矢量文档',
      extension: 'pdf',
    );
    if (!mounted || saved == null) return;
    AetherToastManager.of(context).show(
      '已导出矢量 PDF（共 ${result.pageCount} 页）：$saved',
      tone: AetherFeedbackTone.success,
    );
  }

  Future<void> _workspaceBackup(ImportExportAction action) async {
    final files = ExportFileService.instance;
    final ctrl = widget.controller;
    try {
      if (!files.supportsLocalDialogs) {
        AetherToastManager.of(context).show('请使用 Windows 或 Android 客户端备份和恢复整库');
        return;
      }
      if (ctrl.isViewingSharedProject) throw StateError('请先退出分享预览');
      if (action == ImportExportAction.exportWorkspaceBackup) {
        final bytes = await WorkspaceBackupService.exportWorkspaceBackupBytes(
          controller: ctrl,
        );
        if (!mounted) return;
        final saved = await files.saveBinaryFile(
          suggestedFileName:
              'ExMind-${DateTime.now().millisecondsSinceEpoch}.zip',
          bytes: bytes,
          filterLabel: '整库备份',
          extension: 'zip',
        );
        if (mounted && saved != null) {
          AetherToastManager.of(context).show('已导出整库备份 $saved');
        }
        return;
      }
      final picked = await files.pickBackupZipFile();
      if (!mounted || picked == null) return;
      final preview = WorkspaceBackupService.inspectBackupZip(picked.bytes);
      final date =
          preview.exportedAt?.toLocal().toString().substring(0, 16) ?? '未知';
      final mode = await showAetherDialog<WorkspaceRestoreMode>(
        context: context,
        width: 480,
        adaptToBottomSheet: true,
        header: const Text('恢复整库备份'),
        builder: (ctx) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('导出时间  $date'),
              Text('${preview.projectCount} 个项目 · ${preview.chatCount} 条节点对话'),
              const SizedBox(height: 8),
              for (final name in preview.projectNames.take(5))
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (preview.projectCount > 5)
                Text('另有 ${preview.projectCount - 5} 个项目'),
              const SizedBox(height: 16),
              AetherListItem(
                title: '合并导入（推荐，不覆盖现有）',
                subtitle: '同 ID 项目另存为副本',
                onPressed: () =>
                    Navigator.of(ctx).pop(WorkspaceRestoreMode.merge),
              ),
              AetherListItem(
                title: '覆盖同 ID 项目（自动留底）',
                subtitle: '留底只含项目内容，同名节点对话将被替换',
                onPressed: () =>
                    Navigator.of(ctx)
                        .pop(WorkspaceRestoreMode.overwriteMatching),
              ),
            ],
          ),
        ),
        footer: Builder(
          builder: (ctx) => AetherButton(
            label: '取消',
            variant: AetherButtonVariant.text,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ),
      );
      if (!mounted || mode == null) return;
      final result = await WorkspaceBackupService.restoreWorkspaceBackup(
        controller: ctrl,
        bytes: picked.bytes,
        mode: mode,
      );
      if (!mounted) return;
      AetherToastManager.of(context).show(
        '新增 ${result.importedProjects} 个项目，覆盖 ${result.overwrittenProjects} 个，'
        '恢复 ${result.importedChats} 条对话，跳过 ${result.skippedEntries} 项',
      );
    } catch (error) {
      if (!mounted) return;
      AetherToastManager.of(context)
          .show('整库操作失败，$error', tone: AetherFeedbackTone.danger);
    }
  }

  void _openMediaLightbox(String nodeId) {
    if (_hasModalAbove) return;
    if (widget.controller.isEditing) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _updateWorkbenchState(() {
      _lightboxNodeId = nodeId;
      _returnToDeliverablesAfterSettings = false;
      _activeCenterOverlay = _CenterOverlayKind.mediaLightbox;
      _renderedCenterOverlay = _CenterOverlayKind.mediaLightbox;
    });
    if (_reduceMotion) {
      _centerOverlayAnim.value = 1.0;
    } else {
      _centerOverlayAnim.forward();
    }
    _scheduleHitRegionsReport();
  }

  Future<void> _attachThumbnailInBackground(
    String nodeId, {
    required String localPath,
    required String fileName,
    String? mimeType,
  }) async {
    final thumb = await ThumbnailService.instance.generateThumbnailForLocalPath(
      localPath,
      fileName: fileName,
      mimeType: mimeType,
    );
    if (!mounted || thumb == null) return;
    final node = widget.controller.activeProject?.nodes[nodeId];
    if (node == null) return;
    final currentPayload = node.payload ?? NodePayload();
    if (currentPayload.thumbnailSourceKey == thumb.sourceKey &&
        currentPayload.hasThumbnail) {
      return;
    }
    widget.controller.updateNodePayload(
      nodeId,
      currentPayload.copyWith(
        thumbnailBase64: thumb.base64Data,
        thumbnailMime: thumb.mimeType,
        thumbnailWidth: thumb.width,
        thumbnailHeight: thumb.height,
        thumbnailSourceKey: thumb.sourceKey,
        previewAspectRatio:
            currentPayload.previewAspectRatio ??
            (thumb.height > 0 ? thumb.width / thumb.height : null),
      ),
      recordUndo: false,
    );
  }

  Future<void> _handleInsertImageNode({
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) async {
    final ctrl = widget.controller;
    if (ctrl.activeProject == null) return;
    final picked = await MediaPreviewService.instance.pickImageFiles();
    if (!mounted || picked.isEmpty) return;

    for (var i = 0; i < picked.length; i++) {
      final item = picked[i];
      final pos = floatingRelativeToRoot == null
          ? null
          : floatingRelativeToRoot + Offset(0, i * 180.0);
      final createdId = ctrl.addRichNode(
        parentId: targetParentId,
        floatingRelativeToRoot: pos,
        kind: NodeKind.image,
        title: item.name,
        payload: NodePayload(
          imageLocalPath: item.localPath,
          imageManagedPath: item.managedPath,
          imageWebUrl: item.webUrl,
          imageNaturalWidth: item.naturalWidth ?? item.thumbnailWidth,
          imageNaturalHeight: item.naturalHeight ?? item.thumbnailHeight,
          displayWidth: 248.0,
          thumbnailBase64: item.thumbnailBase64,
          thumbnailMime: item.thumbnailMime,
          thumbnailWidth: item.thumbnailWidth,
          thumbnailHeight: item.thumbnailHeight,
          thumbnailSourceKey: item.thumbnailSourceKey,
        ),
      );
      if (createdId != null &&
          item.thumbnailBase64 == null &&
          item.localPath != null &&
          item.localPath!.trim().isNotEmpty) {
        unawaited(
          _attachThumbnailInBackground(
            createdId,
            localPath: item.localPath!,
            fileName: item.name,
            mimeType: inferMimeFromName(item.name),
          ),
        );
      }
    }
    AetherToastManager.of(context).show(
      picked.length > 1 ? '已插入 ${picked.length} 个图片节点' : '已插入图片节点',
      tone: AetherFeedbackTone.success,
    );
  }

  Future<FileNodeDisplayMode?> _promptFileNodeDisplayMode(
    String fileName,
  ) async {
    final badge = describeFileType(fileName);
    return showAetherDialog<FileNodeDisplayMode>(
      context: context,
      width: 440,
      adaptToBottomSheet: true,
      header: const Text('选择文件节点呈现方式'),
      builder: (dialogCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Text(
            '文件：$fileName（${badge.shortLabel}）\n插入后仍可随时按 Alt+P 或点击节点按钮切换形态。',
            style: const TextStyle(fontSize: 13, height: 1.45),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
              AetherButton(
                label: '取消',
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: () => Navigator.of(dialogCtx).pop(),
              ),
              AetherButton(
                label: '文件类型与文件名',
                variant: AetherButtonVariant.outlined,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: () =>
                    Navigator.of(dialogCtx).pop(FileNodeDisplayMode.badgeCard),
              ),
              AetherButton(
                label: '直接显示内容预览',
                variant: AetherButtonVariant.filled,
                size: AetherControlSize.small,
                onPressed: () =>
                    Navigator.of(dialogCtx)
                        .pop(FileNodeDisplayMode.inlinePreview),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _handleInsertFileNode({
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) async {
    final ctrl = widget.controller;
    if (ctrl.activeProject == null) return;
    final picked = await AttachmentService.instance.pickLocalFiles();
    if (!mounted || picked.isEmpty) return;

    final chosenMode = await _promptFileNodeDisplayMode(picked.first.name);
    if (!mounted || chosenMode == null) return;

    for (var i = 0; i < picked.length; i++) {
      final item = picked[i];
      final stat = item.path.trim().isNotEmpty
          ? await MediaPreviewService.instance.statLocalFile(item.path)
          : const LocalFileStatInfo(exists: false);
      final badge = describeFileType(item.name, item.mimeType);
      final pos = floatingRelativeToRoot == null
          ? null
          : floatingRelativeToRoot + Offset(0, i * 160.0);
      final thumbAspect =
          (item.thumbnailWidth != null &&
              item.thumbnailHeight != null &&
              item.thumbnailHeight! > 0)
          ? (item.thumbnailWidth! / item.thumbnailHeight!).clamp(0.45, 2.4)
          : null;
      final refId = 'file_${DateTime.now().microsecondsSinceEpoch}_$i';
      if (item.webMemoryKey != null && item.webMemoryKey!.isNotEmpty) {
        ctrl.registerWebFileMemoryKey(refId, item.webMemoryKey!);
      }
      final createdId = ctrl.addRichNode(
        parentId: targetParentId,
        floatingRelativeToRoot: pos,
        kind: NodeKind.file,
        title: item.name,
        payload: NodePayload(
          fileRef: AttachmentRef(
            id: refId,
            name: item.name,
            localPath: item.path.trim().isEmpty ? null : item.path,
            mimeType: item.mimeType,
          ),
          fileDisplayMode: chosenMode,
          fileSizeBytes: item.sizeBytes ?? stat.sizeBytes,
          previewAspectRatio: thumbAspect ?? badge.defaultAspectRatio,
          displayWidth: chosenMode == FileNodeDisplayMode.inlinePreview
              ? 280.0
              : null,
          thumbnailBase64: item.thumbnailBase64,
          thumbnailMime: item.thumbnailMime,
          thumbnailWidth: item.thumbnailWidth,
          thumbnailHeight: item.thumbnailHeight,
          thumbnailSourceKey: item.thumbnailSourceKey,
        ),
      );
      if (createdId != null &&
          item.thumbnailBase64 == null &&
          item.path.trim().isNotEmpty &&
          badge.supportsInlinePreview) {
        unawaited(
          _attachThumbnailInBackground(
            createdId,
            localPath: item.path,
            fileName: item.name,
            mimeType: item.mimeType,
          ),
        );
      }
    }
    if (!mounted) return;
    AetherToastManager.of(context).show(
      chosenMode == FileNodeDisplayMode.inlinePreview
          ? '已插入文件预览节点'
          : '已插入文件卡片节点',
      tone: AetherFeedbackTone.success,
    );
  }

  static const Set<String> _droppedImageExts = <String>{
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
  };

  Future<void> _handleExternalFilesDropped(
    List<String> filePaths, {
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) async {
    final ctrl = widget.controller;
    if (ctrl.activeProject == null || filePaths.isEmpty) return;

    var imgCount = 0;
    var fileCount = 0;
    for (var i = 0; i < filePaths.length; i++) {
      final path = filePaths[i].trim();
      if (path.isEmpty) continue;
      final normalized = path.replaceAll('\\', '/');
      final name = normalized.contains('/')
          ? normalized.substring(normalized.lastIndexOf('/') + 1)
          : normalized;
      if (name.isEmpty) continue;
      final dotIdx = name.lastIndexOf('.');
      final ext = dotIdx >= 0 ? name.substring(dotIdx + 1).toLowerCase() : '';
      final pos = floatingRelativeToRoot == null
          ? null
          : floatingRelativeToRoot + Offset(0, i * 165.0);

      if (_droppedImageExts.contains(ext)) {
        final dims = await MediaPreviewService.instance
            .probeImageFileDimensions(path);
        if (!mounted) return;
        final createdId = ctrl.addRichNode(
          parentId: targetParentId,
          floatingRelativeToRoot: pos,
          kind: NodeKind.image,
          title: name,
          payload: NodePayload(
            imageLocalPath: path,
            imageNaturalWidth: dims?.width,
            imageNaturalHeight: dims?.height,
            displayWidth: 260.0,
          ),
        );
        if (createdId != null) {
          unawaited(
            _attachThumbnailInBackground(
              createdId,
              localPath: path,
              fileName: name,
              mimeType: inferMimeFromName(name),
            ),
          );
        }
        imgCount++;
      } else {
        final stat = await MediaPreviewService.instance.statLocalFile(path);
        if (!mounted) return;
        final badge = describeFileType(name);
        final createdId = ctrl.addRichNode(
          parentId: targetParentId,
          floatingRelativeToRoot: pos,
          kind: NodeKind.file,
          title: name,
          payload: NodePayload(
            fileRef: AttachmentRef(
              id: 'drop_${DateTime.now().microsecondsSinceEpoch}_$i',
              name: name,
              localPath: path,
            ),
            fileDisplayMode: FileNodeDisplayMode.badgeCard,
            fileSizeBytes: stat.sizeBytes,
            previewAspectRatio: badge.defaultAspectRatio,
          ),
        );
        if (createdId != null && badge.supportsInlinePreview) {
          unawaited(
            _attachThumbnailInBackground(
              createdId,
              localPath: path,
              fileName: name,
              mimeType: inferMimeFromName(name),
            ),
          );
        }
        fileCount++;
      }
    }

    final total = imgCount + fileCount;
    if (total == 0 || !mounted) return;
    final msg = imgCount > 0 && fileCount == 0
        ? (imgCount > 1 ? '已拖入 $imgCount 个图片节点' : '已拖入图片节点')
        : (fileCount > 0 && imgCount == 0
              ? (fileCount > 1
                    ? '已拖入 $fileCount 个文件节点（按 Alt+P 可切换内容预览）'
                    : '已拖入文件节点（按 Alt+P 可切换内容预览）')
              : '已拖入 $imgCount 张图片与 $fileCount 个文件');
    AetherToastManager.of(context).show(msg, tone: AetherFeedbackTone.success);
  }

  Future<void> _handleOpenFileNodeExternal(String nodeId) async {
    final node = widget.controller.activeProject?.nodes[nodeId];
    if (node == null) return;
    final AttachmentRef ref;
    if (node.kind == NodeKind.file && node.payload?.fileRef != null) {
      ref = node.payload!.fileRef!;
      final payload = node.payload!;
      final localPath = ref.localPath?.trim();
      final hasLocal =
          localPath != null &&
          localPath.isNotEmpty &&
          MediaPreviewService.instance.supportsLocalMedia &&
          localFileExistsSync(localPath);
      if (!hasLocal && payload.onlineViewable && payload.hasOnlineSource) {
        final directUrl = payload.effectiveOnlineViewUrl;
        final isRelayDirect =
            directUrl != null && directUrl.contains('/api/share/files/');
        Uint8List? bytes;
        if (!isRelayDirect &&
            (kIsWeb || directUrl == null || directUrl.isEmpty)) {
          bytes = await widget.controller.resolveOnlineFileBytesForNode(node);
        }
        final ok = await OnlineFileService.instance.openOnlineFileInBrowser(
          onlineUrl: (bytes != null && !isRelayDirect) ? null : directUrl,
          bytes: bytes,
          fileName: ref.name,
          mimeType: ref.mimeType,
        );
        if (!mounted) return;
        AetherToastManager.of(context).show(
          ok ? '已在浏览器中打开「${ref.name}」' : '无法打开在线文件，请稍后重试',
          tone: ok ? AetherFeedbackTone.info : AetherFeedbackTone.warning,
        );
        return;
      }
    } else if (node.kind == NodeKind.image) {
      ref = AttachmentRef(
        id: node.id,
        name: node.title,
        localPath: node.payload?.effectiveImageLocalPath,
        webFallbackUrl: node.payload?.imageWebUrl,
      );
    } else {
      return;
    }
    final res = await AttachmentService.instance.openAttachment(ref);
    if (!mounted) return;
    AetherToastManager.of(context).show(
      res.message ?? (res.ok ? '已打开文件' : '打开文件失败'),
      tone: res.ok ? AetherFeedbackTone.info : AetherFeedbackTone.warning,
    );
  }

  Future<void> _handleRelocateNodeMedia(String nodeId) async {
    final node = widget.controller.activeProject?.nodes[nodeId];
    if (node == null) return;
    if (node.kind == NodeKind.image) {
      final picked = await MediaPreviewService.instance.pickImageFiles();
      if (!mounted || picked.isEmpty) return;
      final item = picked.first;
      final p = node.payload ?? NodePayload();
      widget.controller.updateNodePayload(
        nodeId,
        p.copyWith(
          imageLocalPath: item.localPath ?? p.imageLocalPath,
          imageManagedPath: item.managedPath ?? p.imageManagedPath,
          imageWebUrl: item.webUrl ?? p.imageWebUrl,
          imageNaturalWidth:
              item.naturalWidth ?? item.thumbnailWidth ?? p.imageNaturalWidth,
          imageNaturalHeight:
              item.naturalHeight ??
              item.thumbnailHeight ??
              p.imageNaturalHeight,
          thumbnailBase64: item.thumbnailBase64,
          thumbnailMime: item.thumbnailMime,
          thumbnailWidth: item.thumbnailWidth,
          thumbnailHeight: item.thumbnailHeight,
          thumbnailSourceKey: item.thumbnailSourceKey,
        ),
        title: item.name,
      );
      if (item.thumbnailBase64 == null &&
          item.localPath != null &&
          item.localPath!.trim().isNotEmpty) {
        unawaited(
          _attachThumbnailInBackground(
            nodeId,
            localPath: item.localPath!,
            fileName: item.name,
            mimeType: inferMimeFromName(item.name),
          ),
        );
      }
      AetherToastManager.of(context)
          .show('已重新定位图片：${item.name}', tone: AetherFeedbackTone.success);
      return;
    }
    if (node.kind == NodeKind.file) {
      final picked = await AttachmentService.instance.pickLocalFiles();
      if (!mounted || picked.isEmpty) return;
      final item = picked.first;
      final stat = item.path.trim().isNotEmpty
          ? await MediaPreviewService.instance.statLocalFile(item.path)
          : const LocalFileStatInfo(exists: false);
      final badge = describeFileType(item.name, item.mimeType);
      final p = node.payload ?? NodePayload();
      final oldRef = p.fileRef;
      final resolvedRef =
          (oldRef ?? AttachmentRef(id: node.id, name: item.name)).copyWith(
            name: item.name,
            localPath: item.path.trim().isEmpty ? oldRef?.localPath : item.path,
            mimeType: item.mimeType,
          );
      if (item.webMemoryKey != null && item.webMemoryKey!.isNotEmpty) {
        widget.controller.registerWebFileMemoryKey(
          resolvedRef.id,
          item.webMemoryKey!,
        );
      }
      final thumbAspect =
          (item.thumbnailWidth != null &&
              item.thumbnailHeight != null &&
              item.thumbnailHeight! > 0)
          ? (item.thumbnailWidth! / item.thumbnailHeight!).clamp(0.45, 2.4)
          : null;
      widget.controller.updateNodePayload(
        nodeId,
        p.copyWith(
          fileRef: resolvedRef,
          fileSizeBytes: item.sizeBytes ?? stat.sizeBytes,
          previewAspectRatio: thumbAspect ?? p.previewAspectRatio,
          previewPage: 1,
          thumbnailBase64: item.thumbnailBase64,
          thumbnailMime: item.thumbnailMime,
          thumbnailWidth: item.thumbnailWidth,
          thumbnailHeight: item.thumbnailHeight,
          thumbnailSourceKey: item.thumbnailSourceKey,
        ),
        title: item.name,
      );
      if (item.thumbnailBase64 == null &&
          item.path.trim().isNotEmpty &&
          badge.supportsInlinePreview) {
        unawaited(
          _attachThumbnailInBackground(
            nodeId,
            localPath: item.path,
            fileName: item.name,
            mimeType: item.mimeType,
          ),
        );
      }
      if (!mounted) return;
      AetherToastManager.of(context)
          .show('已重新定位文件：${item.name}', tone: AetherFeedbackTone.success);
    }
  }

  Future<void> _handleInsertFromTemplate({
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) async {
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    if (project == null || _hasModalAbove) return;
    final fallbackAccent = Theme.of(context).colorScheme.primary;
    final accentColor = targetParentId != null
        ? NodePalette.resolveBranchColor(
            project,
            targetParentId,
            fallbackAccent,
          )
        : fallbackAccent;
    final tpl = await showNodeTemplatePickerDialog(
      context,
      customTemplates: ctrl.customTemplates,
      onDeleteCustomTemplate: ctrl.deleteCustomTemplate,
      accentColor: accentColor,
    );
    if (!mounted || tpl == null) return;
    if (tpl.requiresImagePicker) {
      await _handleInsertImageNode(
        targetParentId: targetParentId,
        floatingRelativeToRoot: floatingRelativeToRoot,
      );
      return;
    }
    if (tpl.requiresFilePicker) {
      await _handleInsertFileNode(
        targetParentId: targetParentId,
        floatingRelativeToRoot: floatingRelativeToRoot,
      );
      return;
    }
    final createdId = ctrl.insertNodeTemplate(
      tpl,
      parentId: targetParentId,
      floatingRelativeToRoot: floatingRelativeToRoot,
    );
    if (createdId != null && mounted) {
      AetherToastManager.of(context)
          .show('已从模板插入「${tpl.name}」', tone: AetherFeedbackTone.success);
    }
  }

  Future<void> _handleConvertNodeKind(String nodeId) async {
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    final node = project?.nodes[nodeId];
    if (project == null || node == null || _hasModalAbove) return;
    final accentColor = NodePalette.resolveBranchColor(
      project,
      node.id,
      Theme.of(context).colorScheme.primary,
    );
    final target = await showConvertNodeKindDialog(
      context,
      currentKind: node.kind,
      sourceNode: node,
      accentColor: accentColor,
    );
    if (!mounted || target == null) return;
    final ok = ctrl.convertNodeKind(nodeId, target);
    if (ok && mounted) {
      AetherToastManager.of(context).show(
        '已转换为${target.label}（Ctrl+Z 可撤销）',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Future<void> _handleSaveNodeAsTemplate(String nodeId) async {
    final ctrl = widget.controller;
    final node = ctrl.activeProject?.nodes[nodeId];
    if (node == null || _hasModalAbove) return;
    final name = await showExMindPromptDialog(
      context: context,
      title: '保存为我的模板',
      initialValue: extractPlainFirstLine(node.title),
      hintText: '模板名称',
      confirmLabel: '保存',
    );
    if (!mounted || name == null || name.trim().isEmpty) return;
    ctrl.saveNodeAsCustomTemplate(nodeId, name);
    AetherToastManager.of(context)
        .show('已保存自定义模板「${name.trim()}」', tone: AetherFeedbackTone.success);
  }

  Future<void> _handleEditRichNodeContent(String nodeId) async {
    final ctrl = widget.controller;
    final node = ctrl.activeProject?.nodes[nodeId];
    if (node == null || _hasModalAbove) return;
    final edited = await showRichNodeEditorDialog(context, node: node);
    if (!mounted || edited == null) return;
    ctrl.updateNodePayload(
      nodeId,
      edited.payload,
      title: edited.title,
      note: edited.note,
      recordUndo: true,
    );
  }

  Future<void> _handleOpenLinkNodeExternal(String nodeId) async {
    final node = widget.controller.activeProject?.nodes[nodeId];
    final url = node?.payload?.linkUrl?.trim() ?? '';
    if (url.isEmpty) {
      await _handleEditRichNodeContent(nodeId);
      return;
    }
    final res = await AttachmentService.instance.openAttachment(
      AttachmentRef(id: node!.id, name: node.title, webFallbackUrl: url),
    );
    if (!mounted) return;
    AetherToastManager.of(context).show(
      res.message ?? (res.ok ? '已在浏览器打开链接' : '打开链接失败'),
      tone: res.ok ? AetherFeedbackTone.info : AetherFeedbackTone.warning,
    );
  }
}
