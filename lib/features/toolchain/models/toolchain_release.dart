import 'dart:math' as math;

import 'package:json_annotation/json_annotation.dart';

import '../../../core/utils/json_converters.dart';

part 'toolchain_release.g.dart';

/// Stable ids of the toolchain components RustDroid knows how to install.
///
/// The ids are the contract between the CI pipeline that publishes the
/// toolchain releases and the app: the release manifest maps every published
/// file to one of these ids (or to an additional component id).
///
/// The order of this list is the order the components are installed in and
/// therefore the order [ToolchainRelease.essentialAssets] reports them in.
/// An asset the release manifest describes is installable even when its id is
/// missing here: the list only orders the components the app knows, it does
/// not hide the new ones of a release.
const List<String> kEssentialToolchainAssetIds = <String>[
  'clang_toolchain',
  'linker_tools',
  'rust_std',
  'rustc',
  'cargo',
  'rust_analyzer',
  'rust_src',
  'clippy_fmt',
  'git_aarch64',
  'shell_utils',
  'curl_aarch64',
];

/// Canonical acyclic dependency edges merged into a release's manifest.
///
/// An edge is only applied when both components exist in the release and
/// adding it does not introduce a cycle with manifest-declared `requires`.
/// Note: `cargo` does not depend on `curl_aarch64`; `clang_toolchain` bundles
/// LLVM and `linker_tools` depends on `clang_toolchain`.
const Map<String, List<String>> kDefaultToolchainDependencies =
    <String, List<String>>{
      'linker_tools': <String>['clang_toolchain'],
      'rustc': <String>['rust_std', 'linker_tools'],
      'cargo': <String>['rustc'],
      'clippy_fmt': <String>['rustc'],
      'rust_analyzer': <String>['rustc'],
      'rust_src': <String>['rust_std'],
    };

/// A downloadable artifact attached to a toolchain GitHub release.
///
/// Every asset is a single published file (usually a `tar.xz` archive, a ZIP
/// archive is accepted as well). The optional [sha256] digest is only carried
/// through to the caller: the native installer verifies the downloaded archive
/// against it.
@JsonSerializable(createToJson: false)
class ToolchainReleaseAsset {
  /// Stable slug identifying the component, e.g. `clang_toolchain`.
  @JsonKey(readValue: _readAssetId)
  final String id;

  /// Human readable name of the component.
  @JsonKey(readValue: _readAssetName)
  final String name;

  /// Name of the published file, e.g. `clang_toolchain_aarch64.tar.xz`.
  @JsonKey(
    readValue: _readFileName,
    fromJson: TolerantStringConverter.read,
    defaultValue: '',
  )
  final String fileName;

  /// Size of the published file in bytes.
  @JsonKey(name: 'size', fromJson: TolerantIntConverter.read, defaultValue: 0)
  final int sizeBytes;

  /// Direct download URL of the published file.
  @JsonKey(
    readValue: _readDownloadUrl,
    fromJson: TolerantStringConverter.read,
    defaultValue: '',
  )
  final String downloadUrl;

  /// Expected SHA-256 digest of the published file, `null` when unknown.
  @Sha256DigestConverter()
  @JsonKey(name: 'digest')
  final String? sha256;

  /// Optional description of the component.
  @TolerantStringConverter()
  @JsonKey(name: 'label')
  final String? description;

  /// Optional component version declared by the release manifest, e.g. `1.38.0`.
  @JsonKey(includeFromJson: false, includeToJson: false)
  final String? version;

  /// Optional sub-directory the archive unpacks into.
  @JsonKey(includeFromJson: false, includeToJson: false)
  final String? installPath;

  /// The ids of the assets that must be installed before this asset.
  ///
  /// The published manifest declares the install order of the components:
  /// for example the `rustdroid-toolchain` release declares that `clippy_fmt`
  /// requires `rustc` and that `linker_tools` requires `clang_toolchain`. The
  /// relation is empty when the release does not declare it (the GitHub API
  /// payload never does).
  ///
  /// The list is unmodifiable: the assets parsed by [fromJson] and the
  /// copies made by [copyWith] always carry an unmodifiable list.
  @JsonKey(includeFromJson: false, includeToJson: false)
  final List<String> requires;

  /// Whether the release manifest describes this asset.
  ///
  /// The manifest is the contract of the release: an asset it describes
  /// carries a component id, a digest and its install order, so it is a
  /// toolchain component even when the app does not know its id yet.
  /// [ToolchainRelease.essentialAssets] includes such an asset, which keeps a
  /// new component of a release from being hidden until the app is updated.
  @JsonKey(includeFromJson: false, includeToJson: false)
  final bool isManifestComponent;

