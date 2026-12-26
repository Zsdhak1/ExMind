import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/services/harness_bridge_service.dart';
import 'package:exmind/services/harness_bridge_service_io.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/harness_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const id = '01234567-89ab-7cde-8abc-0123456789ab';
HarnessBinding binding({
  String name = 'Codex',
  String session = id,
  String? command,
}) => HarnessBinding(
  harnessName: name,
  sessionId: session,
  sessionTitle: '修复安装问题',
  resumeCommand: command,
  updatedAt: DateTime.utc(2026),
);

void main() {
  test('only a Codex thread UUID can open the desktop link', () {
    for (final value in [
      '',
      'new',
      '../settings',
      '$id?x=y',
      '$id/other',
      'x;calc',
      'codex://threads/$id',
    ]) {
      expect(
        HarnessBridgeService.codexThreadUri(binding(session: value)),
        isNull,
      );
    }
    expect(
      HarnessBridgeService.codexThreadUri(binding(name: 'Editor')),
      isNull,
    );
    expect(
      HarnessBridgeService.codexThreadUri(
        binding(session: ' ${id.toUpperCase()} '),
      ).toString(),
      'codex://threads/$id',
    );
    expect(
      HarnessBridgeService.resolveTerminalCommandForConfirm(
        binding(command: 'codex resume $id'),
      ),
      isNull,
    );
  });
  test(
    'rejected or unavailable handler never falls back to a command',
    () async {
      for (final throws in [false, true]) {
        final service = IoHarnessBridgeService(
          openThread: (uri) async {
            if (throws) throw StateError('not registered');
            return false;
          },
        );
        final result = await service.jumpBackToSession(
          binding(command: 'codex resume $id'),
        );
        expect(result.success, isFalse);
        expect(result.message, contains('Codex'));
      }
    },
  );
  testWidgets('clicking the title dispatches exactly the stored thread ID', (
    tester,
  ) async {
    final calls = <Uri>[];
    final service = IoHarnessBridgeService(
      openThread: (uri) async {
        calls.add(uri);
        return true;
      },
    );
    final data = AppTheme.aetherData(
      brightness: Brightness.light,
      seedColor: AppTheme.defaultSeed,
      density: AetherDensity.standard,
    );
    final b = binding(command: 'codex resume $id');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.enhanceMaterialTheme(data.toThemeData()),
        home: AetherTheme(
          data: data,
          child: AetherOverlayHost(
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 175,
                  child: CodexThreadLink(
                    binding: b,
                    onPressed: () {
                      service.jumpBackToSession(b);
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('修复安装问题'));
    await tester.pump();
    expect(calls.map((u) => u.toString()), ['codex://threads/$id']);
    expect(tester.takeException(), isNull);
  });
}
