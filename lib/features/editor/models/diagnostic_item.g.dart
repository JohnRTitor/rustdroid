// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'diagnostic_item.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

DiagnosticItem _$DiagnosticItemFromJson(Map<String, dynamic> json) =>
    DiagnosticItem(
      fromLine: json['fromLine'] == null
          ? 1
          : NumToIntConverter.read(json['fromLine']) ?? 1,
      toLine: json['toLine'] == null
          ? 1
          : NumToIntConverter.read(json['toLine']) ?? 1,
      fromCol: json['fromCol'] == null
          ? 1
          : NumToIntConverter.read(json['fromCol']) ?? 1,
      toCol: json['toCol'] == null
          ? 1
          : NumToIntConverter.read(json['toCol']) ?? 1,
      severity: _readSeverity(json['severity']),
      message: json['message'] as String? ?? '',
      filePath: json['filePath'] as String?,
      source: json['source'] as String?,
      code: json['code'] as String?,
    );

Map<String, dynamic> _$DiagnosticItemToJson(DiagnosticItem instance) =>
    <String, dynamic>{
      'fromLine': instance.fromLine,
      'toLine': instance.toLine,
      'fromCol': instance.fromCol,
      'toCol': instance.toCol,
      'severity': instance.severity,
      'message': instance.message,
      'filePath': instance.filePath,
      'source': instance.source,
      'code': instance.code,
    };
