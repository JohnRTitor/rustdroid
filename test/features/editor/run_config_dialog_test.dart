import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/editor/dialogs/run_config_dialog.dart';
import 'package:rustdroid/src/rust/api/build.dart';
import 'package:rustdroid/src/rust/editor/run_config.dart';
import 'package:rustdroid/src/rust/api/project.dart';

CargoProject _sampleProject() => const CargoProject(
  packageName: 'demo',
  version: '0.1.0',
  edition: RustEdition.e2021,
  manifestDir: '/project',
  isWorkspace: false,
  isNativeGame: false,
  targets: <CargoTarget>[
    CargoTarget(
      name: 'demo',
      kind: CargoTargetKind.bin,
      srcPath: 'src/main.rs',
      requiredFeatures: <String>[],
      isCdylib: false,
    ),
    CargoTarget(
      name: 'bench_example',
      kind: CargoTargetKind.example,
      srcPath: 'examples/bench_example.rs',
      requiredFeatures: <String>[],
      isCdylib: false,
    ),
  ],
);

RunConfig _sampleConfig() => const RunConfig(
  profile: BuildProfile.release,
  target: RunTarget(kind: CargoTargetKind.bin, name: 'demo'),
  features: <String>['gpu', 'audio'],
  allFeatures: false,
  noDefaultFeatures: true,
  args: <String>['--port', '8080'],
  env: <RunEnvVar>[RunEnvVar(name: 'RUST_LOG', value: 'debug')],
  launchMode: LaunchMode.terminal,
  autoSaveBeforeRun: false,
);

void main() {
  Future<bool?> openDialog(
    WidgetTester tester, {
    required RunConfig initial,
    void Function(RunConfig config)? onSave,
    VoidCallback? onClear,
  }) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<bool>(
                  context: context,
                  builder: (_) => RunConfigDialog(
                    projectRoot: '/project',
                    loadConfigFn: ({required projectRoot}) async => initial,
                    inspectProjectFn: ({required manifestPath}) async =>
                        _sampleProject(),
                    saveConfigFn:
                        ({required projectRoot, required config}) async {
                          onSave?.call(config);
                        },
                    clearConfigFn: ({required projectRoot}) async {
                      onClear?.call();
                    },
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('prefills fields from loadRunConfig', (tester) async {
    await openDialog(tester, initial: _sampleConfig());

    expect(find.text('Release'), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);
    expect(find.text('bin: demo'), findsOneWidget);
    final featuresField = tester.widget<TextField>(
      find.widgetWithText(TextField, 'Features'),
    );
    expect(featuresField.controller!.text, 'gpu, audio');
    expect(find.text('--port\n8080'), findsOneWidget);
    expect(find.text('RUST_LOG=debug'), findsOneWidget);
  });

  testWidgets('shows validation error for malformed env line', (tester) async {
    RunConfig? saved;
    await openDialog(
      tester,
      initial: _sampleConfig(),
      onSave: (config) => saved = config,
    );

    final envField = find.widgetWithText(
      TextField,
      'Environment (KEY=VALUE, one per line)',
    );
    await tester.enterText(envField, 'INVALID_LINE');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(saved, isNull);
    expect(find.textContaining('Invalid environment line'), findsOneWidget);
  });

  testWidgets('saves edited payload and pops true', (tester) async {
    RunConfig? saved;
    bool? dialogResult;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                dialogResult = await showDialog<bool>(
                  context: context,
                  builder: (_) => RunConfigDialog(
                    projectRoot: '/project',
                    loadConfigFn: ({required projectRoot}) async =>
                        _sampleConfig(),
                    inspectProjectFn: ({required manifestPath}) async =>
                        _sampleProject(),
                    saveConfigFn:
                        ({required projectRoot, required config}) async {
                          saved = config;
                        },
                    clearConfigFn: ({required projectRoot}) async {},
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Features'),
      'serde, tokio',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Program arguments (one per line)'),
      '--verbose\n--fast',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Environment (KEY=VALUE, one per line)'),
      'FOO=bar\nBAZ=1=2',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(dialogResult, isTrue);
    expect(saved, isNotNull);
    expect(saved!.profile, BuildProfile.release);
    expect(
      saved!.target,
      const RunTarget(kind: CargoTargetKind.bin, name: 'demo'),
    );
    expect(saved!.features, <String>['serde', 'tokio']);
    expect(saved!.args, <String>['--verbose', '--fast']);
    expect(saved!.env, <RunEnvVar>[
      const RunEnvVar(name: 'FOO', value: 'bar'),
      const RunEnvVar(name: 'BAZ', value: '1=2'),
    ]);
    expect(saved!.launchMode, LaunchMode.terminal);
    expect(saved!.noDefaultFeatures, isTrue);
    expect(saved!.autoSaveBeforeRun, isFalse);
  });

  testWidgets('reset calls clearRunConfig and pops false', (tester) async {
    int clearCalls = 0;
    bool? dialogResult;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                dialogResult = await showDialog<bool>(
                  context: context,
                  builder: (_) => RunConfigDialog(
                    projectRoot: '/project',
                    loadConfigFn: ({required projectRoot}) async =>
                        _sampleConfig(),
                    inspectProjectFn: ({required manifestPath}) async =>
                        _sampleProject(),
                    saveConfigFn: ({
                      required projectRoot,
                      required config,
                    }) async {},
                    clearConfigFn: ({required projectRoot}) async {
                      clearCalls++;
                    },
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();

    expect(clearCalls, 1);
    expect(dialogResult, isFalse);
  });
}