  /// Size of the asset in mebibytes, derived from [sizeBytes].
  double get sizeMb => sizeBytes / (1024 * 1024);

  /// Creates an asset description.
  const ToolchainReleaseAsset({
    required this.id,
    required this.name,
    required this.fileName,
    required this.sizeBytes,
    required this.downloadUrl,
    this.sha256,
    this.description,
    this.version,
    this.installPath,
    this.requires = const <String>[],
    this.isManifestComponent = false,
  });

  /// Returns a copy of this asset with the given fields replaced.
  ///
  /// Omitted arguments keep the current value, which also means the nullable
  /// fields cannot be cleared through this method.
  ToolchainReleaseAsset copyWith({
    String? id,
    String? name,
    String? fileName,
    int? sizeBytes,
    String? downloadUrl,
    String? sha256,
    String? description,
    String? version,
    String? installPath,
    List<String>? requires,
    bool? isManifestComponent,
  }) {
    return ToolchainReleaseAsset(
      id: id ?? this.id,
      name: name ?? this.name,
      fileName: fileName ?? this.fileName,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      sha256: sha256 ?? this.sha256,
      description: description ?? this.description,
      version: version ?? this.version,
      installPath: installPath ?? this.installPath,
      requires: requires == null
          ? this.requires
          : List<String>.unmodifiable(requires),
      isManifestComponent: isManifestComponent ?? this.isManifestComponent,
    );
  }

  /// Serializes this asset for the offline release cache.
  Map<String, dynamic> toCacheJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'fileName': fileName,
    'sizeBytes': sizeBytes,
    'downloadUrl': downloadUrl,
    'sha256': sha256,
    'description': description,
    'version': version,
    'installPath': installPath,
    'requires': requires,
    'isManifestComponent': isManifestComponent,
  };

  /// Restores an asset from [toCacheJson].
  factory ToolchainReleaseAsset.fromCacheJson(Map<String, dynamic> json) {
    final rawRequires = json['requires'];
    final requires = rawRequires is List
        ? rawRequires.whereType<String>().toList(growable: false)
        : const <String>[];
    return ToolchainReleaseAsset(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      fileName: json['fileName'] as String? ?? '',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      downloadUrl: json['downloadUrl'] as String? ?? '',
      sha256: json['sha256'] as String?,
      description: json['description'] as String?,
      version: json['version'] as String?,
      installPath: json['installPath'] as String?,
      requires: List<String>.unmodifiable(requires),
      isManifestComponent: json['isManifestComponent'] == true,
    );
  }

  /// Parses a GitHub release asset payload.
  ///
  /// The payload is the `assets[]` entry of a GitHub release, e.g.
  /// `{"name": "rustc.tar.xz", "size": 2097152,
  /// "browser_download_url": "https://github.com/.../rustc.tar.xz",
  /// "digest": "sha256:HEX"}` where `HEX` is the hex digest of the file.
  ///
  /// When [manifestEntry] is given, the matching entry of the release
  /// manifest is merged into the asset so it carries the component `id`, the
  /// expected `sha256` digest, the `description`, the `installPath` and the
  /// `requires` relation.
  factory ToolchainReleaseAsset.fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic>? manifestEntry,
  }) {
    final asset = _$ToolchainReleaseAssetFromJson(json);

    final entry = manifestEntry;
    if (entry == null) return asset;

    final manifest = _ToolchainReleaseManifestEntry.fromJson(entry);

    // The manifest and the GitHub payload describe the same file: the larger
    // of the two sizes is used, so a stale manifest cannot make the app
    // refuse a legitimate download.
    final manifestSize = manifest.sizeBytes;

    return asset.copyWith(
      id: manifest.id ?? asset.id,
      name: manifest.name ?? asset.name,
      sizeBytes: manifestSize == null
          ? asset.sizeBytes
          : math.max(manifestSize, asset.sizeBytes),
      sha256: manifest.sha256 ?? asset.sha256,
      description: manifest.description ?? asset.description,
      version: manifest.version ?? asset.version,
      installPath: manifest.installPath ?? asset.installPath,
      requires: manifest.requires,
      isManifestComponent: true,
    );
  }

  @override
  String toString() => 'ToolchainReleaseAsset($id, $fileName)';
}

