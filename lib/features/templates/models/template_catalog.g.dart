// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'template_catalog.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ProjectTemplate _$ProjectTemplateFromJson(Map<String, dynamic> json) =>
    ProjectTemplate(
      id: json['id'] == null
          ? ''
          : TolerantStringConverter.read(json['id']) ?? '',
      name: json['name'] == null
          ? ''
          : TolerantStringConverter.read(json['name']) ?? '',
      category: json['category'] == null
          ? ''
          : TolerantStringConverter.read(json['category']) ?? '',
      description: json['description'] == null
          ? ''
          : TolerantStringConverter.read(json['description']) ?? '',
      author: json['author'] == null
          ? ''
          : TolerantStringConverter.read(json['author']) ?? '',
      tags: const StringListConverter().fromJson(json['tags']),
      files: const StringListConverter().fromJson(json['files']),
      projectType: const _ProjectTypeConverter().fromJson(
        _readProjectTypeValue(json, 'projectType'),
      ),
    );
