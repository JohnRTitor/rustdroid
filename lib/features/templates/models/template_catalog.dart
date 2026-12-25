import 'package:json_annotation/json_annotation.dart';

import '../../../core/utils/json_converters.dart';
import '../../../src/rust/api/project.dart';

part 'template_catalog.g.dart';

/// The identifier of the template that is used when no template is selected.
///
/// The native backend writes the plain Cargo scaffold for it, so it is not
/// passed to the backend as a `customTemplateId`.
const String kDefaultTemplateId = 'default';

/// The categories the hub filters by.
///
/// The list covers the categories the builtin catalog uses. A category the
/// catalog does not know yet is added to the list of the hub (see
/// [mergeTemplateCategories]), so a new category cannot be lost.
const List<String> kTemplateCategories = <String>[
  'Console & Core',
  'Architecture & OOP',
  'Build Systems',
  'Embedded & Systems',
];

/// A project template offered by the Template Hub.
///
/// The template is a thin Dart layer over the native catalog: it carries the
/// metadata of a template and the files the template writes.
@JsonSerializable(createToJson: false)
class ProjectTemplate {
  /// Stable identifier, passed to the backend as `customTemplateId`.
  @JsonKey(fromJson: TolerantStringConverter.read, defaultValue: '')
  final String id;

  /// Display name shown in the hub.
  @JsonKey(fromJson: TolerantStringConverter.read, defaultValue: '')
  final String name;

  /// Category the template is filed under.
  @JsonKey(fromJson: TolerantStringConverter.read, defaultValue: '')
  final String category;

  /// One line description of the template.
  @JsonKey(fromJson: TolerantStringConverter.read, defaultValue: '')
  final String description;

  /// The author of the template.
  @JsonKey(fromJson: TolerantStringConverter.read, defaultValue: '')
  final String author;

  /// Search tags of the template.
  @StringListConverter()
  final List<String> tags;

  /// The files the template writes, relative to the project root.
  @StringListConverter()
  final List<String> files;

  /// The kind of project the template creates.
  @_ProjectTypeConverter()
  @JsonKey(readValue: _readProjectTypeValue)
  final ProjectType projectType;

  /// Whether the template was published by the remote template index.
  ///
  /// A builtin template stays builtin even when the remote index describes
  /// it as well.
  @JsonKey(includeFromJson: false, includeToJson: false)
  final bool isRemote;

  /// The lower case text the template is searched by.
  ///
  /// The key holds the name, the description and the tags of the template in
  /// lower case. It is built once, when the template is created, so a search
  /// does not have to fold the text of every template again and again.
  @JsonKey(includeFromJson: false, includeToJson: false)
  final String searchKey;

  /// Creates a template.
  ///
  /// The constructor is not a `const` constructor, because the search key of
  /// the template is folded when the template is created.
  ProjectTemplate({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.author,
    required this.tags,
    required this.files,
    required this.projectType,
    this.isRemote = false,
  }) : searchKey = _buildSearchKey(name, description, tags);

  /// Builds the lower case search key of a template.
  ///
  /// The name, the description and the tags are joined by a line break, so a
  /// search never matches across the border of two fields.
  static String _buildSearchKey(
    String name,
    String description,
    List<String> tags,
  ) {
    final buffer = StringBuffer()
      ..write(name)
      ..write('\n')
      ..write(description);

    for (final tag in tags) {
      buffer
        ..write('\n')
        ..write(tag);
    }

    return buffer.toString().toLowerCase();
  }

  /// Converts the native catalog into the templates of the hub.
  static List<ProjectTemplate> fromNative(List<ProjectTemplateInfo> native) {
    return native
        .map(
          (info) => ProjectTemplate(
            id: info.id,
            name: info.name,
            category: info.category,
            description: info.description,
            author: info.author,
            tags: List<String>.unmodifiable(info.tags),
            files: List<String>.unmodifiable(info.files),
            projectType: info.projectType,
          ),
        )
        .toList(growable: false);
  }

