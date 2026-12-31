part of 'mind_map_controller.dart';

/// 内置 AI 协作：多服务商配置、富多模态上下文构建、流式对话与取消、
/// 待审阅节点批次（接受/筛选保留/拒绝）、文档提炼与导图变更提案。
extension MindMapControllerAi on MindMapController {
  /// 更新 AI 接口配置并仅保存在本机偏好，不写入导图 JSON 文件。
  void updateAiConfig(AiConfig next) {
    _aiSecretDirtyInSession = true;
    _aiConfig = next.copyWith(
      baseUrl: next.baseUrl.trim(),
      apiKey: next.apiKey.trim(),
      model: next.model.trim(),
      temperature: next.temperature.clamp(0.0, 1.5),
    );
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 切换当前激活的服务商与模型。
  void selectAiModel(String providerId, String modelId) {
    final next = _aiConfig.selectModel(providerId, modelId);
    if (identical(next, _aiConfig)) return;
    _aiConfig = next;
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 更新思考/推理强度档位。
  void setAiReasoningEffort(AiReasoningEffort effort) {
    if (_aiConfig.reasoningEffort == effort) return;
    _aiConfig = _aiConfig.copyWith(reasoningEffort: effort);
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 更新 AI 生成/拆解节点写入画布前的确认模式。
  void setAiEditConfirmationMode(AiEditConfirmationMode mode) {
    if (_aiConfig.editConfirmationMode == mode) return;
    _aiConfig = _aiConfig.copyWith(editConfirmationMode: mode);
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 新增或更新某个 AI 服务商档案，可选立即设为激活项。
  void upsertAiProvider(
    AiProviderProfile profile, {
    bool activate = false,
  }) {
    final sanitized = profile.copyWith(
      id: profile.id.trim(),
      name: profile.name.trim(),
      baseUrl: profile.baseUrl.trim(),
      apiKey: profile.apiKey.trim(),
    );
    if (sanitized.id.isEmpty) return;
    _aiSecretDirtyInSession = true;
    _aiConfig = _aiConfig.upsertProvider(sanitized, activate: activate);
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 删除指定 AI 服务商档案；若删除的是当前激活项则自动切换到剩余首个服务商。
  void removeAiProvider(String providerId) {
    _aiSecretDirtyInSession = true;
    _aiConfig = _aiConfig.removeProvider(providerId);
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 为指定服务商拉取远端可用模型 ID 列表（`GET /models`）。
  Future<List<String>> fetchAvailableModelsForProvider(
    AiProviderProfile profile,
  ) async {
    final service = _aiService;
    if (service is! EnhancedAiService) {
      throw const AiServiceException('当前 AI 服务不支持自动拉取模型列表');
    }
    final tempConfig = AiConfig(
      baseUrl: profile.baseUrl.trim(),
      apiKey: profile.apiKey.trim(),
      model: profile.models.isNotEmpty ? profile.models.first.id : 'default',
    );
    return service.fetchAvailableModels(tempConfig);
  }

  /// 使用临时配置测试指定服务商与模型的连通性。
  Future<String> testProviderConnection(
    AiProviderProfile profile, {
    String? modelId,
  }) {
    final resolvedModel = (modelId ?? '').trim().isNotEmpty
        ? modelId!.trim()
        : (profile.models.isNotEmpty ? profile.models.first.id : '');
    final tempConfig = AiConfig(
      baseUrl: profile.baseUrl.trim(),
      apiKey: profile.apiKey.trim(),
      model: resolvedModel,
    );
    return _aiService.testConnection(tempConfig);
  }

  /// 测试当前 AI 配置连通性。
  Future<String> testAiConnection() => _aiService.testConnection(_aiConfig);

  /// 设置对话默认读取的上下文范围（当前节点 / 当前分支 / 整张导图）。
  void setAiContextScope(AiContextScope scope) {
    if (_aiContextScope == scope) return;
    _aiContextScope = scope;
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 设置是否在构建上下文时抓取网页书签节点的正文文本。
  void setAiFetchWebLinks(bool enabled) {
    if (_aiFetchWebLinks == enabled) return;
    _aiFetchWebLinks = enabled;
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 切换某个上下文来源芯片的排除状态（保留芯片可见但跳过内容注入）。
  void toggleAiSourceExcluded(String sourceId) {
    if (!_aiExcludedSourceIds.remove(sourceId)) {
      _aiExcludedSourceIds.add(sourceId);
    }
    _safeNotify();
  }

  /// 清空所有被排除的上下文来源。
  void clearAiExcludedSources() {
    if (_aiExcludedSourceIds.isEmpty) return;
    _aiExcludedSourceIds.clear();
    _safeNotify();
  }

  /// 将单个节点的富载荷与外部会话摘要追加到上下文缓冲区。
  void _appendRichNodePayload(
    StringBuffer buffer,
    MindNode node, {
    int maxCodeChars = 2400,
    int maxTodos = 10,
  }) {
    final payload = node.payload;
    if (payload != null) {
      switch (node.kind) {
        case NodeKind.code:
          final lang = payload.codeLanguage?.trim() ?? '';
          final rawCode = payload.codeContent ?? '';
          if (rawCode.trim().isNotEmpty) {
            final clipped = rawCode.length > maxCodeChars
                ? '${rawCode.substring(0, maxCodeChars)}\n...[代码已截断]'
                : rawCode;
            buffer.writeln(
              '代码片段${lang.isNotEmpty ? ' ($lang)' : ''}：\n```$lang\n$clipped\n```',
            );
          }
          break;
        case NodeKind.checklist:
          if (payload.checklistItems.isNotEmpty) {
            buffer.writeln('清单事项：');
            for (final item in payload.checklistItems) {
              buffer.writeln('- [${item.isDone ? 'x' : ' '}] ${item.text}');
            }
          }
          break;
        case NodeKind.metric:
          final parts = <String>[];
          if (payload.metricValue?.trim().isNotEmpty ?? false) {
            final unit = payload.metricUnit?.trim() ?? '';
            parts.add('当前值 ${payload.metricValue!.trim()}$unit');
          }
          if (payload.metricTarget?.trim().isNotEmpty ?? false) {
            final unit = payload.metricUnit?.trim() ?? '';
            parts.add('目标值 ${payload.metricTarget!.trim()}$unit');
          }
          if (payload.metricProgress != null) {
            final pct = (payload.metricProgress! * 100).round();
            parts.add('进度 $pct%');
          }
          if (parts.isNotEmpty) {
            buffer.writeln('关键指标：${parts.join('，')}');
          }
          break;
        case NodeKind.callout:
          final tone = payload.calloutTone?.trim();
          if (tone != null && tone.isNotEmpty) {
            buffer.writeln('标注类型：$tone');
          }
          break;
        case NodeKind.link:
          final linkParts = <String>[];
          if (payload.linkUrl?.trim().isNotEmpty ?? false) {
            linkParts.add(payload.linkUrl!.trim());
          }
          if (payload.linkDomain?.trim().isNotEmpty ?? false) {
            linkParts.add('域名：${payload.linkDomain!.trim()}');
          }
          if (payload.linkDescription?.trim().isNotEmpty ?? false) {
            linkParts.add('摘要：${payload.linkDescription!.trim()}');
          }
          if (linkParts.isNotEmpty) {
            buffer.writeln('网页书签：${linkParts.join(' | ')}');
          }
          break;
        case NodeKind.file:
          final fileRef = payload.fileRef;
          if (fileRef != null) {
            final info = <String>[
              fileRef.name,
              '展示模式：${payload.fileDisplayMode.name}',
              if (payload.pageCount != null) '共 ${payload.pageCount} 页',
              if (payload.fileSizeBytes != null)
                '大小 ${payload.fileSizeBytes} B',
            ];
            buffer.writeln('文件节点：${info.join('，')}');
          }
          break;
        case NodeKind.image:
          final imgName = extractPlainFirstLine(node.title);
          buffer.writeln(
            '图片节点：${imgName.isNotEmpty ? imgName : '未命名图片'}',
          );
          break;
        case NodeKind.topic:
          break;
      }
    }

    final harness = node.harness;
    if (harness != null) {
      final header = <String>[
        harness.harnessName,
        '状态：${harness.status}',
        if (harness.displaySessionLabel.isNotEmpty)
          '会话：${harness.displaySessionLabel}',
      ];
      buffer.writeln('关联会话：${header.join(' | ')}');
      if (harness.summary?.trim().isNotEmpty ?? false) {
        buffer.writeln('会话摘要：${harness.summary!.trim()}');
      }
      if (harness.todos.isNotEmpty) {
        buffer.writeln('会话待办：');
        for (final todo in harness.todos.take(maxTodos)) {
          final done = todo.isDone || todo.status == 'done';
          buffer.writeln('- [${done ? 'x' : ' '}] ${todo.title}');
        }
      }
    }
  }

  /// 组装某个节点的紧凑上下文，供 AI 拆解与同步调用使用。
  String buildNodeContextSummary(String nodeId) {
    final project = _activeProject;
    if (project == null) return '';
    final node = project.nodes[nodeId];
    if (node == null) return '';

    final path = <String>[];
    var cursor = node;
    var guard = 0;
    while (guard++ < 32) {
      path.insert(0, extractPlainFirstLine(cursor.title));
      final pid = cursor.parentId;
      if (pid == null) break;
      final parent = project.nodes[pid];
      if (parent == null) break;
      cursor = parent;
    }

    final buffer = StringBuffer()
      ..writeln('项目名称：${project.name}')
      ..writeln('节点路径：${path.join(' > ')}')
      ..writeln('当前节点：${node.title.trim()} [id:${node.id}]');

    if (node.isTask) {
      buffer.writeln('任务状态：${node.isDone ? '已完成' : '待完成'}');
    }
    if (node.isDeliverable) {
      buffer.writeln('核心交付物：★ 已标星');
    }
    if (node.dueDate != null && node.dueDate!.trim().isNotEmpty) {
      buffer.writeln('截止日期：${node.dueDate!.trim()}');
    }
    if (node.customProps.isNotEmpty) {
      final propPairs = node.customProps.entries
          .map((e) => '${e.key}=${e.value}')
          .join('；');
      buffer.writeln('自定义属性：$propPairs');
    }
    _appendRichNodePayload(buffer, node);
    if (node.hasNote) {
      final clipped = node.note.trim().length > 600
          ? '${node.note.trim().substring(0, 600)}...'
          : node.note.trim();
      buffer.writeln('节点备注：\n$clipped');
    }
    if (node.attachments.isNotEmpty) {
      final names = node.attachments.map((a) => a.name).take(6).join('、');
      buffer.writeln('已挂载附件：$names');
    }

    if (node.parentId != null) {
      final parent = project.nodes[node.parentId!];
      if (parent != null) {
        final siblings = parent.childrenIds
            .where((id) => id != node.id)
            .map((id) => project.nodes[id])
            .whereType<MindNode>()
            .map((n) => extractPlainFirstLine(n.title))
            .take(8)
            .toList();
        if (siblings.isNotEmpty) {
          buffer.writeln('同级节点：${siblings.join('、')}');
        }
      }
    }

    if (node.childrenIds.isNotEmpty) {
      final children = node.childrenIds
          .map((id) => project.nodes[id])
          .whereType<MindNode>()
          .map((n) => extractPlainFirstLine(n.title))
          .take(12)
          .toList();
      if (children.isNotEmpty) {
        buffer.writeln('已有子节点：${children.join('、')}');
      }
    }

    return buffer.toString().trim();
  }

  bool _isImageAttachmentRef(AttachmentRef att) {
    if (att.mimeType?.toLowerCase().startsWith('image/') ?? false) {
      return true;
    }
    final ext = normalizeFileExtension(att.name);
    return const <String>{'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'}
        .contains(ext);
  }

  int _nodeRichnessScore(MindNode node) {
    var score = 0;
    if (node.kind == NodeKind.file || node.kind == NodeKind.image) score += 5;
    if (node.attachments.isNotEmpty) score += 4;
    if (node.kind == NodeKind.code ||
        node.kind == NodeKind.checklist ||
        node.kind == NodeKind.metric ||
        node.kind == NodeKind.callout ||
        node.kind == NodeKind.link) {
      score += 3;
    }
    if (node.hasNote) score += 2;
    if (node.isDeliverable || node.customProps.isNotEmpty) score += 1;
    return score;
  }

  /// 异步构建富多模态 AI 上下文包（支持文件解析、图片视觉输入、网页链接读取、范围切换与排除过滤）。
  Future<AiContextBundle> buildAiContextBundle(
    String nodeId, {
    AiContextScope? scope,
    Set<String>? excludedSourceIds,
    bool? fetchWebLinks,
    Map<String, AiExtractedSource>? memoryUploadedSources,
    AiDocumentReaderService? documentReader,
  }) async {
    final project = _activeProject;
    final target = project?.nodes[nodeId];
    if (project == null || target == null) {
      return const AiContextBundle(textContext: '');
    }

    final effectiveScope = scope ?? _aiContextScope;
    final excluded = excludedSourceIds ?? _aiExcludedSourceIds;
    final shouldFetchWeb = fetchWebLinks ?? _aiFetchWebLinks;
    final reader = documentReader ?? AiDocumentReaderService.instance;
    final budget = _aiConfig.contextCharBudget.clamp(4000, 120000);
    final perFileBudget =
        math.min(12000, math.max(2000, (budget * 0.45).round()));

    final textBuf = StringBuffer(buildNodeContextSummary(nodeId));
    var includedNodeCount = 1;

    // 采集待读取来源的节点列表（当前分支模式最多采集 40 个节点并优先富内容节点）
    final sourceNodes = <MindNode>[target];
    if (effectiveScope == AiContextScope.branchSubtree) {
      final descendants = <({MindNode node, int depth})>[];
      final queue = <({String id, int depth})>[
        for (final cid in target.childrenIds) (id: cid, depth: 1),
      ];
      final visited = <String>{target.id};
      while (queue.isNotEmpty) {
        final item = queue.removeAt(0);
        if (!visited.add(item.id)) continue;
        final child = project.nodes[item.id];
        if (child == null) continue;
        descendants.add((node: child, depth: item.depth));
        for (final nextId in child.childrenIds) {
          queue.add((id: nextId, depth: item.depth + 1));
        }
      }

      // 优先保留文件/图片/备注/代码/清单/指标/标注等高信息密度节点
      descendants.sort((a, b) {
        final diff =
            _nodeRichnessScore(b.node).compareTo(_nodeRichnessScore(a.node));
        if (diff != 0) return diff;
        return a.depth.compareTo(b.depth);
      });
      final selectedDesc = descendants.take(39).toList();
      sourceNodes.addAll(selectedDesc.map((e) => e.node));
      includedNodeCount += selectedDesc.length;

      final branchBudget = (budget * 0.35).round();
      final branchBuf = StringBuffer();
      if (selectedDesc.isNotEmpty) {
        branchBuf.writeln('\n\n【当前分支子节点上下文】');
        for (final item in selectedDesc) {
          final n = item.node;
          final indent = '  ' * item.depth.clamp(1, 5);
          final taskTag = n.isTask ? (n.isDone ? '[✓] ' : '[ ] ') : '';
          final starTag = n.isDeliverable ? '★ ' : '';
          final lineBuf = StringBuffer()
            ..writeln(
              '$indent- $starTag$taskTag${extractPlainFirstLine(n.title)} [id:${n.id}]',
            );
          if (n.kind != NodeKind.topic) {
            final richBuf = StringBuffer();
            _appendRichNodePayload(
              richBuf,
              n,
              maxCodeChars: 800,
              maxTodos: 6,
            );
            for (final line in richBuf.toString().trimRight().split('\n')) {
              if (line.trim().isNotEmpty) {
                lineBuf.writeln('$indent  $line');
              }
            }
          }
          if (n.hasNote) {
            final clipped = n.note.trim().length > 260
                ? '${n.note.trim().substring(0, 260)}...'
                : n.note.trim();
            lineBuf.writeln('$indent  备注：${clipped.replaceAll('\n', ' ')}');
          }
          final chunk = lineBuf.toString();
          if (branchBuf.length + chunk.length > branchBudget) {
            branchBuf.writeln('$indent...（分支内容已按预算截断）');
            break;
          }
          branchBuf.write(chunk);
        }
        textBuf.write(branchBuf.toString());
      }
    } else if (effectiveScope == AiContextScope.wholeMap) {
      final outlineBudget = (budget * 0.25).round();
      final outlineBuf = StringBuffer('\n\n【整张导图大纲】\n');
      final visited = <String>{};
      var outlineTruncated = false;
      var outlineCount = 0;

      void walkOutline(String id, int depth) {
        if (outlineTruncated || !visited.add(id)) return;
        final n = project.nodes[id];
        if (n == null) return;
        final indent = '  ' * depth.clamp(0, 8);
        final taskTag = n.isTask ? (n.isDone ? '[✓] ' : '[ ] ') : '';
        final starTag = n.isDeliverable ? '★ ' : '';
        final kindTag = n.kind != NodeKind.topic ? ' [${n.kind.label}]' : '';
        final line =
            '$indent- $starTag$taskTag${extractPlainFirstLine(n.title)}$kindTag [id:${n.id}]\n';
        if (outlineBuf.length + line.length > outlineBudget) {
          outlineBuf.writeln('$indent...（其余节点已省略）');
          outlineTruncated = true;
          return;
        }
        outlineBuf.write(line);
        outlineCount++;
        for (final cid in n.childrenIds) {
          walkOutline(cid, depth + 1);
          if (outlineTruncated) return;
        }
      }

      walkOutline(project.rootNodeId, 0);
      if (outlineCount > includedNodeCount) {
        includedNodeCount = outlineCount;
      }
      textBuf.write(outlineBuf.toString());
    } else if (effectiveScope == AiContextScope.allSheets) {
      final outlineBudget = math.max(
        1000,
        math.min((budget * 0.5).round(), budget - textBuf.length),
      );
      final outlineBuf = StringBuffer();
      var totalOutlinedNodes = 0;
      var budgetExhausted = false;

      void appendSheetOutline(
        MindCanvasSheet sheet, {
        required bool isActiveSheet,
      }) {
        if (budgetExhausted) return;
        final header = isActiveSheet
            ? '\n\n【当前画布大纲：${sheet.title}（可编辑）】\n'
            : '\n\n【其他画布大纲：${sheet.title}（只读）】\n';
        if (outlineBuf.length + header.length > outlineBudget) {
          budgetExhausted = true;
          return;
        }
        outlineBuf.write(header);
        final visited = <String>{};
        var sheetTruncated = false;

        void walkSheet(String id, int depth) {
          if (sheetTruncated || budgetExhausted || !visited.add(id)) return;
          final n = sheet.nodes[id];
          if (n == null) return;
          final indent = '  ' * depth.clamp(0, 8);
          final taskTag = n.isTask ? (n.isDone ? '[✓] ' : '[ ] ') : '';
          final starTag = n.isDeliverable ? '★ ' : '';
          final kindTag = n.kind != NodeKind.topic ? ' [${n.kind.label}]' : '';
          final idTag = isActiveSheet ? ' [id:${n.id}]' : '';
          final line =
              '$indent- $starTag$taskTag${extractPlainFirstLine(n.title)}$kindTag$idTag\n';
          final suffix = '$indent...（其余节点已按预算省略）\n';
          if (outlineBuf.length + line.length + suffix.length > outlineBudget) {
            if (outlineBuf.length + suffix.length <= outlineBudget) {
              outlineBuf.write(suffix);
            }
            sheetTruncated = true;
            budgetExhausted = true;
            return;
          }
          outlineBuf.write(line);
          totalOutlinedNodes++;
          for (final cid in n.childrenIds) {
            walkSheet(cid, depth + 1);
            if (sheetTruncated || budgetExhausted) return;
          }
        }

        walkSheet(sheet.rootNodeId, 0);
      }

      final sheets = project.resolvedSheets;
      final activeSheet = sheets.firstWhere(
        (s) => s.id == project.activeSheetId,
        orElse: () => MindCanvasSheet(
          id: project.activeSheetId,
          title: '画布 1',
          rootNodeId: project.rootNodeId,
          nodes: project.nodes,
          relationships: project.relationships,
          boundaries: project.boundaries,
          summaries: project.summaries,
          canvasStyle: project.canvasStyle,
          inkStrokes: project.inkStrokes,
        ),
      );
      appendSheetOutline(activeSheet, isActiveSheet: true);
      for (final sheet in sheets) {
        if (sheet.id == activeSheet.id) continue;
        appendSheetOutline(sheet, isActiveSheet: false);
        if (budgetExhausted) break;
      }

      if (totalOutlinedNodes > includedNodeCount) {
        includedNodeCount = totalOutlinedNodes;
      }
      textBuf.write(outlineBuf.toString());
    }

    // 采集文件、图片、书签链接与附件来源（即使被排除也保留在 sources 中供 UI 取消/重新勾选）
    final discoveredSources = <AiExtractedSource>[];
    final seenSourceIds = <String>{};

    void recordSource(AiExtractedSource? source) {
      if (source == null || !seenSourceIds.add(source.id)) return;
      discoveredSources.add(source);
    }

    for (final n in sourceNodes) {
      final payload = n.payload;
      if (n.kind == NodeKind.file && payload?.fileRef != null) {
        final ref = payload!.fileRef!;
        final sourceId =
            'file:${n.id}:${ref.id.isNotEmpty ? ref.id : ref.name}';
        final uploaded = memoryUploadedSources?[sourceId];
        if (uploaded != null) {
          recordSource(uploaded);
        } else {
          final extracted = await reader.readFileNodeSource(
            sourceId: sourceId,
            nodeId: n.id,
            displayName: ref.name,
            localPath: ref.localPath,
            webUrl: (shouldFetchWeb && !excluded.contains(sourceId))
                ? ref.webFallbackUrl
                : null,
            maxChars: perFileBudget,
          );
          recordSource(extracted);
        }
      } else if (n.kind == NodeKind.image && payload != null) {
        final sourceId = 'image:${n.id}';
        final uploaded = memoryUploadedSources?[sourceId];
        if (uploaded != null) {
          recordSource(uploaded);
        } else {
          final rawName = extractPlainFirstLine(n.title);
          final extracted = await reader.readImageNodeSource(
            sourceId: sourceId,
            nodeId: n.id,
            displayName: rawName.isNotEmpty ? rawName : '图片',
            localPath: payload.imageLocalPath,
            managedPath: payload.imageManagedPath,
            thumbnailBase64: payload.thumbnailBase64,
            thumbnailMime: payload.thumbnailMime,
            webUrl: (shouldFetchWeb && !excluded.contains(sourceId))
                ? payload.imageWebUrl
                : null,
          );
          recordSource(extracted);
        }
      } else if (n.kind == NodeKind.link &&
          (payload?.linkUrl?.trim().isNotEmpty ?? false)) {
        final url = payload!.linkUrl!.trim();
        final sourceId = 'link:${n.id}';
        final uploaded = memoryUploadedSources?[sourceId];
        if (uploaded != null) {
          recordSource(uploaded);
        } else if (shouldFetchWeb && !excluded.contains(sourceId)) {
          final extracted = await reader.readWebLinkText(
            sourceId: sourceId,
            nodeId: n.id,
            url: url,
            maxChars: math.min(6000, perFileBudget),
          );
          recordSource(extracted);
        } else {
          final label = (payload.linkDomain?.trim().isNotEmpty ?? false)
              ? payload.linkDomain!.trim()
              : url;
          recordSource(
            AiExtractedSource(
              id: sourceId,
              nodeId: n.id,
              label: label,
              kind: 'link',
              status: AiReadSourceStatus.ready,
              note: excluded.contains(sourceId)
                  ? '已取消引用'
                  : '开启联网读取后可抓取网页正文',
            ),
          );
        }
      }

      final primaryFileRef =
          n.kind == NodeKind.file ? payload?.fileRef : null;
      for (final att in n.attachments) {
        if (primaryFileRef != null &&
            att.name == primaryFileRef.name &&
            att.localPath == primaryFileRef.localPath) {
          continue;
        }
        final sourceId = 'att:${n.id}:${att.id.isNotEmpty ? att.id : att.name}';
        final uploaded = memoryUploadedSources?[sourceId];
        if (uploaded != null) {
          recordSource(uploaded);
          continue;
        }
        if (_isImageAttachmentRef(att)) {
          final extracted = await reader.readImageNodeSource(
            sourceId: sourceId,
            nodeId: n.id,
            displayName: att.name,
            localPath: att.localPath,
            webUrl: (shouldFetchWeb && !excluded.contains(sourceId))
                ? att.webFallbackUrl
                : null,
          );
          recordSource(extracted);
        } else {
          final extracted = await reader.readFileNodeSource(
            sourceId: sourceId,
            nodeId: n.id,
            displayName: att.name,
            localPath: att.localPath,
            webUrl: (shouldFetchWeb && !excluded.contains(sourceId))
                ? att.webFallbackUrl
                : null,
            maxChars: perFileBudget,
          );
          recordSource(extracted);
        }
      }
    }

    // 合入 Web 端或聊天框临时上传但未绑定到具体节点的内存文档/图片
    if (memoryUploadedSources != null) {
      for (final source in memoryUploadedSources.values) {
        recordSource(source);
      }
    }

    // 仅将未排除的可用来源注入最终文本上下文与多模态图片列表
    final images = <AiImageAttachment>[];
    var remainingChars = budget - textBuf.length;

    for (final source in discoveredSources) {
      if (excluded.contains(source.id)) continue;
      if (source.kind == 'image' &&
          source.imageDataUrl != null &&
          source.imageDataUrl!.trim().isNotEmpty) {
        images.add(
          AiImageAttachment(
            label: source.label,
            dataUrl: source.imageDataUrl!.trim(),
            nodeId: source.nodeId,
          ),
        );
        continue;
      }
      final content = source.textContent.trim();
      if (content.isEmpty || remainingChars <= 120) continue;

      final header = '\n\n【附加内容：${source.label}】\n';
      final section = '$header$content';
      if (section.length <= remainingChars) {
        textBuf.write(section);
        remainingChars -= section.length;
      } else {
        const suffix = '\n...[已按上下文预算截断]';
        final keep = remainingChars - header.length - suffix.length;
        if (keep > 0) {
          textBuf
            ..write(header)
            ..write(content.substring(0, keep))
            ..write(suffix);
        }
        remainingChars = 0;
      }
    }

    var finalText = textBuf.toString().trim();
    if (finalText.length > budget) {
      const suffix = '\n...[已按上下文预算截断]';
      final keep = math.max(0, budget - suffix.length);
      finalText = '${finalText.substring(0, keep)}$suffix';
    }

    final bundle = AiContextBundle(
      textContext: finalText,
      images: List<AiImageAttachment>.unmodifiable(images),
      sources: List<AiExtractedSource>.unmodifiable(discoveredSources),
      estimatedChars: finalText.length,
      includedNodeCount: includedNodeCount,
    );
    _aiContextPreviewCache.put(
      MindMapController.chatStorageKey(project.id, nodeId),
      bundle,
    );
    return bundle;
  }

  /// 一句话调用 AI 生成完整初始项目导图，并切换打开该新项目。
  Future<MindMapProject> generateProjectFromAi({
    required String prompt,
  }) async {
    if (_isAiGeneratingMap) {
      throw const AiServiceException('正在生成导图，请稍候...');
    }
    _isAiGeneratingMap = true;
    _safeNotify();
    try {
      final draft = await _aiService.generateMindMap(
        _aiConfig,
        prompt: prompt,
      );
      return await _finalizeGeneratedProject(draft);
    } finally {
      _isAiGeneratingMap = false;
      _safeNotify();
    }
  }

  /// 基于本地文档（PDF/DOCX/PPTX/XLSX/文本）、图片、内存上传字节或公开网页链接生成全新项目导图。
  /// 任何路径安全拦截、SSRF 防护拦截或文档读取失败都会立即抛出可读错误，绝不调用 AI 服务。
  Future<MindMapProject> generateProjectFromDocumentOrUrl({
    String prompt = '',
    String? localFilePath,
    String? fileName,
    Uint8List? fileBytes,
    String? webUrl,
    AiDocumentReaderService? documentReader,
  }) async {
    if (_isAiGeneratingMap) {
      throw const AiServiceException('正在生成导图，请稍候...');
    }
    _isAiGeneratingMap = true;
    _safeNotify();
    try {
      final reader = documentReader ?? AiDocumentReaderService.instance;
      final budget = _aiConfig.contextCharBudget.clamp(4000, 120000);
      final sourceMaxChars = math.min(20000, (budget * 0.7).round());
      final docSections = <String>[];
      final images = <AiImageAttachment>[];

      void collectSource(AiExtractedSource source, String fallbackErr) {
        final blockedOrFailed = source.status == AiReadSourceStatus.error ||
            source.status == AiReadSourceStatus.missing ||
            source.status == AiReadSourceStatus.unsupported ||
            source.status == AiReadSourceStatus.unavailableOnWeb ||
            !source.hasUsableContent;
        if (blockedOrFailed) {
          final reason = (source.note ?? '').trim();
          throw AiServiceException(reason.isNotEmpty ? reason : fallbackErr);
        }
        if (source.kind == 'image' &&
            source.imageDataUrl != null &&
            source.imageDataUrl!.trim().isNotEmpty) {
          images.add(
            AiImageAttachment(
              label: source.label,
              dataUrl: source.imageDataUrl!.trim(),
              nodeId: source.nodeId,
            ),
          );
          if (source.textContent.trim().isNotEmpty) {
            docSections.add('【来源：${source.label}】\n${source.textContent.trim()}');
          }
          return;
        }
        final text = source.textContent.trim();
        if (text.isNotEmpty) {
          docSections.add('【来源：${source.label}】\n$text');
        }
      }

      if (fileBytes != null && fileBytes.isNotEmpty) {
        final resolvedName =
            (fileName ?? '').trim().isNotEmpty ? fileName!.trim() : '上传文档';
        final extracted = await reader.readUploadedBytes(
          sourceId: 'project_import_bytes',
          nodeId: 'root',
          fileName: resolvedName,
          bytes: fileBytes,
          maxChars: sourceMaxChars,
        );
        if (extracted == null) {
          throw const AiServiceException(
            '暂不支持解析该文件格式，请选择 PDF、DOCX、PPTX、XLSX、图片或文本文件',
          );
        }
        collectSource(extracted, '未能从所选文件中提取可用内容');
      } else if (localFilePath != null && localFilePath.trim().isNotEmpty) {
        final trimmedPath = localFilePath.trim();
        if (!reader.supportsLocalDiskFiles) {
          throw const AiServiceException(
            '当前平台不支持直接读取本地磁盘路径，请重新选择文件上传',
          );
        }
        final normalizedPath = trimmedPath.replaceAll('\\', '/');
        final pathBaseName = normalizedPath.contains('/')
            ? normalizedPath.substring(normalizedPath.lastIndexOf('/') + 1)
            : normalizedPath;
        final resolvedName = (fileName ?? '').trim().isNotEmpty
            ? fileName!.trim()
            : (pathBaseName.isNotEmpty ? pathBaseName : '本地文档');
        final ext = normalizeFileExtension(resolvedName);
        final isImage = const <String>{
          'png',
          'jpg',
          'jpeg',
          'webp',
          'gif',
          'bmp',
        }.contains(ext);
        final extracted = isImage
            ? await reader.readImageNodeSource(
                sourceId: 'project_import_image',
                nodeId: 'root',
                displayName: resolvedName,
                localPath: trimmedPath,
              )
            : await reader.readFileNodeSource(
                sourceId: 'project_import_file',
                nodeId: 'root',
                displayName: resolvedName,
                localPath: trimmedPath,
                maxChars: sourceMaxChars,
              );
        collectSource(extracted, '读取本地文件失败');
      }

      if (webUrl != null && webUrl.trim().isNotEmpty) {
        final extracted = await reader.readWebLinkText(
          sourceId: 'project_import_url',
          nodeId: 'root',
          url: webUrl.trim(),
          maxChars: math.min(12000, sourceMaxChars),
        );
        collectSource(extracted, '读取网页内容失败');
      }

      final trimmedPrompt = prompt.trim();
      var documentContext = docSections.join('\n\n').trim();
      if (documentContext.length > budget) {
        const suffix = '\n...[已按上下文预算截断]';
        final keep = math.max(0, budget - suffix.length);
        documentContext = '${documentContext.substring(0, keep)}$suffix';
      }

      if (trimmedPrompt.isEmpty && documentContext.isEmpty && images.isEmpty) {
        throw const AiServiceException('请先输入项目描述、选择本地文档或填写网页链接');
      }

      final AiDraftNode draft;
      if (_aiService case final DocumentMindMapAiService docAi) {
        draft = await docAi.generateMindMap(
          _aiConfig,
          prompt: trimmedPrompt,
          documentContext: documentContext.isEmpty ? null : documentContext,
          images: images,
        );
      } else {
        final combined = [
          if (trimmedPrompt.isNotEmpty) trimmedPrompt,
          if (documentContext.isNotEmpty) documentContext,
        ].join('\n\n');
        draft = await _aiService.generateMindMap(
          _aiConfig,
          prompt: combined.isNotEmpty ? combined : '文档导图',
        );
      }
      return await _finalizeGeneratedProject(draft);
    } finally {
      _isAiGeneratingMap = false;
      _safeNotify();
    }
  }

  Future<MindMapProject> _finalizeGeneratedProject(AiDraftNode draft) async {
    final project = _buildProjectFromDraft(draft);
    await flushSave();
    await _persistNewProject(project, switchToIt: true);
    _safeNotify();
    final childIds = project.nodes.keys
        .where((id) => id != project.rootNodeId)
        .toList(growable: false);
    if (childIds.isNotEmpty) {
      emitAiCanvasEffect(
        kind: AiCanvasEffectKind.nodesInserted,
        projectId: project.id,
        sheetId: project.activeSheetId,
        parentNodeId: project.rootNodeId,
        nodeIds: childIds,
        sourceLabel: 'AI 助手',
        actionSummary: '生成 ${childIds.length} 项',
      );
    }
    return project;
  }

  ({NodeKind kind, NodePayload? payload}) _buildRichContentFromDraft(
    AiDraftNode draft,
  ) {
    final rawKind = draft.kind.trim().toLowerCase();
    switch (rawKind) {
      case 'checklist':
        final items = draft.checklistItems
            .map((t) => t.trim())
            .where((t) => t.isNotEmpty)
            .map(
              (t) => NodeChecklistItem(
                id: 'chk_${MindMapController._uuid.v4().substring(0, 8)}',
                text: t,
              ),
            )
            .toList();
        return (
          kind: NodeKind.checklist,
          payload: NodePayload(checklistItems: items),
        );
      case 'code':
        return (
          kind: NodeKind.code,
          payload: NodePayload(
            codeLanguage: draft.codeLanguage,
            codeContent: draft.codeContent,
          ),
        );
      case 'metric':
        return (
          kind: NodeKind.metric,
          payload: NodePayload(
            metricValue: draft.metricValue,
            metricTarget: draft.metricTarget,
            metricUnit: draft.metricUnit,
          ),
        );
      case 'callout':
        return (
          kind: NodeKind.callout,
          payload: NodePayload(
            calloutTone: draft.calloutTone ?? 'decision',
          ),
        );
      case 'link':
        final noteTrimmed = draft.note.trim();
        if (noteTrimmed.startsWith('http://') ||
            noteTrimmed.startsWith('https://')) {
          final uri = Uri.tryParse(noteTrimmed);
          return (
            kind: NodeKind.link,
            payload: NodePayload(
              linkUrl: noteTrimmed,
              linkDomain: uri?.host,
            ),
          );
        }
        return (kind: NodeKind.topic, payload: null);
      default:
        return (kind: NodeKind.topic, payload: null);
    }
  }

  MindMapProject _buildProjectFromDraft(AiDraftNode rootDraft) {
    final now = DateTime.now().toUtc();
    final rootId = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
    final nodes = <String, MindNode>{};

    String addDraft(
      AiDraftNode draft, {
      required String? parentId,
      required int depth,
      String? forcedId,
    }) {
      final id =
          forcedId ?? 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      final childIds = <String>[];
      for (final child in draft.children) {
        final childId = addDraft(
          child,
          parentId: id,
          depth: depth + 1,
        );
        childIds.add(childId);
      }

      final rich = _buildRichContentFromDraft(draft);
      // 保持默认样式，让整图自动跟随画布配色方案与彩虹分支着色，后续切换配色也能一键联动
      nodes[id] = MindNode(
        id: id,
        parentId: parentId,
        title: draft.title.isEmpty ? '新主题' : draft.title,
        kind: rich.kind,
        payload: rich.payload,
        note: draft.note,
        isTask: depth >= 2 && draft.children.isEmpty ? true : draft.isTask,
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    addDraft(rootDraft, parentId: null, depth: 0, forcedId: rootId);
    final projectName = extractPlainFirstLine(rootDraft.title);
    return MindMapProject(
      id: 'proj_${MindMapController._uuid.v4().substring(0, 8)}',
      name: projectName.isEmpty ? 'AI 生成项目' : projectName,
      rootNodeId: rootId,
      nodes: nodes,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// 结合当前上下文，用 AI 将指定节点一键拆解为可执行子任务（进入待审阅状态，一步可撤销）。
  /// 若异步等待期间已切换项目，则自动放弃写入当前项目避免跨项目错插。
  Future<int> decomposeNodeWithAi(
    String nodeId, {
    String? instruction,
  }) async {
    final project = _activeProject;
    final target = project?.nodes[nodeId];
    if (project == null || target == null) return 0;
    final originProjectId = project.id;
    final originSheetId = project.activeSheetId;
    final opKey = MindMapController.chatStorageKey(originProjectId, nodeId);
    if (_aiDecomposingKeys.contains(opKey)) return 0;

    final contextSummary = buildNodeContextSummary(nodeId);
    _aiDecomposingKeys.add(opKey);
    setNodeAiThinking(nodeId, true);
    _safeNotify();
    try {
      final drafts = await _aiService.decomposeNode(
        _aiConfig,
        contextSummary: contextSummary,
        nodeTitle: extractPlainFirstLine(target.title),
        instruction: instruction,
      );
      if (_disposed ||
          _activeProject?.id != originProjectId ||
          _activeProject?.activeSheetId != originSheetId) {
        throw const AiServiceException('已切换项目或画布，本次 AI 拆解结果已自动取消写入');
      }
      return _appendDraftSubtrees(
        nodeId,
        drafts,
        startPendingReview: _aiConfig.editConfirmationMode.requiresReview,
        reviewSummaryBuilder: (count) => 'AI 拆解新增 $count 个子任务',
      );
    } finally {
      setNodeAiThinking(nodeId, false);
      _aiDecomposingKeys.remove(opKey);
      _safeNotify();
    }
  }

  /// 将一组 AI 草稿树挂载到指定父节点下，支持富节点类型、待审阅批次与单步撤销。
  int _appendDraftSubtrees(
    String parentId,
    List<AiDraftNode> drafts, {
    bool selectInserted = false,
    bool startPendingReview = false,
    String? reviewSummary,
    String Function(int totalInserted)? reviewSummaryBuilder,
  }) {
    final project = _activeProject;
    final parent = project?.nodes[parentId];
    if (project == null || parent == null || drafts.isEmpty) return 0;

    final preSnapshot = project;
    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes);
    final newTopIds = <String>[];
    final allInsertedIds = <String>{};

    String insertDraft(AiDraftNode draft, String pid) {
      final id = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      allInsertedIds.add(id);
      final childIds = <String>[];
      for (final child in draft.children) {
        if (child.title.trim().isEmpty) continue;
        childIds.add(insertDraft(child, id));
      }
      final rich = _buildRichContentFromDraft(draft);
      updatedNodes[id] = MindNode(
        id: id,
        parentId: pid,
        title: draft.title.isEmpty ? '新子任务' : draft.title,
        kind: rich.kind,
        payload: rich.payload,
        note: draft.note,
        isTask: draft.isTask,
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    for (final draft in drafts) {
      if (draft.title.trim().isEmpty) continue;
      newTopIds.add(insertDraft(draft, parentId));
    }
    if (newTopIds.isEmpty) return 0;

    updatedNodes[parentId] = parent.copyWith(
      isCollapsed: false,
      childrenIds: <String>[...parent.childrenIds, ...newTopIds],
      updatedAt: now,
    );

    if (startPendingReview && allInsertedIds.isNotEmpty) {
      final summary = reviewSummary ??
          reviewSummaryBuilder?.call(allInsertedIds.length) ??
          'AI 新增了 ${allInsertedIds.length} 个节点';
      _pendingAiReview = AiPendingReviewSession(
        projectId: project.id,
        sheetId: project.activeSheetId,
        parentNodeId: parentId,
        summary: summary,
        pendingNodeIds: allInsertedIds,
        keptNodeIds: Set<String>.from(allInsertedIds),
        preSnapshot: preSnapshot,
      );
    }

    _commitMutation(
      project.copyWith(nodes: updatedNodes, updatedAt: now),
    );
    if (allInsertedIds.isNotEmpty) {
      emitAiCanvasEffect(
        kind: AiCanvasEffectKind.nodesInserted,
        projectId: project.id,
        sheetId: project.activeSheetId,
        parentNodeId: parentId,
        nodeIds: allInsertedIds.toList(growable: false),
        sourceLabel: 'AI 助手',
        actionSummary: '新增 ${allInsertedIds.length} 项',
      );
    }
    if (selectInserted) {
      setSelectedNodes(newTopIds.toSet(), primaryId: newTopIds.first);
    }
    return newTopIds.length;
  }

  /// 将 AI 对话中的某条回复一键提取为指定节点的子节点（进入待审阅状态，一步可撤销）。
  int convertAiReplyToChildNodes(
    String parentNodeId,
    String replyContent, {
    bool asTasks = false,
  }) {
    final drafts = extractChildDraftsFromReply(
      replyContent,
      defaultIsTask: asTasks,
    );
    return _appendDraftSubtrees(
      parentNodeId,
      drafts,
      startPendingReview: _aiConfig.editConfirmationMode.requiresReview,
      reviewSummaryBuilder: (count) => 'AI 建议新增 $count 个节点',
    );
  }

  /// 基于当前节点的文档/图片/代码/链接上下文提炼结构化导图分支（进入待审阅状态）。
  Future<int> extractBranchFromNodeDocument(
    String nodeId, {
    String? instruction,
    Map<String, AiExtractedSource>? memoryUploadedSources,
    AiDocumentReaderService? documentReader,
  }) async {
    final project = _activeProject;
    final target = project?.nodes[nodeId];
    if (project == null || target == null) return 0;
    final originProjectId = project.id;
    final originSheetId = project.activeSheetId;
    final opKey = MindMapController.chatStorageKey(originProjectId, nodeId);
    if (_aiDecomposingKeys.contains(opKey)) return 0;

    _aiDecomposingKeys.add(opKey);
    setNodeAiThinking(nodeId, true);
    _safeNotify();
    try {
      final bundle = await buildAiContextBundle(
        nodeId,
        scope: AiContextScope.nodeOnly,
        memoryUploadedSources: memoryUploadedSources,
        documentReader: documentReader,
      );
      final service = _aiService;
      final drafts = service is EnhancedAiService
          ? await service.extractBranchFromDocument(
              _aiConfig,
              contextSummary: bundle.textContext,
              nodeTitle: extractPlainFirstLine(target.title),
              images: bundle.images,
              instruction: instruction,
            )
          : await service.decomposeNode(
              _aiConfig,
              contextSummary: bundle.textContext,
              nodeTitle: extractPlainFirstLine(target.title),
              instruction: instruction,
            );
      if (_disposed ||
          _activeProject?.id != originProjectId ||
          _activeProject?.activeSheetId != originSheetId) {
        throw const AiServiceException('已切换项目或画布，本次文档提炼结果已自动取消写入');
      }
      return _appendDraftSubtrees(
        nodeId,
        drafts,
        startPendingReview: _aiConfig.editConfirmationMode.requiresReview,
        reviewSummaryBuilder: (count) => 'AI 文档/图片提炼新增 $count 个节点',
      );
    } finally {
      setNodeAiThinking(nodeId, false);
      _aiDecomposingKeys.remove(opKey);
      _safeNotify();
    }
  }

  /// 切换待审阅 AI 节点的保留状态（取消时连带取消子孙；勾选时连带勾选祖先确保树完整）。
  void togglePendingAiNodeKept(String nodeId) {
    final review = pendingAiReview;
    final project = _activeProject;
    if (review == null || project == null) return;
    if (!review.pendingNodeIds.contains(nodeId)) return;

    final nextKept = Set<String>.from(review.keptNodeIds);
    if (nextKept.contains(nodeId)) {
      final stack = <String>[nodeId];
      while (stack.isNotEmpty) {
        final curId = stack.removeLast();
        if (!review.pendingNodeIds.contains(curId)) continue;
        nextKept.remove(curId);
        final node = project.nodes[curId];
        if (node != null) {
          stack.addAll(node.childrenIds);
        }
      }
    } else {
      String? cursor = nodeId;
      var guard = 0;
      while (cursor != null &&
          review.pendingNodeIds.contains(cursor) &&
          guard++ < 64) {
        nextKept.add(cursor);
        cursor = project.nodes[cursor]?.parentId;
      }
    }

    _pendingAiReview = review.copyWith(keptNodeIds: nextKept);
    _safeNotify();
  }

  /// 全选或全不选当前批次所有待审阅 AI 节点。
  void setAllPendingAiNodesKept(bool keep) {
    final review = pendingAiReview;
    if (review == null) return;
    _pendingAiReview = review.copyWith(
      keptNodeIds: keep ? Set<String>.from(review.pendingNodeIds) : <String>{},
    );
    _safeNotify();
  }

  /// 全部接受当前待审阅的 AI 节点（保留节点并清除审阅态，撤销栈仍保留 preSnapshot）。
  void acceptAllPendingAiNodes() {
    final review = pendingAiReview;
    if (review == null) return;
    final acceptedIds = review.pendingNodeIds.toList(growable: false);
    _pendingAiReview = null;
    emitAiCanvasEffect(
      kind: AiCanvasEffectKind.nodesAccepted,
      projectId: review.projectId,
      sheetId: review.sheetId,
      parentNodeId: review.parentNodeId,
      nodeIds: acceptedIds,
      sourceLabel: 'AI 助手',
      actionSummary: '已接受',
    );
    _safeNotify();
  }

  /// 仅保留当前勾选的 AI 节点，其余待审阅节点从导图中移除（支持 Ctrl+Z 撤销筛选）。
  void keepSelectedPendingAiNodes() {
    final review = pendingAiReview;
    final project = _activeProject;
    if (review == null || project == null) return;
    if (review.keptNodeIds.isEmpty) {
      rejectAllPendingAiNodes();
      return;
    }
    if (review.keptNodeIds.length == review.pendingNodeIds.length) {
      acceptAllPendingAiNodes();
      return;
    }

    final toRemove = review.pendingNodeIds.difference(review.keptNodeIds);
    final expandedRemove = Set<String>.from(toRemove);
    final stack = List<String>.from(toRemove);
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      final node = project.nodes[id];
      if (node == null) continue;
      for (final cid in node.childrenIds) {
        if (review.pendingNodeIds.contains(cid) && expandedRemove.add(cid)) {
          stack.add(cid);
        }
      }
    }

    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes);
    for (final id in expandedRemove) {
      updatedNodes.remove(id);
    }
    for (final entry in updatedNodes.entries.toList()) {
      final node = entry.value;
      if (node.childrenIds.any(expandedRemove.contains)) {
        updatedNodes[entry.key] = node.copyWith(
          childrenIds: node.childrenIds
              .where((cid) => !expandedRemove.contains(cid))
              .toList(),
          updatedAt: now,
        );
      }
    }

    if (selectedNodeId != null && expandedRemove.contains(selectedNodeId)) {
      final fallback = updatedNodes.containsKey(review.parentNodeId)
          ? review.parentNodeId
          : project.rootNodeId;
      _setSingleSelectionInternal(fallback);
    } else {
      _selectedNodeIds.removeWhere(expandedRemove.contains);
    }

    final keptIds = review.keptNodeIds.toList(growable: false);
    final rejectedIds = expandedRemove.toList(growable: false);
    emitAiCanvasEffect(
      kind: AiCanvasEffectKind.nodesRejected,
      projectId: review.projectId,
      sheetId: review.sheetId,
      parentNodeId: review.parentNodeId,
      nodeIds: rejectedIds,
      sourceLabel: 'AI 助手',
    );
    _pendingAiReview = null;
    _commitMutation(
      project.copyWith(nodes: updatedNodes, updatedAt: now),
    );
    if (keptIds.isNotEmpty) {
      emitAiCanvasEffect(
        kind: AiCanvasEffectKind.nodesAccepted,
        projectId: review.projectId,
        sheetId: review.sheetId,
        parentNodeId: review.parentNodeId,
        nodeIds: keptIds,
        sourceLabel: 'AI 助手',
      );
    }
  }

  /// 全部拒绝当前待审阅的 AI 节点：
  /// 若期间无其他编辑且位于同一画布，精确恢复 preSnapshot 且不留幽灵撤销记录；
  /// 否则仅移除 pendingNodeIds 及其子孙，保留后续手动编辑。
  void rejectAllPendingAiNodes() {
    final review = pendingAiReview;
    final project = _activeProject;
    if (review == null || project == null) return;
    emitAiCanvasEffect(
      kind: AiCanvasEffectKind.nodesRejected,
      projectId: review.projectId,
      sheetId: review.sheetId,
      parentNodeId: review.parentNodeId,
      nodeIds: review.pendingNodeIds.toList(growable: false),
      sourceLabel: 'AI 助手',
    );
    if (_undoStack.isNotEmpty &&
        identical(_undoStack.last, review.preSnapshot) &&
        project.activeSheetId == review.sheetId) {
      final restored = review.preSnapshot;
      _undoStack.removeLast();
      _pendingAiReview = null;
      _activeProject = restored;
      editingNodeId = null;
      editingReplaceInitialText = null;
      final fallbackSelection = restored.nodes.containsKey(review.parentNodeId)
          ? review.parentNodeId
          : restored.rootNodeId;
      _setSingleSelectionInternal(fallbackSelection);
      _updateIndexSummaryFor(restored);
      _scheduleSave();
      _bumpRevisionAndPublish(
        'project_updated',
        projectId: restored.id,
        sheetId: restored.activeSheetId,
      );
      _safeNotify();
      return;
    }

    final expandedRemove = Set<String>.from(review.pendingNodeIds);
    final stack = List<String>.from(review.pendingNodeIds);
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      final node = project.nodes[id];
      if (node == null) continue;
      for (final cid in node.childrenIds) {
        if (expandedRemove.add(cid)) {
          stack.add(cid);
        }
      }
    }

    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes);
    for (final id in expandedRemove) {
      updatedNodes.remove(id);
    }
    for (final entry in updatedNodes.entries.toList()) {
      final node = entry.value;
      if (node.childrenIds.any(expandedRemove.contains)) {
        updatedNodes[entry.key] = node.copyWith(
          childrenIds: node.childrenIds
              .where((cid) => !expandedRemove.contains(cid))
              .toList(),
          updatedAt: now,
        );
      }
    }
    final pruned = _pruneAnnotationsForRemovedNodes(project, expandedRemove);
    final nextRelationships = review.addedRelationshipIds.isEmpty
        ? pruned.relationships
        : pruned.relationships
            .where((r) => !review.addedRelationshipIds.contains(r.id))
            .toList();
    final nextBoundaries = review.addedBoundaryIds.isEmpty
        ? pruned.boundaries
        : pruned.boundaries
            .where((b) => !review.addedBoundaryIds.contains(b.id))
            .toList();
    final nextSummaries = review.addedSummaryIds.isEmpty
        ? pruned.summaries
        : pruned.summaries
            .where((s) => !review.addedSummaryIds.contains(s.id))
            .toList();

    if (editingNodeId != null && expandedRemove.contains(editingNodeId)) {
      editingNodeId = null;
      editingReplaceInitialText = null;
    }
    if (_drillDownRootId != null &&
        expandedRemove.contains(_drillDownRootId)) {
      _drillDownRootId = null;
    }
    if (selectedNodeId != null && expandedRemove.contains(selectedNodeId)) {
      final fallback = updatedNodes.containsKey(review.parentNodeId)
          ? review.parentNodeId
          : project.rootNodeId;
      _setSingleSelectionInternal(fallback);
    } else {
      _selectedNodeIds.removeWhere(expandedRemove.contains);
    }

    _pendingAiReview = null;
    _commitMutation(
      project.copyWith(
        nodes: updatedNodes,
        relationships: nextRelationships,
        boundaries: nextBoundaries,
        summaries: nextSummaries,
        updatedAt: now,
      ),
    );
  }

  /// 懒加载某个节点的独立 AI 对话历史（按 `<projectId>__<nodeId>` 隔离存储）。
  Future<List<ChatMessage>> ensureNodeChatLoaded(String nodeId) async {
    final project = _activeProject;
    if (project == null) return const <ChatMessage>[];
    final originProjectId = project.id;
    final chatKey = MindMapController.chatStorageKey(originProjectId, nodeId);
    if (_loadedChatKeys.contains(chatKey)) {
      return List<ChatMessage>.unmodifiable(
        _nodeChats[chatKey] ?? const <ChatMessage>[],
      );
    }
    _loadedChatKeys.add(chatKey);
    try {
      var history = await _storage.loadNodeChat(chatKey);
      // 向后兼容旧版按 nodeId 单独保存的非 root 节点聊天文件
      if (history == null && nodeId != 'root') {
        history = await _storage.loadNodeChat(nodeId);
      }
      if (_disposed || _activeProject?.id != originProjectId) {
        _loadedChatKeys.remove(chatKey);
        return const <ChatMessage>[];
      }
      if (history != null && history.messages.isNotEmpty) {
        _nodeChats[chatKey] = List<ChatMessage>.from(history.messages);
        _safeNotify();
      } else {
        _nodeChats.putIfAbsent(chatKey, () => <ChatMessage>[]);
      }
    } catch (_) {
      _nodeChats.putIfAbsent(chatKey, () => <ChatMessage>[]);
    }
    return List<ChatMessage>.unmodifiable(
      _nodeChats[chatKey] ?? const <ChatMessage>[],
    );
  }

  /// 停止指定节点正在进行的流式回复（若已有部分正文则自动保留）。
  void stopNodeChatGeneration(String nodeId) {
    _aiCancelTokens[_activeChatKey(nodeId)]?.cancel();
  }

  /// 在指定节点下发送一条 AI 对话消息并落盘保存（支持流式输出、取消保留部分回复、
  /// 视觉多模态图片与结构化导图变更提案，跨项目完全隔离）。
  Future<ChatMessage> sendNodeChatMessage(
    String nodeId,
    String userText, {
    AiContextScope? scope,
    Set<String>? excludedSourceIds,
    bool? fetchWebLinks,
    bool requestStructuredProposal = false,
    Map<String, AiExtractedSource>? memoryUploadedSources,
    AiDocumentReaderService? documentReader,
  }) async {
    final cleaned = userText.trim();
    if (cleaned.isEmpty) {
      throw const AiServiceException('请输入想讨论的问题');
    }
    final project = _activeProject;
    if (project == null) {
      throw const AiServiceException('当前没有打开的导图项目');
    }
    final originProjectId = project.id;
    final chatKey = MindMapController.chatStorageKey(originProjectId, nodeId);
    if (_aiChatSendingKeys.contains(chatKey)) {
      throw const AiServiceException('AI 正在思考上一条回复，请稍候');
    }
    await ensureNodeChatLoaded(nodeId);
    if (_disposed || _activeProject?.id != originProjectId) {
      throw const AiServiceException('已切换项目，请在新项目中重新发送');
    }

    final priorHistory = List<ChatMessage>.from(
      _nodeChats[chatKey] ?? const <ChatMessage>[],
    );
    final userMsg = ChatMessage(
      id: 'msg_${MindMapController._uuid.v4().substring(0, 8)}',
      role: 'user',
      content: cleaned,
      createdAt: DateTime.now().toUtc(),
    );

    _nodeChats[chatKey] = <ChatMessage>[...priorHistory, userMsg];
    _aiChatSendingKeys.add(chatKey);
    setNodeAiThinking(nodeId, true);
    _safeNotify();

    try {
      final bundle = await buildAiContextBundle(
        nodeId,
        scope: scope,
        excludedSourceIds: excludedSourceIds,
        fetchWebLinks: fetchWebLinks,
        memoryUploadedSources: memoryUploadedSources,
        documentReader: documentReader,
      );
      final effectiveExcluded = excludedSourceIds ?? _aiExcludedSourceIds;
      final attachedLabels = bundle.sources
          .where((s) => !effectiveExcluded.contains(s.id) && s.hasUsableContent)
          .map((s) => s.label)
          .where((l) => l.trim().isNotEmpty)
          .toList(growable: false);

      final service = _aiService;
      final modelName = _aiConfig.activeModelDisplayName;
      var rawContent = '';
      var rawReasoning = '';

      if (service is EnhancedAiService && _aiConfig.enableStreaming) {
        final cancelToken = AiCancellationToken();
        _aiCancelTokens[chatKey] = cancelToken;
        final contentBuf = StringBuffer();
        final reasoningBuf = StringBuffer();
        if (!_disposed && _activeProject?.id == originProjectId) {
          _aiStreamingDrafts[chatKey] = AiStreamingDraft(
            modelName: modelName,
            contextLabels: attachedLabels,
          );
          _bumpAiStreamingDraftsRevision();
        }

        final watch = Stopwatch()..start();
        var lastNotifyMs = 0;
        try {
          final stream = service.streamChatWithNode(
            _aiConfig,
            contextSummary: bundle.textContext,
            history: priorHistory,
            userMessage: cleaned,
            images: bundle.images,
            requestStructuredProposal: requestStructuredProposal,
            cancelToken: cancelToken,
          );
          await for (final chunk in stream) {
            if (chunk.reasoningDelta.isNotEmpty) {
              reasoningBuf.write(chunk.reasoningDelta);
            }
            if (chunk.contentDelta.isNotEmpty) {
              contentBuf.write(chunk.contentDelta);
            }
            if (!_disposed && _activeProject?.id == originProjectId) {
              _aiStreamingDrafts[chatKey] = AiStreamingDraft(
                content: contentBuf.toString(),
                reasoning: reasoningBuf.toString(),
                modelName: modelName,
                contextLabels: attachedLabels,
              );
              final nowMs = watch.elapsedMilliseconds;
              if (chunk.done || nowMs - lastNotifyMs >= 32) {
                lastNotifyMs = nowMs;
                _bumpAiStreamingDraftsRevision();
              }
            }
          }
        } finally {
          watch.stop();
          _aiCancelTokens.remove(chatKey);
          _aiStreamingDrafts.remove(chatKey);
          _bumpAiStreamingDraftsRevision();
        }

        rawContent = contentBuf.toString().trim();
        rawReasoning = reasoningBuf.toString().trim();
        if (rawContent.isEmpty) {
          if (cancelToken.isCancelled) {
            throw const AiServiceException('已停止生成');
          }
          throw const AiServiceException('AI 未返回有效文本内容');
        }
      } else if (service is EnhancedAiService) {
        rawContent = await service.chatWithNodeMultimodal(
          _aiConfig,
          contextSummary: bundle.textContext,
          history: priorHistory,
          userMessage: cleaned,
          images: bundle.images,
          requestStructuredProposal: requestStructuredProposal,
        );
      } else {
        rawContent = await service.chatWithNode(
          _aiConfig,
          contextSummary: bundle.textContext,
          history: priorHistory,
          userMessage: cleaned,
        );
      }

      final parsed = parseAiActionProposalFromReply(rawContent);
      final finalContent = parsed.cleanText.trim().isNotEmpty
          ? parsed.cleanText.trim()
          : rawContent;

      final assistantMsg = ChatMessage(
        id: 'msg_${MindMapController._uuid.v4().substring(0, 8)}',
        role: 'assistant',
        content: finalContent,
        createdAt: DateTime.now().toUtc(),
        reasoning: rawReasoning.isNotEmpty ? rawReasoning : null,
        modelName: modelName,
        attachedContextLabels: attachedLabels,
        actionProposal: parsed.proposal,
      );
      final updatedList = <ChatMessage>[
        ...priorHistory,
        userMsg,
        assistantMsg,
      ];
      // 无论用户是否已切走项目，始终写回到原项目专属的 chatKey，绝不污染新项目
      await _storage.saveNodeChat(
        NodeChatHistory(
          nodeId: chatKey,
          messages: updatedList,
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      if (!_disposed && _activeProject?.id == originProjectId) {
        _nodeChats[chatKey] = updatedList;
      }
      return assistantMsg;
    } catch (_) {
      if (!_disposed && _activeProject?.id == originProjectId) {
        _nodeChats[chatKey] = priorHistory;
      }
      rethrow;
    } finally {
      setNodeAiThinking(nodeId, false);
      _aiCancelTokens.remove(chatKey);
      _aiStreamingDrafts.remove(chatKey);
      _aiChatSendingKeys.remove(chatKey);
      _safeNotify();
    }
  }

  /// 重新生成指定节点对话的最后一条 AI 回复（若失败则自动恢复原历史）。
  Future<ChatMessage?> regenerateLastNodeChatReply(
    String nodeId, {
    AiContextScope? scope,
    Set<String>? excludedSourceIds,
    bool? fetchWebLinks,
    bool requestStructuredProposal = false,
    Map<String, AiExtractedSource>? memoryUploadedSources,
    AiDocumentReaderService? documentReader,
  }) async {
    final project = _activeProject;
    if (project == null) return null;
    final chatKey = MindMapController.chatStorageKey(project.id, nodeId);
    if (_aiChatSendingKeys.contains(chatKey)) return null;
    await ensureNodeChatLoaded(nodeId);
    final originalList =
        List<ChatMessage>.from(_nodeChats[chatKey] ?? const <ChatMessage>[]);
    if (originalList.isEmpty) return null;

    final trimmed = List<ChatMessage>.from(originalList);
    if (trimmed.last.role == 'assistant') {
      trimmed.removeLast();
    }
    if (trimmed.isEmpty || trimmed.last.role != 'user') return null;
    final prompt = trimmed.removeLast().content;

    _nodeChats[chatKey] = trimmed;
    _safeNotify();
    try {
      return await sendNodeChatMessage(
        nodeId,
        prompt,
        scope: scope,
        excludedSourceIds: excludedSourceIds,
        fetchWebLinks: fetchWebLinks,
        requestStructuredProposal: requestStructuredProposal,
        memoryUploadedSources: memoryUploadedSources,
        documentReader: documentReader,
      );
    } catch (_) {
      if (!_disposed && _activeProject?.id == project.id) {
        _nodeChats[chatKey] = originalList;
        _safeNotify();
      }
      rethrow;
    }
  }

  /// 编辑某条用户消息并截断其后续对话后重新发送（若失败则恢复原历史）。
  Future<ChatMessage?> editAndResendNodeChatMessage(
    String nodeId,
    String messageId,
    String newText, {
    AiContextScope? scope,
    Set<String>? excludedSourceIds,
    bool? fetchWebLinks,
    bool requestStructuredProposal = false,
    Map<String, AiExtractedSource>? memoryUploadedSources,
    AiDocumentReaderService? documentReader,
  }) async {
    final cleaned = newText.trim();
    if (cleaned.isEmpty) {
      throw const AiServiceException('请输入想讨论的问题');
    }
    final project = _activeProject;
    if (project == null) return null;
    final chatKey = MindMapController.chatStorageKey(project.id, nodeId);
    if (_aiChatSendingKeys.contains(chatKey)) return null;
    await ensureNodeChatLoaded(nodeId);
    final originalList =
        List<ChatMessage>.from(_nodeChats[chatKey] ?? const <ChatMessage>[]);
    final idx = originalList.indexWhere((m) => m.id == messageId);
    if (idx < 0) return null;

    _nodeChats[chatKey] = originalList.sublist(0, idx);
    _safeNotify();
    try {
      return await sendNodeChatMessage(
        nodeId,
        cleaned,
        scope: scope,
        excludedSourceIds: excludedSourceIds,
        fetchWebLinks: fetchWebLinks,
        requestStructuredProposal: requestStructuredProposal,
        memoryUploadedSources: memoryUploadedSources,
        documentReader: documentReader,
      );
    } catch (_) {
      if (!_disposed && _activeProject?.id == project.id) {
        _nodeChats[chatKey] = originalList;
        _safeNotify();
      }
      rethrow;
    }
  }

  /// 删除节点对话中的单条消息并同步更新持久化记录。
  Future<void> deleteNodeChatMessage(String nodeId, String messageId) async {
    final project = _activeProject;
    if (project == null) return;
    final chatKey = MindMapController.chatStorageKey(project.id, nodeId);
    await ensureNodeChatLoaded(nodeId);
    final current = _nodeChats[chatKey];
    if (current == null || current.isEmpty) return;
    final updated = current.where((m) => m.id != messageId).toList();
    if (updated.length == current.length) return;
    _nodeChats[chatKey] = updated;
    _safeNotify();
    try {
      if (updated.isEmpty) {
        await _storage.deleteNodeChat(chatKey);
      } else {
        await _storage.saveNodeChat(
          NodeChatHistory(
            nodeId: chatKey,
            messages: updated,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
      }
    } catch (_) {
      // 忽略落盘失败
    }
  }

  /// 将某条 AI 消息附带的结构化导图变更提案原子化应用到当前活动画布。
  /// 支持更新标题/备注/属性、新增子节点、移动已有节点、添加联系线/外框/概要；
  /// 若任意 `moveNodes` 非法（移动根节点、成环、未知节点或越界索引），整批安全中止且零部分写入，
  /// 并记录可读中止原因（可通过 [applyAiActionProposalWithResult] 或 [lastAiProposalFailureReason] 获取）；
  /// 任何新增子节点或结构/标注变更均自动进入待审阅状态，支持一键恢复 `preSnapshot`。
  int applyAiActionProposal(String nodeId, String messageId) {
    return applyAiActionProposalWithResult(nodeId, messageId).appliedCount;
  }

  /// 同 [applyAiActionProposal]，并返回包含成功条数与可读失败原因的 [AiProposalApplyResult]。
  AiProposalApplyResult applyAiActionProposalWithResult(
    String nodeId,
    String messageId,
  ) {
    _lastAiProposalFailureReason = null;

    AiProposalApplyResult abort(String reason) {
      _lastAiProposalFailureReason = reason;
      return AiProposalApplyResult(appliedCount: 0, failureReason: reason);
    }

    final project = _activeProject;
    final target = project?.nodes[nodeId];
    if (project == null || target == null) {
      return const AiProposalApplyResult(appliedCount: 0);
    }

    final chatKey = MindMapController.chatStorageKey(project.id, nodeId);
    final messages = _nodeChats[chatKey];
    if (messages == null || messages.isEmpty) {
      return const AiProposalApplyResult(appliedCount: 0);
    }

    final msgIdx = messages.indexWhere((m) => m.id == messageId);
    if (msgIdx < 0) return const AiProposalApplyResult(appliedCount: 0);
    final message = messages[msgIdx];
    final proposal = message.actionProposal;
    if (proposal == null || proposal.applied || !proposal.hasActions) {
      return const AiProposalApplyResult(appliedCount: 0);
    }

    final preSnapshot = project;
    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes);
    final updatedRelationships = List<MindRelationship>.from(
      project.relationships,
    );
    final updatedBoundaries = List<MindBoundary>.from(project.boundaries);
    var updatedSummaries = List<MindSummary>.from(project.summaries);

    // 1. 原子校验并执行 moveNodes（复用 _SheetEditBatch._move 的根/环/父/索引规则）
    final movedNodeIds = <String>{};
    final reparentedNodeIds = <String>{};
    for (final move in proposal.moveNodes) {
      final node = updatedNodes[move.nodeId];
      if (node == null) {
        return abort('提案已中止：待移动节点不存在（${move.nodeId}）');
      }
      if (node.id == project.rootNodeId || node.parentId == null) {
        return abort('提案已中止：根节点不允许被移动（${move.nodeId}）');
      }
      final oldParent = updatedNodes[node.parentId];
      final newParent = updatedNodes[move.targetParentId];
      if (newParent == null) {
        return abort('提案已中止：目标父节点不存在（${move.targetParentId}）');
      }
      if (oldParent == null || !oldParent.childrenIds.contains(node.id)) {
        return abort('提案已中止：待移动节点父子关系异常（${move.nodeId}）');
      }
      final same = oldParent.id == newParent.id;
      if (!same) {
        final visited = <String>{node.id};
        MindNode? cursor = newParent;
        while (cursor != null) {
          if (!visited.add(cursor.id)) {
            return abort(
              '提案已中止：禁止将节点移动到自身或其子节点下（成环：${move.nodeId} → ${move.targetParentId}）',
            );
          }
          cursor = updatedNodes[cursor.parentId];
        }
        if (newParent.childrenIds.contains(node.id)) {
          return abort('提案已中止：目标父节点已包含该节点（${move.nodeId}）');
        }
      }
      final previous = oldParent.childrenIds.indexOf(node.id);
      final siblings = List<String>.of(oldParent.childrenIds)
        ..removeAt(previous);
      final destination =
          same ? siblings : List<String>.of(newParent.childrenIds);
      final at = move.index ?? (same ? previous : destination.length);
      if (at < 0 || at > destination.length) {
        return abort(
          '提案已中止：目标插入位置索引越界（index=$at，允许范围 0..${destination.length}）',
        );
      }
      if (same && at == previous) continue;

      destination.insert(at, node.id);
      if (!same) {
        updatedNodes[oldParent.id] = oldParent.copyWith(
          childrenIds: siblings,
          updatedAt: now,
        );
      }
      updatedNodes[newParent.id] = newParent.copyWith(
        childrenIds: destination,
        updatedAt: now,
      );
      updatedNodes[node.id] = same
          ? node.copyWith(updatedAt: now)
          : node.copyWith(
              parentId: newParent.id,
              branchSide: null,
              freePosition: null,
              style: node.isFloating
                  ? node.style.copyWith(edgeStyle: null)
                  : node.style,
              updatedAt: now,
            );
      movedNodeIds.add(node.id);
      if (!same) {
        reparentedNodeIds.add(node.id);
      }
    }

    if (reparentedNodeIds.isNotEmpty) {
      updatedSummaries = _pruneSummariesForReparentedNodes(
        updatedSummaries,
        reparentedNodeIds,
      );
    }

    // 2. 应用目标节点标题/备注/属性更新及新增子节点
    var updatedTarget = updatedNodes[nodeId]!;
    var targetContentMutated = false;

    final nextTitle = proposal.updateTitle?.trim() ?? '';
    if (nextTitle.isNotEmpty) {
      updatedTarget = updatedTarget.copyWith(title: nextTitle, updatedAt: now);
      targetContentMutated = true;
    }

    final appendedNote = proposal.appendNote?.trim() ?? '';
    if (appendedNote.isNotEmpty) {
      final mergedNote = updatedTarget.note.trim().isEmpty
          ? appendedNote
          : '${updatedTarget.note.trimRight()}\n\n$appendedNote';
      updatedTarget = updatedTarget.copyWith(note: mergedNote, updatedAt: now);
      targetContentMutated = true;
    }

    if (proposal.upsertProps.isNotEmpty) {
      final mergedProps = Map<String, String>.from(updatedTarget.customProps)
        ..addAll(proposal.upsertProps);
      updatedTarget = updatedTarget.copyWith(
        customProps: mergedProps,
        updatedAt: now,
      );
      targetContentMutated = true;
    }

    final newTopIds = <String>[];
    final allInsertedIds = <String>{};

    String insertDraft(AiDraftNode draft, String pid) {
      final id = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      allInsertedIds.add(id);
      final childIds = <String>[];
      for (final child in draft.children) {
        if (child.title.trim().isEmpty) continue;
        childIds.add(insertDraft(child, id));
      }
      final rich = _buildRichContentFromDraft(draft);
      updatedNodes[id] = MindNode(
        id: id,
        parentId: pid,
        title: draft.title.isEmpty ? '新子任务' : draft.title,
        kind: rich.kind,
        payload: rich.payload,
        note: draft.note,
        isTask: draft.isTask,
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    for (final draft in proposal.addChildren) {
      if (draft.title.trim().isEmpty) continue;
      newTopIds.add(insertDraft(draft, nodeId));
    }
    if (newTopIds.isNotEmpty) {
      updatedTarget = updatedTarget.copyWith(
        isCollapsed: false,
        childrenIds: <String>[...updatedTarget.childrenIds, ...newTopIds],
        updatedAt: now,
      );
    }
    updatedNodes[nodeId] = updatedTarget;

    // 3. 校验并应用联系线、外框与概要（非法或自引用条目跳过而不破坏图结构）
    final addedRelationshipIds = <String>{};
    for (final rel in proposal.addRelationships) {
      if (rel.sourceNodeId == rel.targetNodeId) continue;
      if (!updatedNodes.containsKey(rel.sourceNodeId) ||
          !updatedNodes.containsKey(rel.targetNodeId)) {
        continue;
      }
      final id = 'rel_${MindMapController._uuid.v4().substring(0, 8)}';
      updatedRelationships.add(
        MindRelationship(
          id: id,
          sourceNodeId: rel.sourceNodeId,
          targetNodeId: rel.targetNodeId,
          label: rel.label.trim(),
          colorHex: rel.colorHex,
          dashed: rel.dashed,
        ),
      );
      addedRelationshipIds.add(id);
    }

    final addedBoundaryIds = <String>{};
    for (final bnd in proposal.addBoundary) {
      final valid = bnd.nodeIds
          .where((id) => updatedNodes.containsKey(id))
          .toSet()
          .toList();
      if (valid.isEmpty) continue;
      final id = 'bnd_${MindMapController._uuid.v4().substring(0, 8)}';
      updatedBoundaries.add(
        MindBoundary(
          id: id,
          nodeIds: valid,
          title: bnd.title.trim().isEmpty ? '外框分组' : bnd.title.trim(),
          colorHex: bnd.colorHex,
        ),
      );
      addedBoundaryIds.add(id);
    }

    final addedSummaryIds = <String>{};
    for (final sum in proposal.addSummary) {
      final requestedIds = sum.nodeIds.where((id) => id.isNotEmpty).toSet();
      if (requestedIds.isEmpty) continue;
      final resolvedNodes = <MindNode>[];
      var allValid = true;
      for (final id in requestedIds) {
        final node = updatedNodes[id];
        if (node == null || node.isRoot || node.parentId == null) {
          allValid = false;
          break;
        }
        resolvedNodes.add(node);
      }
      if (!allValid || resolvedNodes.isEmpty) continue;
      final parentId = resolvedNodes.first.parentId!;
      if (resolvedNodes.any((n) => n.parentId != parentId)) continue;
      final parent = updatedNodes[parentId];
      if (parent == null) continue;
      final orderedSiblings =
          parent.childrenIds.where(requestedIds.contains).toList();
      if (orderedSiblings.length != requestedIds.length) continue;
      final id = 'sum_${MindMapController._uuid.v4().substring(0, 8)}';
      updatedSummaries.add(
        MindSummary(
          id: id,
          parentId: parentId,
          childIds: orderedSiblings,
          title: sum.title.trim().isEmpty ? '概要' : sum.title.trim(),
          colorHex: sum.colorHex,
        ),
      );
      addedSummaryIds.add(id);
    }

    final hasStructuralOrAnnotationMutation = movedNodeIds.isNotEmpty ||
        addedRelationshipIds.isNotEmpty ||
        addedBoundaryIds.isNotEmpty ||
        addedSummaryIds.isNotEmpty;
    final didMutate = targetContentMutated ||
        allInsertedIds.isNotEmpty ||
        hasStructuralOrAnnotationMutation;
    if (!didMutate) {
      return const AiProposalApplyResult(appliedCount: 0);
    }

    // 标记该提案已应用并同步落盘
    final updatedMessages = List<ChatMessage>.from(messages);
    updatedMessages[msgIdx] = message.copyWith(
      actionProposal: proposal.copyWith(applied: true),
    );
    _nodeChats[chatKey] = updatedMessages;
    unawaited(
      _storage.saveNodeChat(
        NodeChatHistory(
          nodeId: chatKey,
          messages: updatedMessages,
          updatedAt: now,
        ),
      ),
    );

    if (allInsertedIds.isNotEmpty || hasStructuralOrAnnotationMutation) {
      final summary = proposal.summary.trim().isNotEmpty
          ? proposal.summary.trim()
          : (allInsertedIds.isNotEmpty
              ? 'AI 提案新增 ${allInsertedIds.length} 个节点'
              : 'AI 提案已应用结构/标注变更');
      _pendingAiReview = AiPendingReviewSession(
        projectId: project.id,
        sheetId: project.activeSheetId,
        parentNodeId: nodeId,
        summary: summary,
        pendingNodeIds: allInsertedIds,
        keptNodeIds: Set<String>.from(allInsertedIds),
        preSnapshot: preSnapshot,
        movedNodeIds: movedNodeIds,
        addedRelationshipIds: addedRelationshipIds,
        addedBoundaryIds: addedBoundaryIds,
        addedSummaryIds: addedSummaryIds,
      );
    }

    _commitMutation(
      project.copyWith(
        nodes: updatedNodes,
        relationships: updatedRelationships,
        boundaries: updatedBoundaries,
        summaries: updatedSummaries,
        updatedAt: now,
      ),
    );
    final appliedCount = newTopIds.length +
        movedNodeIds.length +
        addedRelationshipIds.length +
        addedBoundaryIds.length +
        addedSummaryIds.length;
    return AiProposalApplyResult(
      appliedCount: appliedCount > 0 ? appliedCount : 1,
    );
  }

  /// 清空某个节点的 AI 对话记录并移除存储文件。
  Future<void> clearNodeChat(String nodeId) async {
    final project = _activeProject;
    if (project == null) return;
    final chatKey = MindMapController.chatStorageKey(project.id, nodeId);
    _nodeChats[chatKey] = <ChatMessage>[];
    _loadedChatKeys.add(chatKey);
    _safeNotify();
    try {
      await _storage.deleteNodeChat(chatKey);
    } catch (_) {
      // 忽略落盘失败
    }
  }

  /// 汇总所有本地项目中标记了「核心交付物 ★」的节点（当前活动项目直接读取内存最新状态）。
  Future<List<DeliverableSummaryItem>> loadAllProjectsDeliverables() async {
    final result = <DeliverableSummaryItem>[];
    final seenProjectIds = <String>{};

    void collectFromProject(MindMapProject project) {
      if (!seenProjectIds.add(project.id)) return;
      for (final sheet in project.resolvedSheets) {
        for (final node in sheet.nodes.values) {
          if (!node.isDeliverable) continue;
          final pathTitles = <String>[];
          var cursor = node;
          var guard = 0;
          while (guard++ < 32) {
            pathTitles.insert(0, extractPlainFirstLine(cursor.title));
            final pid = cursor.parentId;
            if (pid == null) break;
            final parent = sheet.nodes[pid];
            if (parent == null) break;
            cursor = parent;
          }
          result.add(
            DeliverableSummaryItem(
              projectId: project.id,
              projectName: project.name,
              projectProps: project.customProps,
              nodeId: node.id,
              nodeTitle: extractPlainFirstLine(node.title),
              pathTitles: pathTitles,
              note: node.note,
              isTask: node.isTask,
              isDone: node.isDone,
              dueDate: node.dueDate,
              customProps: node.customProps,
              attachments: node.attachments,
              updatedAt: node.updatedAt,
            ),
          );
        }
      }
    }

    if (_activeProject != null) {
      collectFromProject(_activeProject!);
    }
    for (final summary in projects) {
      if (seenProjectIds.contains(summary.id)) continue;
      final cached = _nonActiveDeliverablesCache[summary.id];
      if (cached != null && cached.updatedAt == summary.updatedAt) {
        seenProjectIds.add(summary.id);
        result.addAll(cached.items);
        continue;
      }
      final loaded = await _storage.loadProject(summary.id);
      if (loaded != null) {
        final beforeLen = result.length;
        collectFromProject(loaded);
        _nonActiveDeliverablesCache[summary.id] = (
          updatedAt: summary.updatedAt,
          items: List<DeliverableSummaryItem>.unmodifiable(
            result.sublist(beforeLen),
          ),
        );
      }
    }

    result.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return result;
  }

  /// 将选中的跨项目核心交付物整理成结构化 Markdown 摘要（无须 API Key 即可一键导出/复制）。
  String buildDeliverablesMarkdownDigest(List<DeliverableSummaryItem> items) {
    if (items.isEmpty) return '';
    final byProject = <String, List<DeliverableSummaryItem>>{};
    for (final item in items) {
      byProject
          .putIfAbsent(item.projectName, () => <DeliverableSummaryItem>[])
          .add(item);
    }

    final buffer = StringBuffer()
      ..writeln('# 跨项目核心交付物汇总')
      ..writeln();

    for (final entry in byProject.entries) {
      final first = entry.value.first;
      buffer.writeln('## ${entry.key}');
      if (first.projectProps.isNotEmpty) {
        final props = first.projectProps.entries
            .map((e) => '${e.key}：${e.value}')
            .join(' | ');
        buffer.writeln('> 项目属性：$props');
      }
      buffer.writeln();
      for (final item in entry.value) {
        final statusTag = item.isTask
            ? (item.isDone ? '[已完成] ' : '[进行中] ')
            : '';
        buffer.writeln('- ★ $statusTag**${item.nodeTitle}**');
        if (item.pathTitles.length > 1) {
          buffer.writeln('  - 路径：${item.pathTitles.join(' > ')}');
        }
        if (item.dueDate != null && item.dueDate!.trim().isNotEmpty) {
          buffer.writeln('  - 节点日期：${item.dueDate!.trim()}');
        }
        if (item.customProps.isNotEmpty) {
          final kv = item.customProps.entries
              .map((e) => '${e.key}: ${e.value}')
              .join('；');
          buffer.writeln('  - 自定义属性：$kv');
        }
        if (item.note.trim().isNotEmpty) {
          final clipped = item.note.trim().replaceAll('\n', ' ');
          buffer.writeln('  - 备注：$clipped');
        }
        if (item.attachments.isNotEmpty) {
          final names = item.attachments.map((a) => a.name).join('、');
          buffer.writeln('  - 交付证据：$names');
        }
      }
      buffer.writeln();
    }
    return buffer.toString().trim();
  }

  /// 调用内置 AI，将选中的跨项目核心交付物提炼为结构化 STAR 复盘或简历亮点。
  Future<String> generateDeliverablesStarSummary({
    required List<DeliverableSummaryItem> items,
    required String styleLabel,
    String? customFocus,
  }) async {
    final digest = buildDeliverablesMarkdownDigest(items);
    if (digest.isEmpty) {
      throw const AiServiceException('请至少选择 1 个核心交付物');
    }
    return _aiService.generateStarSummary(
      _aiConfig,
      deliverablesContext: digest,
      styleLabel: styleLabel,
      customFocus: customFocus,
    );
  }
}
