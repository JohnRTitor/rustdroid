import 'package:material_ui/material_ui.dart';

import '../../../src/rust/api/build.dart' as build_api;
import '../../../src/rust/api/editor.dart' as editor_api;
import '../../../src/rust/api/build.dart';
import '../../../src/rust/editor/run_config.dart';

/// Edits the IDE run configuration of a project (`.rustdroid/run.json`).
///
/// It only writes what Cargo does not know: the profile, the target, the
/// features, the program arguments, the environment and the launch mode. The
/// `[profile.*]` sections of `Cargo.toml` are never duplicated.
class RunConfigDialog extends StatefulWidget {
  /// Creates the dialog of [projectRoot].
  const RunConfigDialog({
    super.key,
    required this.projectRoot,
    this.loadConfigFn,
    this.saveConfigFn,
    this.clearConfigFn,
    this.inspectProjectFn,
  });

  /// The absolute path of the project.
  final String projectRoot;

  /// Optional test seam replacing `loadRunConfig`.
  final Future<RunConfig> Function({required String projectRoot})? loadConfigFn;

  /// Optional test seam replacing `saveRunConfig`.
  final Future<void> Function({
    required String projectRoot,
    required RunConfig config,
  })?
  saveConfigFn;

  /// Optional test seam replacing `clearRunConfig`.
  final Future<void> Function({required String projectRoot})? clearConfigFn;

  /// Optional test seam replacing `inspectCargoProject`.
  final Future<CargoProject> Function({required String manifestPath})?
  inspectProjectFn;

  /// Shows the dialog, `true` when the configuration was saved.
  static Future<bool?> show(BuildContext context, String projectRoot) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => RunConfigDialog(projectRoot: projectRoot),
    );
  }

  @override
  State<RunConfigDialog> createState() => _RunConfigDialogState();
}

class _RunConfigDialogState extends State<RunConfigDialog> {
  final TextEditingController _features = TextEditingController();
  final TextEditingController _args = TextEditingController();
  final TextEditingController _env = TextEditingController();