  /// Reads a template of the remote template index.
  ///
  /// The index describes a template with the fields of the native catalog,
  /// e.g. `{"id": "axum_web", "name": "Web Service (Axum)", ...}`. The
  /// project type may be written as `projectType` or as `project_type`, and
  /// it is optional: a template without one creates a binary project.
  ///
  /// Only the id is required, a template without a name is named after its
  /// id. Returns `null` when the entry does not describe a template at all:
  /// an entry without an id is ignored by the hub, a malformed entry must
  /// never break the whole index.
  static ProjectTemplate? fromJson(Map<String, dynamic> json) {
    final parsed = _$ProjectTemplateFromJson(json);
    if (parsed.id.isEmpty) return null;

    return parsed.copyWith(
      name: parsed.name.isEmpty ? parsed.id : parsed.name,
      isRemote: true,
    );
  }

  /// Creates a copy of the template with the given fields replaced.
  ProjectTemplate copyWith({
    String? id,
    String? name,
    String? category,
    String? description,
    String? author,
    List<String>? tags,
    List<String>? files,
    ProjectType? projectType,
    bool? isRemote,
  }) {
    return ProjectTemplate(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      description: description ?? this.description,
      author: author ?? this.author,
      tags: tags ?? this.tags,
      files: files ?? this.files,
      projectType: projectType ?? this.projectType,
      isRemote: isRemote ?? this.isRemote,
    );
  }

  /// Merges the metadata of [other] into this template.
  ///
  /// A field of [other] that is empty keeps the value of this template, so a
  /// sparse entry of the remote index never drops the metadata the builtin
  /// catalog knows. A remote entry that does not publish a name is named
  /// after its id, the name of this template is kept in that case as well.
  ProjectTemplate mergedWith(ProjectTemplate other) {
    return ProjectTemplate(
      id: other.id,
      name: other.name.isEmpty || other.name == other.id ? name : other.name,
      category: other.category.isEmpty ? category : other.category,
      description: other.description.isEmpty ? description : other.description,
      author: other.author.isEmpty ? author : other.author,
      tags: other.tags.isEmpty ? tags : other.tags,
      files: other.files.isEmpty ? files : other.files,
      projectType: other.projectType,
      isRemote: isRemote,
    );
  }

  /// Whether the template matches the free text [query].
  ///
  /// The name, the description and the tags of the template are searched. The
  /// text is folded once, when the template is created, so the search only
  /// compares the needle with the search key of the template.
  bool matchesQuery(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return true;
    return searchKey.contains(needle);
  }
}

/// Merges the categories of the loaded templates with the known categories.
///
/// The known categories come first (see [kTemplateCategories]), a category the
/// templates introduce is appended, so a new category cannot be lost.
List<String> mergeTemplateCategories(Iterable<String> discovered) {
  final merged = <String>[];
  final seen = <String>{};

  for (final category in <String>[...kTemplateCategories, ...discovered]) {
    final trimmed = category.trim();
    if (trimmed.isEmpty) continue;
    if (seen.add(trimmed)) merged.add(trimmed);
  }

  return merged;
}

/// Reads the project type of a remote template entry.
///
/// The index may publish it as `projectType` or as `project_type`.
Object? _readProjectTypeValue(Map<dynamic, dynamic> json, String key) {
  return json['projectType'] ?? json['project_type'];
}

/// Maps the project type of a remote template entry to [ProjectType].
class _ProjectTypeConverter extends JsonConverter<ProjectType, Object?> {
  const _ProjectTypeConverter();

  @override
  ProjectType fromJson(Object? json) {
    final name = TolerantStringConverter.read(json)
        ?.toLowerCase()
        .replaceAll('_', '');
    switch (name) {
      case 'library':
      case 'lib':
        return ProjectType.library_;
      case 'workspace':
        return ProjectType.workspace;
      default:
        return ProjectType.binary;
    }
  }

  @override
  Object? toJson(ProjectType object) => object.name;
}