/// A published toolchain release.
@JsonSerializable(createToJson: false)
class ToolchainRelease {
  /// Git tag of the release, e.g. `clang-toolchain-v1.0.0`.
  @JsonKey(
    name: 'tag_name',
    fromJson: TolerantStringConverter.read,
    defaultValue: '',
  )
  final String tag;

  /// Human readable title of the release.
  @JsonKey(
    name: 'name',
    fromJson: TolerantStringConverter.read,
    defaultValue: '',
  )
  final String title;

  /// Version of the packaged toolchain, derived from [tag] when known.
  @JsonKey(includeFromJson: false, includeToJson: false)
  final String? version;

  /// Moment the release was published, `null` when the API omitted it.
  @TolerantDateTimeConverter()
  @JsonKey(name: 'published_at')
  final DateTime? publishedAt;

  /// Link to the release page on GitHub.
  @TolerantStringConverter()
  @JsonKey(name: 'html_url')
  final String? htmlUrl;

  /// All published files of the release, in publication order.
  ///
  /// The list is unmodifiable.
  @_ToolchainReleaseAssetsConverter()
  final List<ToolchainReleaseAsset> assets;

  /// Creates a release, copying [assets] into an unmodifiable list.
  ToolchainRelease({
    required this.tag,
    required this.title,
    this.version,
    this.publishedAt,
    this.htmlUrl,
    List<ToolchainReleaseAsset> assets = const <ToolchainReleaseAsset>[],
  }) : assets = List<ToolchainReleaseAsset>.unmodifiable(assets);

  /// The component assets of this release, in a deterministic order.
  ///
  /// An asset is a component when the release manifest describes it (the id
  /// may be new to the app) or when its id is one of
  /// [kEssentialToolchainAssetIds]. Every other published file (the release
  /// manifest, the checksum list, ...) is metadata and not an installable
  /// component. The components are reported in the order of
  /// [kEssentialToolchainAssetIds], the components the app does not know yet
  /// follow sorted by id.
  List<ToolchainReleaseAsset> get essentialAssets {
    final known = assets
        .where(
          (asset) =>
              asset.isManifestComponent ||
              kEssentialToolchainAssetIds.contains(asset.id),
        )
        .toList();
    known.sort(_compareByKnownOrder);
    return List<ToolchainReleaseAsset>.unmodifiable(known);
  }

  /// The asset in this release with component id [id], or `null`.
  ToolchainReleaseAsset? assetById(String id) {
    for (final asset in assets) {
      if (asset.id == id) return asset;
    }
    return null;
  }

  /// Direct prerequisites of [asset], merging manifest-declared `requires`
  /// with [kDefaultToolchainDependencies] without introducing cycles.
  List<String> effectiveRequires(ToolchainReleaseAsset asset) {
    final result = <String>[...asset.requires];
    final defaults = kDefaultToolchainDependencies[asset.id];
    if (defaults == null || defaults.isEmpty) {
      return List<String>.unmodifiable(result);
    }
    for (final candidate in defaults) {
      if (candidate == asset.id || result.contains(candidate)) continue;
      if (assetById(candidate) == null) continue;
      if (_canReach(candidate, asset.id)) continue;
      result.add(candidate);
    }
    return List<String>.unmodifiable(result);
  }

