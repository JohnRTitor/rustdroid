// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'toolchain_release.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ToolchainReleaseAsset _$ToolchainReleaseAssetFromJson(
  Map<String, dynamic> json,
) => ToolchainReleaseAsset(
  id: _readAssetId(json, 'id') as String,
  name: _readAssetName(json, 'name') as String,
  fileName: _readFileName(json, 'fileName') == null
      ? ''
      : TolerantStringConverter.read(_readFileName(json, 'fileName')) ?? '',
  sizeBytes: json['size'] == null
      ? 0
      : TolerantIntConverter.read(json['size']) ?? 0,
  downloadUrl: _readDownloadUrl(json, 'downloadUrl') == null
      ? ''
      : TolerantStringConverter.read(_readDownloadUrl(json, 'downloadUrl')) ??
            '',
  sha256: const Sha256DigestConverter().fromJson(json['digest']),
  description: const TolerantStringConverter().fromJson(json['label']),
);

ToolchainRelease _$ToolchainReleaseFromJson(Map<String, dynamic> json) =>
    ToolchainRelease(
      tag: json['tag_name'] == null
          ? ''
          : TolerantStringConverter.read(json['tag_name']) ?? '',
      title: json['name'] == null
          ? ''
          : TolerantStringConverter.read(json['name']) ?? '',
      publishedAt: const TolerantDateTimeConverter().fromJson(
        json['published_at'],
      ),
      htmlUrl: const TolerantStringConverter().fromJson(json['html_url']),
      assets: json['assets'] == null
          ? const <ToolchainReleaseAsset>[]
          : const _ToolchainReleaseAssetsConverter().fromJson(json['assets']),
    );

ToolchainReleaseRef _$ToolchainReleaseRefFromJson(Map<String, dynamic> json) =>
    ToolchainReleaseRef(
      tag: json['tag_name'] == null
          ? ''
          : TolerantStringConverter.read(json['tag_name']) ?? '',
      title: const TolerantStringConverter().fromJson(json['name']),
      publishedAt: const TolerantDateTimeConverter().fromJson(
        json['published_at'],
      ),
      isPrerelease: json['prerelease'] == null
          ? false
          : _readIsTrue(json['prerelease']),
    );

_ToolchainReleaseManifestEntry _$ToolchainReleaseManifestEntryFromJson(
  Map<String, dynamic> json,
) => _ToolchainReleaseManifestEntry(
  id: const TolerantStringConverter().fromJson(json['id']),
  name: const TolerantStringConverter().fromJson(json['name']),
  sizeBytes: const TolerantIntConverter().fromJson(
    _readManifestSize(json, 'sizeBytes'),
  ),
  sha256: const Sha256DigestConverter().fromJson(
    _readManifestDigest(json, 'sha256'),
  ),
  description: const TolerantStringConverter().fromJson(json['description']),
  version: const TolerantStringConverter().fromJson(
    _readManifestVersion(json, 'version'),
  ),
  installPath: const TolerantStringConverter().fromJson(
    _readManifestInstallPath(json, 'installPath'),
  ),
  requires: const StringListConverter().fromJson(json['requires']),
);
