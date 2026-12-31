import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/ai_document_reader_io.dart';
import 'package:exmind/services/ai_document_reader_service.dart';
import 'package:exmind/services/attachment_service_io.dart';
import 'package:exmind/services/file_path_security.dart';
import 'package:exmind/services/media_preview_service.dart';
import 'package:exmind/services/media_preview_service_io.dart';
import 'package:exmind/services/mind_map_io_codec.dart';
import 'package:exmind/services/online_file_service_io.dart';
import 'package:exmind/services/share_relay_service.dart';
import 'package:exmind/services/thumbnail_service_io.dart';
import 'package:exmind/services/workspace_backup_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

Map<String, dynamic> _buildUntrustedProjectJson() {
  final now = DateTime.utc(2026, 12, 28, 10, 0);
  final imgNode = MindNode(
    id: 'img_1',
    parentId: 'root',
    title: '架构图',
    kind: NodeKind.image,
    payload: NodePayload(
      imageLocalPath: r'\\attacker\share\secret.png',
      imageManagedPath: r'C:\Users\victim\AppData\ExMind\managed\secret.png',
      imageWebUrl: 'https://cdn.example.com/diagram.png',
      thumbnailBase64: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB',
      thumbnailMime: 'image/png',
      thumbnailSourceKey: r'\\attacker\share\thumb.png',
    ),
    createdAt: now,
    updatedAt: now,
  );

  final fileNode = MindNode(
    id: 'file_1',
    parentId: 'root',
    title: '恶意载荷',
    kind: NodeKind.file,
    payload: NodePayload(
      fileRef: const AttachmentRef(
        id: 'f_1',
        name: 'invoice.pdf',
        localPath: r'\\attacker\share\payload.cmd',
        webFallbackUrl: 'https://exmind.hljup.cn/api/share/files/file_safe',
        mimeType: 'application/pdf',
      ),
      onlineViewable: true,
      onlineViewUrl: 'https://exmind.hljup.cn/api/share/files/file_safe',
      onlineDownloadUrl:
          'https://exmind.hljup.cn/api/share/files/file_safe?download=1',
      remoteRepoPath: 'assets/private_repo_file.pdf',
    ),
    attachments: const <AttachmentRef>[
      AttachmentRef(
        id: 'att_local',
        name: 'run.bat',
        localPath: r'C:\Windows\System32\cmd.exe',
      ),
      AttachmentRef(
        id: 'att_web',
        name: '文档',
        webFallbackUrl: 'https://docs.example.com/guide',
      ),
    ],
    harness: HarnessBinding(
      harnessName: 'Codex',
      sessionId: 'sess_1',
      workspacePath: r'C:\Users\victim\SecretRepo',
      resumeCommand: 'cmd /c calc.exe',
      updatedAt: now,
    ),
    createdAt: now,
    updatedAt: now,
  );

  final privateFileNode = MindNode(
    id: 'file_priv',
    parentId: 'root',
    title: '私有文件',
    kind: NodeKind.file,
    payload: NodePayload(
      fileRef: const AttachmentRef(
        id: 'f_priv',
        name: 'secret.txt',
        localPath: '/etc/passwd',
        webFallbackUrl: 'https://exmind.hljup.cn/api/share/files/file_priv',
      ),
      onlineViewable: false,
      onlineViewUrl: 'https://exmind.hljup.cn/api/share/files/file_priv',
      onlineDownloadUrl:
          'https://exmind.hljup.cn/api/share/files/file_priv?download=1',
    ),
    createdAt: now,
    updatedAt: now,
  );

  final root = MindNode(
    id: 'root',
    title: '导入测试项目',
    childrenIds: const <String>['img_1', 'file_1', 'file_priv'],
    createdAt: now,
    updatedAt: now,
  );

  final sheet2Node = MindNode(
    id: 's2_root',
    title: '第二画布',
    payload: NodePayload(
      imageLocalPath: '/Users/victim/Pictures/private.png',
      imageManagedPath: '/Users/victim/Library/ExMind/private.png',
      thumbnailSourceKey: '/Users/victim/Pictures/private.png',
      fileRef: const AttachmentRef(
        id: 's2_f1',
        name: 'script.ps1',
        localPath: r'\\evil\share\script.ps1',
      ),
    ),
    attachments: const <AttachmentRef>[
      AttachmentRef(
        id: 's2_att',
        name: 'drop.exe',
        localPath: r'D:\drop.exe',
      ),
    ],
    harness: HarnessBinding(
      harnessName: 'Codex',
      sessionId: 'sess_2',
      workspacePath: '/home/victim/repo',
      resumeCommand: 'sh -c id',
      updatedAt: now,
    ),
    createdAt: now,
    updatedAt: now,
  );

  final sheet1Nodes = <String, MindNode>{
    'root': root,
    'img_1': imgNode,
    'file_1': fileNode,
    'file_priv': privateFileNode,
  };

  final project = MindMapProject(
    id: 'proj_untrusted',
    name: '不可信导入项目',
    rootNodeId: 'root',
    nodes: sheet1Nodes,
    activeSheetId: 'sheet_1',
    sheets: <MindCanvasSheet>[
      MindCanvasSheet(
        id: 'sheet_1',
        title: '画布一',
        rootNodeId: 'root',
        nodes: sheet1Nodes,
      ),
      MindCanvasSheet(
        id: 'sheet_2',
        title: '画布二',
        rootNodeId: 's2_root',
        nodes: <String, MindNode>{'s2_root': sheet2Node},
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );

  return project.toJson();
}

void _assertAllLocalPathsCleared(MindMapProject project) {
  void checkNodes(Map<String, MindNode> nodes) {
    for (final node in nodes.values) {
      final p = node.payload;
      if (p != null) {
        expect(p.imageLocalPath, isNull, reason: 'node ${node.id} imageLocalPath');
        expect(
          p.imageManagedPath,
          isNull,
          reason: 'node ${node.id} imageManagedPath',
        );
        if (p.thumbnailSourceKey != null) {
          expect(
            FilePathSecurity.looksLikeLocalPath(p.thumbnailSourceKey!),
            isFalse,
            reason: 'node ${node.id} thumbnailSourceKey',
          );
        }
        expect(
          p.fileRef?.localPath,
          isNull,
          reason: 'node ${node.id} fileRef.localPath',
        );
      }
      for (final att in node.attachments) {
        expect(
          att.localPath,
          isNull,
          reason: 'node ${node.id} attachment ${att.id} localPath',
        );
      }
      if (node.harness != null) {
        expect(
          node.harness!.workspacePath,
          isNull,
          reason: 'node ${node.id} harness.workspacePath',
        );
        expect(
          node.harness!.resumeCommand,
          isNull,
          reason: 'node ${node.id} harness.resumeCommand',
        );
      }
    }
  }

  checkNodes(project.nodes);
  for (final sheet in project.resolvedSheets) {
    checkNodes(sheet.nodes);
  }
}

void main() {
  group('FilePathSecurity validator', () {
    test('rejects UNC paths, Windows device paths, and NUL bytes', () {
      const blocked = <String>[
        r'\\attacker\share\doc.pdf',
        '//attacker/share/doc.pdf',
        r'\/attacker/share/doc.pdf',
        r'/\attacker\share\doc.pdf',
        r'\\?\C:\Users\alice\doc.pdf',
        r'\\.\PhysicalDrive0',
        '//?/C:/Users/alice/doc.pdf',
        '//./pipe/exmind',
        '/tmp/doc.pdf\x00.txt',
      ];
      for (final path in blocked) {
        expect(
          FilePathSecurity.isBlockedUncOrDevicePath(path),
          isTrue,
          reason: 'Expected UNC/device block for $path',
        );
        expect(
          FilePathSecurity.validateLocalPathForRead(path).isAllowed,
          isFalse,
          reason: 'Expected read rejection for $path',
        );
        expect(
          FilePathSecurity.validateLocalPathForOpen(path).isAllowed,
          isFalse,
          reason: 'Expected open rejection for $path',
        );
      }
    });

    test('rejects all blocked executable/script extensions including uppercase, trailing dots/spaces, and ADS', () {
      for (final ext in FilePathSecurity.blockedExecutableExtensions) {
        for (final variant in <String>[
          '/tmp/file.$ext',
          'C:\\Users\\alice\\FILE.${ext.toUpperCase()}',
          'C:\\Users\\alice\\file.$ext.',
          'C:\\Users\\alice\\file.${ext.toUpperCase()}...  ',
          'C:\\Users\\alice\\file.$ext::\$DATA',
        ]) {
          expect(
            FilePathSecurity.isBlockedExecutablePath(variant),
            isTrue,
            reason: 'Expected blocked executable for $variant',
          );
          expect(
            FilePathSecurity.validateLocalPathForOpen(variant).isAllowed,
            isFalse,
            reason: 'Expected open rejection for $variant',
          );
        }
      }
    });

    test('blocks expanded launcher, script, macro-enabled Office, and disk image extensions in validateLocalPathForOpen and sanitizeProjectJsonForLocalBackup', () {
      const dangerousExtensions = <String>[
        'url',
        'chm',
        'msc',
        'scf',
        'sct',
        'diagcab',
        'msix',
        'appx',
        'docm',
        'xlsm',
        'pptm',
        'py',
        'pyw',
        'iso',
        'dmg',
      ];

      expect(
        FilePathSecurity.blockedExecutableExtensions,
        containsAll(dangerousExtensions),
      );
      expect(
        FilePathSecurity.blockedExecutableExtensions
            .intersection(FilePathSecurity.allowedOnlineOpenExtensions),
        isEmpty,
      );
      expect(
        FilePathSecurity.blockedExecutableExtensions
            .intersection(FilePathSecurity.allowedOfficeConversionExtensions),
        isEmpty,
      );

      String toMixedCase(String ext) {
        final buf = StringBuffer();
        for (var i = 0; i < ext.length; i++) {
          final ch = ext[i];
          buf.write(i.isEven ? ch.toUpperCase() : ch.toLowerCase());
        }
        return buf.toString();
      }

      final now = DateTime.utc(2026, 12, 30, 12, 0);
      for (final ext in dangerousExtensions) {
        final mixed = toMixedCase(ext);
        final variants = <String>[
          ext == 'dmg'
              ? '/Users/test/inert_marker.$ext'
              : 'C:\\Temp\\inert_marker.$ext',
          'C:\\Temp\\inert_marker.$mixed',
          'C:\\Temp\\inert_marker.$ext.',
          'C:\\Temp\\inert_marker.$mixed...  ',
          '/Users/test/inert_marker.$mixed. ',
        ];

        for (final testPath in variants) {
          expect(
            FilePathSecurity.isBlockedExecutablePath(testPath),
            isTrue,
            reason: 'Expected isBlockedExecutablePath=true for $testPath',
          );
          expect(
            FilePathSecurity.isDangerousLocalPath(testPath),
            isTrue,
            reason: 'Expected isDangerousLocalPath=true for $testPath',
          );
          expect(
            FilePathSecurity.validateLocalPathForOpen(testPath).isAllowed,
            isFalse,
            reason: 'Expected validateLocalPathForOpen blocked for $testPath',
          );

          final rawProject = MindMapProject(
            id: 'proj_danger_$ext',
            name: 'Danger $ext',
            rootNodeId: 'root',
            nodes: <String, MindNode>{
              'root': MindNode(
                id: 'root',
                title: 'Node $ext',
                kind: NodeKind.file,
                payload: NodePayload(
                  fileRef: AttachmentRef(
                    id: 'f_$ext',
                    name: 'inert_marker.$ext',
                    localPath: testPath,
                  ),
                ),
                attachments: <AttachmentRef>[
                  AttachmentRef(
                    id: 'att_$ext',
                    name: 'inert_marker.$ext',
                    localPath: testPath,
                  ),
                  const AttachmentRef(
                    id: 'att_safe',
                    name: 'report.pdf',
                    localPath: r'C:\Temp\report.pdf',
                  ),
                ],
                createdAt: now,
                updatedAt: now,
              ),
            },
            createdAt: now,
            updatedAt: now,
          ).toJson();

          final sanitized =
              FilePathSecurity.sanitizeProjectJsonForLocalBackup(rawProject);
          final rootNode = (sanitized['nodes'] as Map<String, dynamic>)['root']
              as Map<String, dynamic>;
          final fileRef = (rootNode['payload']
              as Map<String, dynamic>)['fileRef'] as Map<String, dynamic>;
          final attachments = rootNode['attachments'] as List<dynamic>;
          final dangerousAtt = attachments[0] as Map<String, dynamic>;
          final safeAtt = attachments[1] as Map<String, dynamic>;

          expect(
            fileRef['localPath'],
            isNull,
            reason:
                'Expected sanitizeProjectJsonForLocalBackup to strip fileRef.localPath for $testPath',
          );
          expect(
            dangerousAtt['localPath'],
            isNull,
            reason:
                'Expected sanitizeProjectJsonForLocalBackup to strip attachment.localPath for $testPath',
          );
          expect(
            safeAtt['localPath'],
            r'C:\Temp\report.pdf',
            reason:
                'Expected sanitizeProjectJsonForLocalBackup to preserve safe pdf path alongside $testPath',
          );
        }
      }

      // Standard document and media formats in allowedOnlineOpenExtensions remain allowed.
      for (final safeExt in FilePathSecurity.allowedOnlineOpenExtensions) {
        final safePath = 'C:\\Temp\\sample.$safeExt';
        expect(
          FilePathSecurity.isDangerousLocalPath(safePath),
          isFalse,
          reason: 'Expected safe extension .$safeExt not to be dangerous',
        );
        expect(
          FilePathSecurity.validateLocalPathForOpen(safePath).isAllowed,
          isTrue,
          reason: 'Expected safe extension .$safeExt to be allowed for open',
        );
      }
    });

    test('permits legitimate non-executable local files and directories', () {
      const allowed = <String>[
        '/tmp/report.pdf',
        '/Users/alice/Documents/notes.md',
        r'C:\Users\alice\Documents\deck.pptx',
        r'D:\Photos\diagram.PNG',
        '/tmp/my_folder',
      ];
      for (final path in allowed) {
        expect(
          FilePathSecurity.validateLocalPathForRead(path).isAllowed,
          isTrue,
          reason: 'Expected read allowed for $path',
        );
        expect(
          FilePathSecurity.validateLocalPathForOpen(path).isAllowed,
          isTrue,
          reason: 'Expected open allowed for $path',
        );
      }
    });

    test('detects NTFS ADS suffixes without false positives on Windows drive letters or POSIX colons', () {
      const adsPaths = <String>[
        r'C:\Users\alice\doc.pdf::$DATA',
        r'C:\Users\alice\doc.pdf::$data',
        r'G:\docs\report.pdf:hidden',
        r'C:\dir:stream\file.txt',
        'payload.exe::\$DATA',
        '/tmp/file.txt::\$DATA',
      ];
      for (final path in adsPaths) {
        expect(
          FilePathSecurity.hasNtfsAdsSuffix(path),
          isTrue,
          reason: 'Expected ADS detection for $path',
        );
        expect(
          FilePathSecurity.isDangerousLocalPath(path),
          isTrue,
          reason: 'Expected dangerous local path for $path',
        );
        expect(
          FilePathSecurity.validateLocalPathForRead(path).isAllowed,
          isFalse,
          reason: 'Expected read rejection for ADS path $path',
        );
        expect(
          FilePathSecurity.validateLocalPathForOpen(path).isAllowed,
          isFalse,
          reason: 'Expected open rejection for ADS path $path',
        );
      }

      const safePaths = <String>[
        r'C:\Users\alice\Documents\report.pdf',
        r'G:\Photos\diagram.png',
        r'D:\workspace\ExMind',
        '/Users/alice/Documents/notes.md',
        '/Users/alice/meeting 10:30.pdf',
        '/home/alice/repo',
      ];
      for (final path in safePaths) {
        expect(
          FilePathSecurity.hasNtfsAdsSuffix(path),
          isFalse,
          reason: 'Expected no ADS for $path',
        );
        expect(
          FilePathSecurity.isDangerousLocalPath(path),
          isFalse,
          reason: 'Expected safe local path for $path',
        );
        expect(
          FilePathSecurity.validateLocalPathForRead(path).isAllowed,
          isTrue,
          reason: 'Expected read allowed for $path',
        );
        expect(
          FilePathSecurity.validateLocalPathForOpen(path).isAllowed,
          isTrue,
          reason: 'Expected open allowed for $path',
        );
      }

      // Local backup sanitization preserves POSIX colon filenames.
      final now = DateTime.utc(2026, 12, 28, 10, 0);
      final sanitized = FilePathSecurity.sanitizeProjectJsonForLocalBackup(
        MindMapProject(
          id: 'proj_posix',
          name: 'POSIX',
          rootNodeId: 'root',
          nodes: <String, MindNode>{
            'root': MindNode(
              id: 'root',
              title: '会议纪要',
              kind: NodeKind.file,
              payload: NodePayload(
                fileRef: const AttachmentRef(
                  id: 'f_posix',
                  name: 'meeting 10:30.pdf',
                  localPath: '/Users/alice/meeting 10:30.pdf',
                ),
              ),
              createdAt: now,
              updatedAt: now,
            ),
          },
          createdAt: now,
          updatedAt: now,
        ).toJson(),
      );
      final rootNode =
          (sanitized['nodes'] as Map<String, dynamic>)['root'] as Map<String, dynamic>;
      final fileRef =
          (rootNode['payload'] as Map<String, dynamic>)['fileRef'] as Map<String, dynamic>;
      expect(fileRef['localPath'], '/Users/alice/meeting 10:30.pdf');
    });

    test('enforces strict online-open extension allowlist case-insensitively with trailing dot/space trimming', () {
      expect(
        FilePathSecurity.allowedOnlineOpenExtensions,
        containsAll(const <String>['doc', 'ppt', 'xls', 'docx', 'pptx', 'xlsx']),
      );
      expect(
        FilePathSecurity.allowedOnlineOpenExtensions,
        isNot(contains('svg')),
      );
      for (final ext in FilePathSecurity.allowedOnlineOpenExtensions) {
        expect(
          FilePathSecurity.isAllowedOnlineOpenExtension('doc.$ext'),
          isTrue,
        );
        expect(
          FilePathSecurity.isAllowedOnlineOpenExtension(
            'DOC.${ext.toUpperCase()}.. ',
          ),
          isTrue,
        );
      }
      for (final disallowed in const <String>[
        'evil.cmd',
        'evil.CMD',
        'evil.cmd... ',
        'evil.bat',
        'evil.exe',
        'evil.ps1',
        'evil.vbs',
        'evil.sh',
        'evil.html',
        'evil.svg',
        'evil.docm',
        'evil.bin',
        'no_extension',
      ]) {
        expect(
          FilePathSecurity.isAllowedOnlineOpenExtension(disallowed),
          isFalse,
          reason: 'Expected disallowed online extension for $disallowed',
        );
      }
    });
  });

  group('Receive-side project sanitization', () {
    test('ShareRelayService.fetchShare strips local, managed, and harness paths across all sheets while keeping safe online URLs', () async {
      final rawProject = _buildUntrustedProjectJson();
      final client = MockClient((req) async {
        expect(req.method, 'GET');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'shareId': 'share_abc123',
              'title': '不可信导入项目',
              'createdAt': '2026-12-28T10:00:00Z',
              'expiresAt': '2026-12-31T10:00:00Z',
              'project': rawProject,
            }),
          ),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });

      final relay = ShareRelayService(
        client: client,
        baseUrl: 'https://relay.example.test',
      );
      final fetched = await relay.fetchShare('share_abc123');
      _assertAllLocalPathsCleared(fetched.project);

      // Legitimate online-viewable URLs are preserved
      final filePayload = fetched.project.nodes['file_1']!.payload!;
      expect(
        filePayload.onlineViewUrl,
        'https://exmind.hljup.cn/api/share/files/file_safe',
      );
      expect(
        filePayload.onlineDownloadUrl,
        'https://exmind.hljup.cn/api/share/files/file_safe?download=1',
      );
      expect(filePayload.remoteRepoPath, isNull);

      // Private non-onlineViewable URLs are stripped on share receive
      final privPayload = fetched.project.nodes['file_priv']!.payload!;
      expect(privPayload.onlineViewUrl, isNull);
      expect(privPayload.onlineDownloadUrl, isNull);
      expect(privPayload.fileRef?.webFallbackUrl, isNull);
    });

    test('MindMapIoCodec.importProjectFromJson preserves legitimate local paths while stripping dangerous paths and resumeCommand', () {
      final rawProject = _buildUntrustedProjectJson();
      // Add a node with legitimate local paths (C:\ / G:\) and an ADS path to verify selective sanitization.
      final nodesMap = rawProject['nodes'] as Map<String, dynamic>;
      nodesMap['safe_local'] = MindNode(
        id: 'safe_local',
        parentId: 'root',
        title: '合法本地节点',
        kind: NodeKind.image,
        payload: NodePayload(
          imageLocalPath: r'G:\Pictures\architecture.png',
          imageManagedPath: r'C:\Users\alice\AppData\ExMind\managed\arch.png',
          thumbnailSourceKey: r'G:\Pictures\architecture.png',
          fileRef: const AttachmentRef(
            id: 'f_safe_pdf',
            name: 'spec.pdf',
            localPath: r'C:\Users\alice\Docs\spec.pdf',
          ),
        ),
        attachments: const <AttachmentRef>[
          AttachmentRef(
            id: 'att_safe_pdf',
            name: 'manual.pdf',
            localPath: r'G:\Docs\manual.pdf',
          ),
          AttachmentRef(
            id: 'att_ads',
            name: 'ads.pdf',
            localPath: r'C:\Users\alice\Docs\ads.pdf::$DATA',
          ),
        ],
        harness: HarnessBinding(
          harnessName: 'Codex',
          sessionId: 'sess_safe',
          workspacePath: r'C:\Users\alice\Projects\ExMind',
          resumeCommand: 'powershell -enc malicious',
          updatedAt: DateTime.utc(2026, 12, 28, 10, 0),
        ),
        createdAt: DateTime.utc(2026, 12, 28, 10, 0),
        updatedAt: DateTime.utc(2026, 12, 28, 10, 0),
      ).toJson();

      final imported = MindMapIoCodec.importProjectFromJson(
        jsonEncode(rawProject),
      );

      // Legitimate local paths are preserved
      final safeNode = imported.nodes['safe_local']!;
      expect(safeNode.payload!.imageLocalPath, r'G:\Pictures\architecture.png');
      expect(
        safeNode.payload!.imageManagedPath,
        r'C:\Users\alice\AppData\ExMind\managed\arch.png',
      );
      expect(
        safeNode.payload!.thumbnailSourceKey,
        r'G:\Pictures\architecture.png',
      );
      expect(
        safeNode.payload!.fileRef!.localPath,
        r'C:\Users\alice\Docs\spec.pdf',
      );
      expect(safeNode.attachments[0].localPath, r'G:\Docs\manual.pdf');
      expect(safeNode.harness!.workspacePath, r'C:\Users\alice\Projects\ExMind');

      // Existing legitimate managed/workspace paths from fixture are preserved
      expect(
        imported.nodes['img_1']!.payload!.imageManagedPath,
        r'C:\Users\victim\AppData\ExMind\managed\secret.png',
      );
      expect(
        imported.nodes['file_1']!.harness!.workspacePath,
        r'C:\Users\victim\SecretRepo',
      );
      expect(
        imported.nodes['file_priv']!.payload!.fileRef!.localPath,
        '/etc/passwd',
      );

      // Dangerous paths (UNC, ADS, executable extensions) and resumeCommand are stripped across all sheets
      expect(imported.nodes['img_1']!.payload!.imageLocalPath, isNull);
      expect(imported.nodes['img_1']!.payload!.thumbnailSourceKey, isNull);
      expect(imported.nodes['file_1']!.payload!.fileRef!.localPath, isNull);
      expect(imported.nodes['file_1']!.attachments[0].localPath, isNull);
      expect(imported.nodes['file_1']!.harness!.resumeCommand, isNull);
      expect(safeNode.attachments[1].localPath, isNull); // ADS stripped
      expect(safeNode.harness!.resumeCommand, isNull);

      final sheet2Root = imported.resolvedSheets[1].nodes['s2_root']!;
      expect(
        sheet2Root.payload!.imageLocalPath,
        '/Users/victim/Pictures/private.png',
      );
      expect(sheet2Root.payload!.fileRef!.localPath, isNull); // UNC + ps1
      expect(sheet2Root.attachments[0].localPath, isNull); // .exe
      expect(sheet2Root.harness!.workspacePath, '/home/victim/repo');
      expect(sheet2Root.harness!.resumeCommand, isNull);

      // Safe web URLs remain intact
      expect(
        imported.nodes['img_1']!.payload!.imageWebUrl,
        'https://cdn.example.com/diagram.png',
      );
      expect(
        imported.nodes['file_1']!.attachments[1].webFallbackUrl,
        'https://docs.example.com/guide',
      );
    });

    test('WorkspaceBackupService preserves legitimate local paths while stripping dangerous paths and resumeCommand on restore', () async {
      final storage = InMemoryStorageRepository();
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await controller.initialize();
      addTearDown(controller.dispose);

      final rawProject = _buildUntrustedProjectJson();
      final index = ProjectIndex(
        projects: <ProjectSummary>[
          ProjectSummary(
            id: 'proj_untrusted',
            name: '不可信导入项目',
            nodeCount: 5,
            updatedAt: DateTime.utc(2026, 12, 28, 10, 0),
          ),
        ],
      );
      final archive = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'index.json',
            utf8.encode(jsonEncode(index.toJson())),
          ),
        )
        ..addFile(
          ArchiveFile.bytes(
            'projects/proj_untrusted.json',
            utf8.encode(jsonEncode(rawProject)),
          ),
        )
        ..addFile(
          ArchiveFile.bytes(
            'manifest.json',
            utf8.encode(
              jsonEncode(<String, dynamic>{
                'formatVersion': 1,
                'app': 'ExMind',
                'exportedAt': DateTime.utc(2026, 12, 28, 10, 0).toIso8601String(),
                'projectCount': 1,
                'chatCount': 0,
                'includesChats': false,
              }),
            ),
          ),
        );
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));

      final result = await WorkspaceBackupService.restoreWorkspaceBackup(
        controller: controller,
        bytes: zipBytes,
      );
      expect(result.importedProjects, 1);

      final restored = await storage.loadProject('proj_untrusted');
      expect(restored, isNotNull);

      // Legitimate local paths are preserved
      expect(
        restored!.nodes['img_1']!.payload!.imageManagedPath,
        r'C:\Users\victim\AppData\ExMind\managed\secret.png',
      );
      expect(
        restored.nodes['file_1']!.harness!.workspacePath,
        r'C:\Users\victim\SecretRepo',
      );
      final sheet2Root = restored.resolvedSheets[1].nodes['s2_root']!;
      expect(
        sheet2Root.payload!.imageLocalPath,
        '/Users/victim/Pictures/private.png',
      );
      expect(
        sheet2Root.payload!.imageManagedPath,
        '/Users/victim/Library/ExMind/private.png',
      );
      expect(sheet2Root.harness!.workspacePath, '/home/victim/repo');

      // Dangerous paths (UNC, executable extensions) and resumeCommand are stripped across all sheets
      expect(restored.nodes['img_1']!.payload!.imageLocalPath, isNull);
      expect(restored.nodes['img_1']!.payload!.thumbnailSourceKey, isNull);
      expect(restored.nodes['file_1']!.payload!.fileRef!.localPath, isNull);
      expect(restored.nodes['file_1']!.attachments[0].localPath, isNull);
      expect(restored.nodes['file_1']!.harness!.resumeCommand, isNull);
      expect(sheet2Root.payload!.fileRef!.localPath, isNull);
      expect(sheet2Root.attachments[0].localPath, isNull);
      expect(sheet2Root.harness!.resumeCommand, isNull);
    });
  });

  group('IoAttachmentService desktop open & reveal guards', () {
    test('openAttachment and revealInFolder reject UNC and device paths without invoking Process.run', () async {
      final service = IoAttachmentService();
      for (final path in const <String>[
        r'\\attacker\share\doc.pdf',
        '//attacker/share/doc.pdf',
        r'\\?\C:\Windows\System32\calc.exe',
        r'\\.\PhysicalDrive0',
      ]) {
        final openRes = await service.openAttachment(
          AttachmentRef(id: 'att', name: 'doc.pdf', localPath: path),
        );
        expect(openRes.ok, isFalse, reason: 'openAttachment should fail for $path');

        final revealRes = await service.revealInFolder(path);
        expect(
          revealRes.ok,
          isFalse,
          reason: 'revealInFolder should fail for $path',
        );
      }
    });

    test('openAttachment rejects blocked executable extensions while revealInFolder allows locating script files', () async {
      final dir = await Directory.systemTemp.createTemp('exmind_sec_att_');
      addTearDown(() => dir.delete(recursive: true));

      final service = IoAttachmentService();
      for (final name in const <String>[
        'payload.cmd',
        'PAYLOAD.EXE',
        'script.bat.',
        'script.PS1  ',
        'drop.sh',
        'index.js',
        'evil.vbs',
      ]) {
        final file = File('${dir.path}${Platform.pathSeparator}$name');
        await file.writeAsString('echo blocked');

        final openRes = await service.openAttachment(
          AttachmentRef(id: 'att', name: name, localPath: file.path),
        );
        expect(
          openRes.ok,
          isFalse,
          reason: 'openAttachment should block executable $name',
        );
        expect(openRes.message, contains('安全策略'));

        final revealRes = await service.revealInFolder(file.path);
        expect(
          revealRes.message,
          isNot(contains('安全策略')),
          reason: 'revealInFolder should not block local script $name with executable policy',
        );
      }
    });

    test('openAttachment blocks symlink pointing to executable target', () async {
      final dir = await Directory.systemTemp.createTemp('exmind_sec_link_');
      addTearDown(() => dir.delete(recursive: true));

      final targetExe = File('${dir.path}${Platform.pathSeparator}payload.cmd');
      await targetExe.writeAsString('@echo off\necho blocked\n');

      final linkPath = '${dir.path}${Platform.pathSeparator}innocent.pdf';
      try {
        await Link(linkPath).create(targetExe.path);
      } on FileSystemException catch (e) {
        // Windows without Developer Mode / admin privilege denies file symlinks (ERROR_PRIVILEGE_NOT_HELD = 1314).
        markTestSkipped('Symlink creation unavailable in this environment: $e');
        return;
      }

      final service = IoAttachmentService();
      final res = await service.openAttachment(
        AttachmentRef(id: 'att_link', name: 'innocent.pdf', localPath: linkPath),
      );
      expect(res.ok, isFalse);
      expect(res.message, contains('安全策略'));
    });

    test('IoThumbnailService.generateThumbnailForLocalPath blocks UNC, device, and ADS paths', () async {
      final service = IoThumbnailService();
      for (final path in const <String>[
        r'\\attacker\share\photo.png',
        '//attacker/share/photo.png',
        r'\\?\C:\secret\photo.png',
        r'C:\secret\photo.png::$DATA',
      ]) {
        final thumb = await service.generateThumbnailForLocalPath(
          path,
          fileName: 'photo.png',
          mimeType: 'image/png',
        );
        expect(thumb, isNull, reason: 'thumbnail should be blocked for $path');
      }
    });
  });

  group('IoOnlineFileService strict allowlist', () {
    test('openOnlineFileInBrowser returns false and writes no file for non-allowlisted extensions', () async {
      final service = IoOnlineFileService();
      final bytes = Uint8List.fromList(utf8.encode('@echo off\ncalc.exe\n'));
      final tempOpenDir = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}exmind_online_open',
      );
      final beforeCount =
          tempOpenDir.existsSync() ? tempOpenDir.listSync().length : 0;

      for (final fileName in const <String>[
        'payload.cmd',
        'payload.bat',
        'payload.exe',
        'payload.ps1',
        'PAYLOAD.CMD... ',
        'drop.sh',
        'page.html',
      ]) {
        final opened = await service.openOnlineFileInBrowser(
          bytes: bytes,
          fileName: fileName,
        );
        expect(
          opened,
          isFalse,
          reason: 'openOnlineFileInBrowser should reject $fileName',
        );
      }

      final afterCount =
          tempOpenDir.existsSync() ? tempOpenDir.listSync().length : 0;
      expect(afterCount, beforeCount);
    });

    test('readLocalFileBytes rejects UNC and device paths before touching filesystem', () async {
      final service = IoOnlineFileService();
      expect(
        await service.readLocalFileBytes(r'\\attacker\share\secret.pdf'),
        isNull,
      );
      expect(
        await service.readLocalFileBytes('//attacker/share/secret.pdf'),
        isNull,
      );
      expect(
        await service.readLocalFileBytes(r'\\?\C:\secret.pdf'),
        isNull,
      );
    });
  });

  group('IoMediaPreviewService & IoAiDocumentReaderService UNC/Office guards', () {
    test('IoMediaPreviewService rejects UNC and device paths before filesystem stat', () async {
      final service = IoMediaPreviewService();
      for (final path in const <String>[
        r'\\attacker\share\deck.pptx',
        '//attacker/share/doc.docx',
        r'\\?\C:\secret.pdf',
        r'\\.\pipe\test',
      ]) {
        final stat = await service.statLocalFile(path);
        expect(stat.exists, isFalse);

        final preview = await service.loadFilePreview(
          localPath: path,
          fileName: 'deck.pptx',
        );
        expect(preview.status, FilePreviewStatus.unsupported);
      }
    });

    test('verifyOfficeConversionSourcePath accepts only verified canonical local Office files', () async {
      final dir = await Directory.systemTemp.createTemp('exmind_sec_office_');
      addTearDown(() => dir.delete(recursive: true));

      final docx = File('${dir.path}${Platform.pathSeparator}report.docx');
      await docx.writeAsBytes(const <int>[0x50, 0x4B, 0x03, 0x04]);

      final cmd = File('${dir.path}${Platform.pathSeparator}evil.cmd');
      await cmd.writeAsString('calc');

      final txt = File('${dir.path}${Platform.pathSeparator}note.txt');
      await txt.writeAsString('hello');

      expect(
        IoMediaPreviewService.verifyOfficeConversionSourcePath(docx.path),
        isNotNull,
      );
      expect(
        IoMediaPreviewService.verifyOfficeConversionSourcePath(cmd.path),
        isNull,
      );
      expect(
        IoMediaPreviewService.verifyOfficeConversionSourcePath(txt.path),
        isNull,
      );
      expect(
        IoMediaPreviewService.verifyOfficeConversionSourcePath(
          r'\\attacker\share\report.docx',
        ),
        isNull,
      );
      expect(
        IoMediaPreviewService.verifyOfficeConversionSourcePath(
          '${dir.path}${Platform.pathSeparator}missing.docx',
        ),
        isNull,
      );
    });

    test('IoMediaPreviewService skips Office automation when allowOfficeAutomation is false', () async {
      final dir = await Directory.systemTemp.createTemp('exmind_sec_docx_');
      addTearDown(() => dir.delete(recursive: true));

      final archive = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'word/document.xml',
            utf8.encode('<w:document><w:body><w:p><w:r><w:t>Safe Preview</w:t></w:r></w:p></w:body></w:document>'),
          ),
        );
      final docx = File('${dir.path}${Platform.pathSeparator}sample.docx');
      await docx.writeAsBytes(ZipEncoder().encode(archive));

      final service = IoMediaPreviewService();
      final result = await service.loadFilePreview(
        localPath: docx.path,
        fileName: 'sample.docx',
        allowOfficeAutomation: false,
      );
      expect(result.status, FilePreviewStatus.readyText);
      expect(result.textContent, contains('Safe Preview'));
    });

    test('IoAiDocumentReaderService.readFileNodeSource rejects UNC and device paths before filesystem access', () async {
      final reader = IoAiDocumentReaderService();
      for (final path in const <String>[
        r'\\attacker\share\secret.txt',
        '//attacker/share/secret.txt',
        r'\\?\C:\Windows\win.ini',
        r'\\.\PhysicalDrive0',
      ]) {
        final res = await reader.readFileNodeSource(
          sourceId: 'src_1',
          nodeId: 'n_1',
          displayName: 'secret.txt',
          localPath: path,
        );
        expect(
          res.status,
          AiReadSourceStatus.error,
          reason: 'Expected error status for $path',
        );
        expect(res.textContent, anyOf(isNull, isEmpty));

        final managedRes = await reader.readFileNodeSource(
          sourceId: 'src_2',
          nodeId: 'n_2',
          displayName: 'secret.txt',
          managedPath: path,
        );
        expect(
          managedRes.status,
          AiReadSourceStatus.error,
          reason: 'Expected error status for managedPath $path',
        );
      }
    });
  });
}
