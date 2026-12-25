import 'package:json_annotation/json_annotation.dart';

import '../../../core/utils/json_converters.dart';

part 'diagnostic_item.g.dart';

/// Diagnostics problem entry reported by LSP or compiler.
@JsonSerializable()
class DiagnosticItem {
  @JsonKey(fromJson: NumToIntConverter.read, defaultValue: 1)
  final int fromLine;
  @JsonKey(fromJson: NumToIntConverter.read, defaultValue: 1)
  final int toLine;
  @JsonKey(fromJson: NumToIntConverter.read, defaultValue: 1)
  final int fromCol;
  @JsonKey(fromJson: NumToIntConverter.read, defaultValue: 1)
  final int toCol;
  @JsonKey(fromJson: _readSeverity)
  final String severity; // "error", "warning", "info", "hint"
  @JsonKey(defaultValue: '')
  final String message;

  /// Path to the file this diagnostic belongs to (absolute or project-relative).
  final String? filePath;

  /// Originating tool or server (e.g. `rust-analyzer`, `rustc`, `clippy`).
  final String? source;

  /// Diagnostic code (e.g. `E0308`, `syntax-error`, `unresolved-macro-call`).
  final String? code;

  const DiagnosticItem({
    required this.fromLine,
    required this.toLine,
    required this.fromCol,
    required this.toCol,
    required this.severity,
    required this.message,
    this.filePath,
    this.source,
    this.code,
  });

  Map<String, dynamic> toJson() => _$DiagnosticItemToJson(this);

  factory DiagnosticItem.fromJson(Map<String, dynamic> json) =>
      _$DiagnosticItemFromJson(json);

  bool get isError => severity == 'error';
  bool get isWarning => severity == 'warning';
}

/// Reads the severity of a diagnostic, defaulting to `error`.
String _readSeverity(Object? value) =>
    (value as String?)?.toLowerCase() ?? 'error';