  CargoProject? _project;
  BuildProfile _profile = BuildProfile.debug;
  String? _targetKey;
  LaunchMode _launchMode = LaunchMode.auto;
  bool _allFeatures = false;
  bool _noDefaultFeatures = false;
  bool _autoSave = true;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _features.dispose();
    _args.dispose();
    _env.dispose();
    super.dispose();
  }

  /// The key of a target in the dropdown.
  static String _keyOf(RunTarget target) => '${target.kind}:${target.name}';

  Future<void> _load() async {
    try {
      final RunConfig config =
          await (widget.loadConfigFn?.call(projectRoot: widget.projectRoot) ??
              editor_api.loadRunConfig(projectRoot: widget.projectRoot));
      CargoProject? project;
      try {
        project =
            await (widget.inspectProjectFn?.call(
                  manifestPath: '${widget.projectRoot}/Cargo.toml',
                ) ??
                build_api.inspectCargoProject(
                  manifestPath: '${widget.projectRoot}/Cargo.toml',
                ));
      } catch (_) {
        // A manifest that cannot be read still allows editing the profile
        // and the arguments.
      }
      if (!mounted) return;
      setState(() {
        _project = project;
        _profile = config.profile == BuildProfile.release
            ? BuildProfile.release
            : BuildProfile.debug;
        _targetKey = config.target == null ? null : _keyOf(config.target!);
        _launchMode = config.launchMode;
        _allFeatures = config.allFeatures;
        _noDefaultFeatures = config.noDefaultFeatures;
        _autoSave = config.autoSaveBeforeRun;
        _features.text = config.features.join(', ');
        _args.text = config.args.join('\n');
        _env.text = config.env
            .map((entry) => '${entry.name}=${entry.value}')
            .join('\n');
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'The run configuration could not be read: $error';
        _loading = false;
      });
    }
  }

  /// Parses the target key back into a [RunTarget].
  RunTarget? get _selectedTarget {
    final String? key = _targetKey;
    if (key == null) return null;
    final int separator = key.indexOf(':');
    if (separator < 0) return null;
    return RunTarget(
      kind: _targetKind(key.substring(0, separator)),
      name: key.substring(separator + 1),
    );
  }

  /// Parses the kind of a target from the dropdown key.
  CargoTargetKind _targetKind(String name) => switch (name) {
    'bin' => CargoTargetKind.bin,
    'example' => CargoTargetKind.example,
    'lib' => CargoTargetKind.lib,
    'test' => CargoTargetKind.test,
    'bench' => CargoTargetKind.bench,
    _ => CargoTargetKind.bin,
  };

  /// Parses the environment lines, `null` with [_error] set on a bad line.
  List<RunEnvVar>? _parseEnv() {
    final List<RunEnvVar> entries = <RunEnvVar>[];
    for (final String raw in _env.text.split('\n')) {
      final String line = raw.trim();
      if (line.isEmpty) continue;
      final int separator = line.indexOf('=');
      if (separator <= 0) {
        setState(
          () => _error =
              'Invalid environment line: "$line" (expected KEY=VALUE).',
        );
        return null;
      }
      entries.add(
        RunEnvVar(
          name: line.substring(0, separator).trim(),
          value: line.substring(separator + 1),
        ),
      );
    }
    return entries;
  }

  /// Splits the feature field on commas and whitespace.
  List<String> _parseFeatures() {
    return _features.text
        .split(RegExp(r'[,\s]+'))
        .map((feature) => feature.trim())
        .where((feature) => feature.isNotEmpty)
        .toList();
  }

  Future<void> _save() async {
    final List<RunEnvVar>? env = _parseEnv();
    if (env == null) return;
    final RunConfig config = RunConfig(
      profile: _profile,
      target: _selectedTarget,
      features: _parseFeatures(),
      allFeatures: _allFeatures,
      noDefaultFeatures: _noDefaultFeatures,
      args: _args.text
          .split('\n')
          .map((arg) => arg.trimRight())
          .where((arg) => arg.isNotEmpty)
          .toList(),
      env: env,
      launchMode: _launchMode,
      autoSaveBeforeRun: _autoSave,
    );
    try {
      await (widget.saveConfigFn?.call(
            projectRoot: widget.projectRoot,
            config: config,
          ) ??
          editor_api.saveRunConfig(
            projectRoot: widget.projectRoot,
            config: config,
          ));
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = 'The run configuration could not be saved: $error',
        );
      }
    }
  }

  Future<void> _reset() async {
    try {
      await (widget.clearConfigFn?.call(projectRoot: widget.projectRoot) ??
          editor_api.clearRunConfig(projectRoot: widget.projectRoot));
      if (!mounted) return;
      setState(() {
        _features.clear();
        _args.clear();
        _env.clear();
        _profile = BuildProfile.debug;
        _targetKey = null;
        _launchMode = LaunchMode.auto;
        _allFeatures = false;
        _noDefaultFeatures = false;
        _autoSave = true;
        _error = null;
      });
      if (mounted) {
        Navigator.of(context).pop(false);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = 'The run configuration could not be reset: $error',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;

    return AlertDialog(
      title: const Row(
        children: <Widget>[
          Icon(Icons.tune_rounded),
          SizedBox(width: 10),
          Text('Run Configuration'),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: DropdownButtonFormField<BuildProfile>(
                            initialValue: _profile,
                            decoration: const InputDecoration(
                              labelText: 'Profile',
                            ),
                            items: const <DropdownMenuItem<BuildProfile>>[
                              DropdownMenuItem(
                                value: BuildProfile.debug,
                                child: Text('Debug'),
                              ),
                              DropdownMenuItem(
                                value: BuildProfile.release,
                                child: Text('Release'),
                              ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _profile = value);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<LaunchMode>(
                            initialValue: _launchMode,
                            decoration: const InputDecoration(
                              labelText: 'Launch',
                            ),
                            items: const <DropdownMenuItem<LaunchMode>>[
                              DropdownMenuItem(
                                value: LaunchMode.auto,
                                child: Text('Auto'),
                              ),
                              DropdownMenuItem(
                                value: LaunchMode.terminal,
                                child: Text('Terminal'),
                              ),
                              DropdownMenuItem(
                                value: LaunchMode.game,
                                child: Text('Game host'),
                              ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _launchMode = value);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String?>(
                      initialValue: _targetKey,
                      decoration: const InputDecoration(
                        labelText: 'Target',
                        helperText:
                            'The default target of the package when empty',
                      ),
                      items: <DropdownMenuItem<String?>>[
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Default'),
                        ),
                        for (final CargoTarget target
                            in _project?.targets ?? <CargoTarget>[])
                          DropdownMenuItem<String?>(
                            value: _keyOf(
                              RunTarget(
                                kind: target.kind,
                                name: target.name,
                              ),
                            ),
                            child: Text('${target.kind.name}: ${target.name}'),
                          ),
                      ],
                      onChanged: (value) => setState(() => _targetKey = value),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _features,
                      decoration: const InputDecoration(
                        labelText: 'Features',
                        hintText: 'gpu, audio',
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('All features'),
                      value: _allFeatures,
                      onChanged: (value) =>
                          setState(() => _allFeatures = value),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('No default features'),
                      value: _noDefaultFeatures,
                      onChanged: (value) =>
                          setState(() => _noDefaultFeatures = value),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Save dirty files before running'),
                      value: _autoSave,
                      onChanged: (value) => setState(() => _autoSave = value),
                    ),
                    TextField(
                      controller: _args,
                      minLines: 2,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: 'Program arguments (one per line)',
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _env,
                      minLines: 2,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: 'Environment (KEY=VALUE, one per line)',
                        alignLabelWithHint: true,
                      ),
                    ),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        style: TextStyle(
                          color: colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _loading ? null : _reset,
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _loading ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