  /// Whether [fromId] can reach [targetId] via manifest or default edges.
  bool _canReach(String fromId, String targetId) {
    final visited = <String>{};
    final stack = <String>[fromId];
    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      if (current == targetId) return true;
      if (!visited.add(current)) continue;
      final node = assetById(current);
      if (node == null) continue;
      stack.addAll(node.requires);
      final defaults = kDefaultToolchainDependencies[current];
      if (defaults != null) {
        for (final dep in defaults) {
          if (dep != current && assetById(dep) != null) {
            stack.add(dep);
          }
        }
      }
    }
    return false;
  }

  /// Transitive list of missing prerequisites for [asset] in topological
  /// install order (excluding [asset] itself).
  List<ToolchainReleaseAsset> resolveMissingDependencies(
    ToolchainReleaseAsset asset,
    Set<String> installedIds,
  ) {
    final ordered = <ToolchainReleaseAsset>[];
    final seen = <String>{};
    final visiting = <String>{asset.id};

    void visit(ToolchainReleaseAsset node) {
      for (final reqId in effectiveRequires(node)) {
        if (installedIds.contains(reqId)) continue;
        if (visiting.contains(reqId) || seen.contains(reqId)) continue;
        final prereq = assetById(reqId);
        if (prereq == null) continue;
        visiting.add(reqId);
        visit(prereq);
        visiting.remove(reqId);
        seen.add(reqId);
        ordered.add(prereq);
      }
    }

    visit(asset);
    return List<ToolchainReleaseAsset>.unmodifiable(ordered);
  }

  /// Assets in this release that directly depend on [assetId].
  List<ToolchainReleaseAsset> directDependents(String assetId) {
    final result = <ToolchainReleaseAsset>[];
    for (final candidate in essentialAssets) {
      if (candidate.id != assetId &&
          effectiveRequires(candidate).contains(assetId)) {
        result.add(candidate);
      }
    }
    return List<ToolchainReleaseAsset>.unmodifiable(result);
  }

  /// Serializes this release for the offline release cache.
  Map<String, dynamic> toCacheJson() => <String, dynamic>{
    'tag': tag,
    'title': title,
    'version': version,
    'publishedAt': publishedAt?.toUtc().toIso8601String(),
    'htmlUrl': htmlUrl,
    'assets': assets.map((a) => a.toCacheJson()).toList(growable: false),
  };

  /// Restores a release from [toCacheJson].
  factory ToolchainRelease.fromCacheJson(Map<String, dynamic> json) {
    final rawAssets = json['assets'];
    final assets = <ToolchainReleaseAsset>[];
    if (rawAssets is List) {
      for (final raw in rawAssets) {
        if (raw is Map<String, dynamic>) {
          assets.add(ToolchainReleaseAsset.fromCacheJson(raw));
        }
      }
    }
    final publishedRaw = json['publishedAt'];
    return ToolchainRelease(
      tag: json['tag'] as String? ?? '',
      title: json['title'] as String? ?? '',
      version: json['version'] as String?,
      publishedAt: publishedRaw is String
          ? DateTime.tryParse(publishedRaw)
          : null,
      htmlUrl: json['htmlUrl'] as String?,
      assets: assets,
    );
  }

  /// Returns a copy of this release with the given fields replaced.
  ///
  /// Omitted arguments keep the current value.
  ToolchainRelease copyWith({
    String? tag,
    String? title,
    String? version,
    DateTime? publishedAt,
    String? htmlUrl,
    List<ToolchainReleaseAsset>? assets,
  }) {
    return ToolchainRelease(
      tag: tag ?? this.tag,
      title: title ?? this.title,
      version: version ?? this.version,
      publishedAt: publishedAt ?? this.publishedAt,
      htmlUrl: htmlUrl ?? this.htmlUrl,
      assets: assets ?? this.assets,
    );
  }

  /// Parses the payload of a GitHub release.
  ///
  /// The payload is the one of the `releases/latest` or
  /// `releases/tags/<tag>` endpoint.
  ///
  /// Real world payloads are tolerated: a missing `name`, `published_at`,
  /// `html_url` or `assets` list and a non numeric `size` are all handled
  /// gracefully. A payload that cannot describe a release at all (no
  /// `tag_name`, or an `assets` value that is not a list) is rejected with a
  /// [ToolchainReleaseException].
  factory ToolchainRelease.fromGitHubJson(Map<String, dynamic> json) {
    final parsed = _$ToolchainReleaseFromJson(json);
    final tag = parsed.tag;
    if (tag.isEmpty) {
      throw const ToolchainReleaseException(
        'Invalid GitHub release payload: missing "tag_name"',
      );
    }

    final rawAssets = json['assets'];
    if (rawAssets != null && rawAssets is! List) {
      throw ToolchainReleaseException(
        'Invalid GitHub release payload for "${_truncateServerText(tag)}": '
        '"assets" is not a list',
      );
    }

    return ToolchainRelease(
      tag: tag,
      title: parsed.title.isEmpty ? tag : parsed.title,
      version: _versionFromTag(tag),
      publishedAt: parsed.publishedAt,
      htmlUrl: parsed.htmlUrl,
      assets: parsed.assets,
    );
  }

  @override
  String toString() => 'ToolchainRelease($tag, ${assets.length} assets)';
}

/// A published release of the toolchain repository.
///
/// It carries only what the release picker needs. The list endpoint describes
/// every release with all of its assets, which is far too much to keep for a
/// dropdown of tags.
@JsonSerializable(createToJson: false)
class ToolchainReleaseRef {
  /// Creates a release reference.
  const ToolchainReleaseRef({
    required this.tag,
    this.title,
    this.publishedAt,
    this.isPrerelease = false,
  });

  /// Git tag of the release, e.g. `toolchain-v1.0.0`.
  @JsonKey(
    name: 'tag_name',
    fromJson: TolerantStringConverter.read,
    defaultValue: '',
  )
  final String tag;

