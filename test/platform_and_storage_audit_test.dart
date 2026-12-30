import 'dart:convert';
import 'dart:io';

import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/ai_service.dart';
import 'package:exmind/services/attachment_service_io.dart';
import 'package:exmind/services/harness_bridge_service.dart';
import 'package:exmind/services/harness_bridge_service_io.dart';
import 'package:exmind/storage/local_storage_io.dart';
import 'package:exmind/storage/local_storage_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _SpyHttpClient extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw UnimplementedError();
  }

  @override
  void close() {
    closed = true;
    super.close();
  }
}

void main() {
  group('Windows 附件打开与资源管理器定位命令测试', () {
    test('打开命令使用 -FilePath \$env:EXMIND_TARGET 且不再使用 -LiteralPath', () {
      expect(
        IoAttachmentService.windowsOpenCommand,
        r'Start-Process -FilePath $env:EXMIND_TARGET',
      );
      expect(
        IoAttachmentService.windowsOpenCommand,
        isNot(contains('-LiteralPath')),
      );
    });

    test('资源管理器定位命令通过环境变量传参并为含逗号路径加引号', () {
      final fileScript =
          IoAttachmentService.buildWindowsRevealScript(isFile: true);
      expect(fileScript, contains(r'$env:EXMIND_TARGET'));
      expect(fileScript, contains(r'''('/select,"' + $env:EXMIND_TARGET + '"')'''));

      final dirScript =
          IoAttachmentService.buildWindowsRevealScript(isFile: false);
      expect(dirScript, contains(r'$env:EXMIND_TARGET'));
      expect(dirScript, contains(r'''('"' + $env:EXMIND_TARGET + '"')'''));
    });
  });

  group('HarnessBridgeService 校验与终端命令确认解析', () {
    test('isValidCodexSessionId 放行合法 ID 并拦截注入字符', () {
      expect(HarnessBridgeService.isValidCodexSessionId('codex-8842'), true);
      expect(
        HarnessBridgeService.isValidCodexSessionId('  sess_01.a:b-9  '),
        true,
      );
      expect(HarnessBridgeService.isValidCodexSessionId(''), false);
      expect(HarnessBridgeService.isValidCodexSessionId('   '), false);
      expect(
        HarnessBridgeService.isValidCodexSessionId('abc; calc.exe'),
        false,
      );
      expect(
        HarnessBridgeService.isValidCodexSessionId('abc && whoami'),
        false,
      );
      expect(
        HarnessBridgeService.isValidCodexSessionId(r'$(calc)'),
        false,
      );
    });

    test('resolveTerminalCommandForConfirm 区分直连 URI 与终端命令', () {
      final directUriBinding = HarnessBinding(
        harnessName: 'Antigravity',
        sessionId: 'ag-1',
        resumeCommand: 'antigravity://chat/12345',
        updatedAt: DateTime.utc(2026, 12, 24),
      );
      expect(
        HarnessBridgeService.resolveTerminalCommandForConfirm(directUriBinding),
        isNull,
      );

      final explicitCmdBinding = HarnessBinding(
        harnessName: 'Custom CLI',
        sessionId: 'c-1',
        resumeCommand: 'custom-agent --resume c-1',
        updatedAt: DateTime.utc(2026, 12, 24),
      );
      expect(
        HarnessBridgeService.resolveTerminalCommandForConfirm(
          explicitCmdBinding,
        ),
        'custom-agent --resume c-1',
      );

      final validCodexBinding = HarnessBinding(
        harnessName: 'Codex CLI',
        sessionId: 'codex-9981',
        updatedAt: DateTime.utc(2026, 12, 24),
      );
      expect(
        HarnessBridgeService.resolveTerminalCommandForConfirm(
          validCodexBinding,
        ),
        'codex resume codex-9981',
      );

      final injectedCodexBinding = HarnessBinding(
        harnessName: 'Codex CLI',
        sessionId: 'abc; calc.exe',
        updatedAt: DateTime.utc(2026, 12, 24),
      );
      expect(
        HarnessBridgeService.resolveTerminalCommandForConfirm(
          injectedCodexBinding,
        ),
        isNull,
      );
    });

    test('jumpBackToSession 拒绝非法 Codex sessionId', () async {
      final service = IoHarnessBridgeService();
      final result = await service.jumpBackToSession(
        HarnessBinding(
          harnessName: 'Codex CLI',
          sessionId: 'abc; calc.exe',
          updatedAt: DateTime.utc(2026, 12, 24),
        ),
      );
      expect(result.success, false);
      expect(result.message, contains('非法字符'));
    });

    test('本地 HTTP 服务拒绝超过 2 MB 的 /mcp 与 /api/hook/report 请求并返回 413', () async {
      final service = IoHarnessBridgeService();
      var unbindCalled = false;
      final callbacks = HarnessBridgeCallbacks(
        listProjects: () => <String, dynamic>{'ok': true},
        getNodeContext: (_) => <String, dynamic>{'ok': true},
        bindSession: (_) => <String, dynamic>{'ok': true},
        unbindSession: (_) {
          unbindCalled = true;
          return <String, dynamic>{'ok': true};
        },
        updateTodos: (_) => <String, dynamic>{'ok': true},
        reportResult: (_) => <String, dynamic>{'ok': true},
        addChildNodes: (_) => <String, dynamic>{'ok': true},
      );

      await service.start(port: 0, callbacks: callbacks);
      addTearDown(service.stop);
      expect(service.state, HarnessServerState.running);

      final client = http.Client();
      addTearDown(client.close);

      final oversizedPayload = jsonEncode(<String, dynamic>{
        'status': 'done',
        'summary': 'x' * (2 * 1024 * 1024 + 128),
      });

      final authJsonHeaders = <String, String>{
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${service.authToken}',
      };
      final authHeaders = <String, String>{
        'Authorization': 'Bearer ${service.authToken}',
      };

      final mcpRes = await client.post(
        Uri.parse(service.mcpEndpointUrl),
        headers: authJsonHeaders,
        body: oversizedPayload,
      );
      expect(mcpRes.statusCode, HttpStatus.requestEntityTooLarge);
      final mcpJson = jsonDecode(mcpRes.body) as Map<String, dynamic>;
      expect(mcpJson['ok'], false);
      expect(mcpJson['error'], 'Request body exceeds 2 MB limit');

      final hookRes = await client.post(
        Uri.parse('${service.hookBaseUrl}/report'),
        headers: authJsonHeaders,
        body: oversizedPayload,
      );
      expect(hookRes.statusCode, HttpStatus.requestEntityTooLarge);
      final hookJson = jsonDecode(hookRes.body) as Map<String, dynamic>;
      expect(hookJson['ok'], false);
      expect(hookJson['error'], 'Request body exceeds 2 MB limit');

      // /api/hook/unbind 允许空请求体
      final unbindRes = await client.post(
        Uri.parse('${service.hookBaseUrl}/unbind'),
        headers: authHeaders,
      );
      expect(unbindRes.statusCode, HttpStatus.ok);
      expect(unbindCalled, true);
    });
  });

  group('IoProjectStorageRepository 容灾恢复与对话清理测试', () {
    late Directory tempDir;
    late IoProjectStorageRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('exmind_audit_io_');
      repo = IoProjectStorageRepository(rootDir: tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('index.json 损坏时备份为 .corrupt.<us> 并从 projects/*.json 自动重建', () async {
      final p1 = MindMapProject.createEmpty(id: 'proj_a', name: '项目 A').copyWith(
        updatedAt: DateTime.utc(2026, 12, 20),
      );
      final p2 = MindMapProject.createStarter(id: 'proj_b').copyWith(
        updatedAt: DateTime.utc(2026, 12, 24),
      );
      await repo.saveProject(p1);
      await repo.saveProject(p2);

      final indexFile = File('${tempDir.path}${Platform.pathSeparator}index.json');
      await indexFile.writeAsString('{corrupt json!!!');

      final rebuilt = await repo.loadIndex();
      expect(rebuilt.projects.length, 2);
      expect(rebuilt.projects.first.id, 'proj_b');
      expect(rebuilt.lastActiveProjectId, 'proj_b');

      final rootEntries = tempDir
          .listSync()
          .map((e) => e.path.split(Platform.pathSeparator).last)
          .toList();
      expect(
        rootEntries.any((name) => name.startsWith('index.json.corrupt.')),
        true,
      );
    });

    test('index.json 缺失但存在 projects/*.json 时自动扫描重建索引', () async {
      final p1 = MindMapProject.createEmpty(id: 'proj_only', name: '孤立项目');
      await repo.saveProject(p1);

      final indexFile = File('${tempDir.path}${Platform.pathSeparator}index.json');
      expect(await indexFile.exists(), false);

      final rebuilt = await repo.loadIndex();
      expect(rebuilt.projects.length, 1);
      expect(rebuilt.projects.single.id, 'proj_only');
      expect(rebuilt.lastActiveProjectId, 'proj_only');
    });

    test('目标文件缺失时自动从最新 .bak 恢复', () async {
      final projectsDir =
          Directory('${tempDir.path}${Platform.pathSeparator}projects');
      await projectsDir.create(recursive: true);

      final oldProj = MindMapProject.createEmpty(id: 'proj_bak', name: '旧版本');
      final newProj = MindMapProject.createEmpty(id: 'proj_bak', name: '新版本');

      final oldBak = File(
        '${projectsDir.path}${Platform.pathSeparator}proj_bak.json.1000.1.bak',
      );
      final newBak = File(
        '${projectsDir.path}${Platform.pathSeparator}proj_bak.json.2000.2.bak',
      );
      await oldBak.writeAsString(jsonEncode(oldProj.toJson()));
      await newBak.writeAsString(jsonEncode(newProj.toJson()));

      final loaded = await repo.loadProject('proj_bak');
      expect(loaded, isNotNull);
      expect(loaded!.name, '新版本');
      expect(
        await File(
          '${projectsDir.path}${Platform.pathSeparator}proj_bak.json',
        ).exists(),
        true,
      );
    });

    test('deleteNodeChat 与 deleteProjectChats 精准清理且不误删其他项目或遗留 root', () async {
      NodeChatHistory chat(String key) => NodeChatHistory(
            nodeId: key,
            messages: <ChatMessage>[
              ChatMessage(
                id: 'm1',
                role: 'user',
                content: 'hello',
                createdAt: DateTime.utc(2026, 12, 24),
              ),
            ],
          );

      await repo.saveNodeChat(chat('proj1__root'));
      await repo.saveNodeChat(chat('proj1__n1'));
      await repo.saveNodeChat(chat('proj2__root'));
      await repo.saveNodeChat(chat('legacy_n1'));
      await repo.saveNodeChat(chat('root'));
      await repo.saveNodeChat(chat('single_del'));

      await repo.deleteNodeChat('single_del');
      expect(await repo.loadNodeChat('single_del'), isNull);

      await repo.deleteProjectChats('proj1', const <String>['root', 'legacy_n1']);

      expect(await repo.loadNodeChat('proj1__root'), isNull);
      expect(await repo.loadNodeChat('proj1__n1'), isNull);
      expect(await repo.loadNodeChat('legacy_n1'), isNull);
      expect(await repo.loadNodeChat('proj2__root'), isNotNull);
      expect(await repo.loadNodeChat('root'), isNotNull);
    });
  });

  group('WebProjectStorageRepository 存储与清理测试', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('支持项目与对话读写及 deleteProjectChats 清理', () async {
      final repo = WebProjectStorageRepository();
      final project = MindMapProject.createStarter(id: 'web_p1');
      final index = ProjectIndex(
        lastActiveProjectId: project.id,
        projects: <ProjectSummary>[
          ProjectSummary(
            id: project.id,
            name: project.name,
            updatedAt: project.updatedAt,
            nodeCount: project.nodes.length,
          ),
        ],
      );

      await repo.saveProject(project);
      await repo.saveIndex(index);

      expect((await repo.loadIndex()).projects.single.id, 'web_p1');
      expect((await repo.loadProject('web_p1'))?.name, project.name);

      NodeChatHistory chat(String key) => NodeChatHistory(
            nodeId: key,
            messages: <ChatMessage>[
              ChatMessage(
                id: 'm1',
                role: 'user',
                content: 'msg',
                createdAt: DateTime.utc(2026, 12, 24),
              ),
            ],
          );

      await repo.saveNodeChat(chat('web_p1__root'));
      await repo.saveNodeChat(chat('web_p1__n1'));
      await repo.saveNodeChat(chat('web_p2__root'));
      await repo.saveNodeChat(chat('legacy_node'));
      await repo.saveNodeChat(chat('root'));
      await repo.saveNodeChat(chat('one_off'));

      await repo.deleteNodeChat('one_off');
      expect(await repo.loadNodeChat('one_off'), isNull);

      await repo.deleteProjectChats(
        'web_p1',
        const <String>['root', 'legacy_node'],
      );
      expect(await repo.loadNodeChat('web_p1__root'), isNull);
      expect(await repo.loadNodeChat('web_p1__n1'), isNull);
      expect(await repo.loadNodeChat('legacy_node'), isNull);
      expect(await repo.loadNodeChat('web_p2__root'), isNotNull);
      expect(await repo.loadNodeChat('root'), isNotNull);

      await repo.deleteProject('web_p1');
      expect(await repo.loadProject('web_p1'), isNull);
    });
  });

  group('HttpAiService.close 与 MindMapProject 任务进度一致性测试', () {
    test('HttpAiService.close 仅关闭自有 client，不关闭外部注入 client', () {
      final externalClient = _SpyHttpClient();
      final serviceWithExternal = HttpAiService(client: externalClient);
      serviceWithExternal.close();
      expect(externalClient.closed, false);
      externalClient.close();

      final ownedService = HttpAiService();
      expect(ownedService.close, returnsNormally);
    });

    test('computeAllTaskProgress 与 computeTaskProgress 返回完全一致结果', () {
      final project = MindMapProject.createStarter();
      final all = project.computeAllTaskProgress();
      for (final nodeId in project.nodes.keys) {
        final single = project.computeTaskProgress(nodeId);
        expect(all[nodeId]?.done, single.done);
        expect(all[nodeId]?.total, single.total);
      }
      final missing = project.computeTaskProgress('missing_id');
      expect(missing.done, 0);
      expect(missing.total, 0);
    });
  });
}
