import 'package:json_annotation/json_annotation.dart';

import '../../../core/utils/json_converters.dart';

part 'github_repo.g.dart';

/// A repository of the GitHub API.
@JsonSerializable(createToJson: false)
class GithubRepo {
  @JsonKey(defaultValue: '')
  final String name;
  @JsonKey(name: 'full_name', defaultValue: '')
  final String fullName;
  final String? description;
  @JsonKey(name: 'html_url', defaultValue: '')
  final String htmlUrl;
  @JsonKey(name: 'clone_url', defaultValue: '')
  final String cloneUrl;
  @JsonKey(
    name: 'stargazers_count',
    fromJson: StrictIntConverter.read,
    defaultValue: 0,
  )
  final int stars;
  @JsonKey(
    name: 'forks_count',
    fromJson: StrictIntConverter.read,
    defaultValue: 0,
  )
  final int forks;
  final String? language;
  @JsonKey(name: 'private', defaultValue: false)
  final bool isPrivate;
  @JsonKey(name: 'fork', defaultValue: false)
  final bool isFork;
  @JsonKey(name: 'default_branch', defaultValue: 'main')
  final String defaultBranch;
  @JsonKey(name: 'updated_at', fromJson: _readUpdatedAt)
  final DateTime updatedAt;

  const GithubRepo({
    required this.name,
    required this.fullName,
    this.description,
    required this.htmlUrl,
    required this.cloneUrl,
    required this.stars,
    required this.forks,
    this.language,
    required this.isPrivate,
    required this.isFork,
    required this.defaultBranch,
    required this.updatedAt,
  });

  factory GithubRepo.fromJson(Map<String, dynamic> json) =>
      _$GithubRepoFromJson(json);
}

/// Reads the `updated_at` timestamp, falling back to the current time.
///
/// The GitHub API omits the timestamp of a repository that was never updated,
/// a malformed one is treated like a missing one.
DateTime _readUpdatedAt(Object? value) =>
    DateTime.tryParse(value as String? ?? '') ?? DateTime.now();