  /// Human readable title of the release.
  @TolerantStringConverter()
  @JsonKey(name: 'name')
  final String? title;

  /// Moment the release was published, `null` when the API omitted it.
  @TolerantDateTimeConverter()
  @JsonKey(name: 'published_at')
  final DateTime? publishedAt;

  /// Whether GitHub marks the release as a prerelease.
  ///
  /// The `releases/latest` endpoint never returns a prerelease, so it is not
  /// the "latest release" of the repository.
  @JsonKey(name: 'prerelease', fromJson: _readIsTrue)
  final bool isPrerelease;

  /// Parses a release entry of the GitHub list endpoint.
  ///
  /// Returns `null` for an entry that describes no release (no tag) and for a
  /// draft: the tag endpoint does not serve a draft, so pinning it would fail.
  static ToolchainReleaseRef? fromGitHubJson(Map<String, dynamic> json) {
    if (json['draft'] == true) return null;
    final parsed = _$ToolchainReleaseRefFromJson(json);
    if (parsed.tag.isEmpty) return null;
    return parsed;
  }

  @override
  String toString() => 'ToolchainReleaseRef($tag)';
}

/// Thrown when a release cannot be discovered, parsed or downloaded.
class ToolchainReleaseException implements Exception {
  /// Human readable description of the failure.
  final String message;

  /// Creates an exception with the given [message].
  const ToolchainReleaseException(this.message);

  @override
  String toString() => 'ToolchainReleaseException: $message';
}

/// Reads the assets of a release payload, skipping the entries that are not
/// objects.
class _ToolchainReleaseAssetsConverter
    extends JsonConverter<List<ToolchainReleaseAsset>, Object?> {
  const _ToolchainReleaseAssetsConverter();

  @override
  List<ToolchainReleaseAsset> fromJson(Object? json) {
    if (json is! List) return const <ToolchainReleaseAsset>[];
    final assets = <ToolchainReleaseAsset>[];
    for (final raw in json) {
      if (raw is Map<String, dynamic>) {
        assets.add(ToolchainReleaseAsset.fromJson(raw));
      }
    }
    return assets;
  }

  @override
  Object? toJson(List<ToolchainReleaseAsset> object) => object;
}

/// A `toolchain-release.json` entry that describes one published asset.
@JsonSerializable(createToJson: false)
class _ToolchainReleaseManifestEntry {
  @TolerantStringConverter()
  final String? id;

  @TolerantStringConverter()
  final String? name;

  @TolerantIntConverter()
  @JsonKey(readValue: _readManifestSize)
  final int? sizeBytes;

  @Sha256DigestConverter()
  @JsonKey(readValue: _readManifestDigest)
  final String? sha256;

  @TolerantStringConverter()
  final String? description;

  @TolerantStringConverter()
  @JsonKey(readValue: _readManifestVersion)
  final String? version;

  @TolerantStringConverter()
  @JsonKey(readValue: _readManifestInstallPath)
  final String? installPath;

  @StringListConverter()
  final List<String> requires;

  const _ToolchainReleaseManifestEntry({
    required this.id,
    required this.name,
    required this.sizeBytes,
    required this.sha256,
    required this.description,
    required this.version,
    required this.installPath,
    required this.requires,
  });

  factory _ToolchainReleaseManifestEntry.fromJson(Map<String, dynamic> json) =>
      _$ToolchainReleaseManifestEntryFromJson(json);
}

/// Orders assets by their position in [kEssentialToolchainAssetIds].
///
/// Assets with an unknown id are sorted alphabetically by id and come after
/// the known components.
int _compareByKnownOrder(ToolchainReleaseAsset a, ToolchainReleaseAsset b) {
  final aIndex = kEssentialToolchainAssetIds.indexOf(a.id);
  final bIndex = kEssentialToolchainAssetIds.indexOf(b.id);
  if (aIndex >= 0 && bIndex >= 0) return aIndex.compareTo(bIndex);
  if (aIndex >= 0) return -1;
  if (bIndex >= 0) return 1;
  return a.id.compareTo(b.id);
}

/// Derives a stable component id from a published file name.
///
/// The canonical ids of [kEssentialToolchainAssetIds] win when the file name
/// starts with them (e.g. `clang_toolchain_aarch64.tar.xz` is the
/// `clang_toolchain` component), otherwise the file name is slugified.
String _deriveAssetId(String fileName) {
  final slug = _slugify(_stripExtension(fileName));
  for (final known in kEssentialToolchainAssetIds) {
    if (slug == known || slug.startsWith('${known}_')) return known;
  }
  return slug;
}

