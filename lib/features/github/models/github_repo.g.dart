// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'github_repo.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

GithubRepo _$GithubRepoFromJson(Map<String, dynamic> json) => GithubRepo(
  name: json['name'] as String? ?? '',
  fullName: json['full_name'] as String? ?? '',
  description: json['description'] as String?,
  htmlUrl: json['html_url'] as String? ?? '',
  cloneUrl: json['clone_url'] as String? ?? '',
  stars: json['stargazers_count'] == null
      ? 0
      : StrictIntConverter.read(json['stargazers_count']) ?? 0,
  forks: json['forks_count'] == null
      ? 0
      : StrictIntConverter.read(json['forks_count']) ?? 0,
  language: json['language'] as String?,
  isPrivate: json['private'] as bool? ?? false,
  isFork: json['fork'] as bool? ?? false,
  defaultBranch: json['default_branch'] as String? ?? 'main',
  updatedAt: _readUpdatedAt(json['updated_at']),
);