/// Turns a published file name into a human readable component name.
String _humanize(String fileName) {
  final base = _stripExtension(fileName);
  final words = base
      .split(RegExp(r'[_\-\s]+'))
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return fileName;
  return words
      .map((word) => word[0].toUpperCase() + word.substring(1))
      .join(' ');
}

/// The archive extensions that consist of more than one suffix.
///
/// A published toolchain archive is named `rust_std.tar.xz`: stripping only
/// the last suffix would leave `rust_std.tar` and derive the id `rust_std_tar`
/// (shown as "Rust Std Tar"). `tar.xz` is the only compound extension the
/// native installer accepts (it also accepts ZIP), so no other format is
/// treated as a toolchain archive here.
const List<String> _kCompoundExtensions = <String>['.tar.xz'];

/// Removes the directory and the extension of a published file name.
String _stripExtension(String fileName) {
  final base = fileName.split('/').last;
  final lower = base.toLowerCase();
  for (final extension in _kCompoundExtensions) {
    if (lower.endsWith(extension)) {
      return base.substring(0, base.length - extension.length);
    }
  }
  final dot = base.lastIndexOf('.');
  if (dot <= 0) return base;
  return base.substring(0, dot);
}

/// Slugifies a file name so it can be used as a component id.
String _slugify(String value) {
  final slug = value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return slug;
}

/// Reads the component id of a GitHub asset from its file name.
Object? _readAssetId(Map<dynamic, dynamic> json, String key) {
  return _deriveAssetId(TolerantStringConverter.read(json['name']) ?? '');
}

/// Reads the human readable name of a GitHub asset from its file name.
Object? _readAssetName(Map<dynamic, dynamic> json, String key) {
  return _humanize(TolerantStringConverter.read(json['name']) ?? '');
}

/// Reads the published file name of a GitHub asset.
Object? _readFileName(Map<dynamic, dynamic> json, String key) => json['name'];

/// Reads the download URL of a GitHub asset, preferring the browser URL.
Object? _readDownloadUrl(Map<dynamic, dynamic> json, String key) {
  return TolerantStringConverter.read(json['browser_download_url']) ??
      json['url'];
}

/// Reads the size of a manifest entry, tolerating both published keys.
Object? _readManifestSize(Map<dynamic, dynamic> json, String key) {
  return TolerantIntConverter.read(json['sizeBytes']) ?? json['size'];
}

/// Reads the digest of a manifest entry, tolerating both published keys.
Object? _readManifestDigest(Map<dynamic, dynamic> json, String key) {
  return Sha256DigestConverter.read(json['sha256']) ?? json['digest'];
}

/// Reads the install path of a manifest entry, tolerating both published keys.
Object? _readManifestInstallPath(Map<dynamic, dynamic> json, String key) {
  return TolerantStringConverter.read(json['installPath']) ??
      json['install_path'];
}

/// Reads the component version of a manifest entry, tolerating common keys.
Object? _readManifestVersion(Map<dynamic, dynamic> json, String key) {
  return TolerantStringConverter.read(json['version']) ??
      json['componentVersion'] ??
      json['component_version'];
}

/// Reads a JSON flag that is only `true` when the value is the boolean `true`.
bool _readIsTrue(Object? value) => value == true;

/// The maximum length of a server provided text embedded in an error message.
const int _kMaxServerTextLength = 200;

/// Shortens a server provided text so it cannot flood the user interface.
///
/// The text of a release payload (a tag, a name) is truncated to
/// [_kMaxServerTextLength] characters, the whitespace is collapsed so a
/// multi line value stays a single line.
String _truncateServerText(String text) {
  final collapsed = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.length <= _kMaxServerTextLength) return collapsed;

  var truncated = collapsed.substring(0, _kMaxServerTextLength);
  // A surrogate pair must not be cut in half.
  final last = truncated.codeUnitAt(truncated.length - 1);
  if (last >= 0xD800 && last <= 0xDBFF) {
    truncated = truncated.substring(0, truncated.length - 1);
  }
  return '$truncated…';
}

/// Extracts the toolchain version from a release tag.
///
/// `clang-toolchain-v1.0.0` yields `1.0.0`.
String? _versionFromTag(String tag) {
  final match = RegExp(r'v?(\d[\w.+-]*)$').firstMatch(tag);
  return match?.group(1);
}
