import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:rustdroid/features/toolchain/models/toolchain_release.dart';
import 'package:rustdroid/features/toolchain/services/toolchain_release_service.dart';

const String _repository = 'owner/repo';
const String _latestReleaseUrl =
    'https://api.github.com/repos/owner/repo/releases/latest';
const String _downloadBase =
    'https://github.com/owner/repo/releases/download/clang-toolchain-v1.0.0';

const String _clangDigest =
    '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';
const String _rustDigest =
    '5e884898da28047151d0e56f8dc6292773603d0d6aabbdd62a11ef721d1542d8';

/// Builds a GitHub `releases/latest` payload.
Map<String, dynamic> _releasePayload({
  String tag = 'clang-toolchain-v1.0.0',
  Object? name = 'Clang Toolchain v1.0.0',
  Object? publishedAt = '2026-10-20T12:00:00Z',
  Object? htmlUrl =
      'https://github.com/owner/repo/releases/tag/clang-toolchain-v1.0.0',
  List<Map<String, dynamic>> assets = const <Map<String, dynamic>>[],
}) {
  return <String, dynamic>{
    'url': 'https://api.github.com/repos/owner/repo/releases/1',
    'id': 4242,
    'tag_name': tag,
    'name': name,
    'draft': false,
    'prerelease': false,
    'created_at': '2026-10-20T11:00:00Z',
    'published_at': publishedAt,
    'html_url': htmlUrl,
    'assets': assets,
  };
}

/// Builds a GitHub release asset payload.
Map<String, dynamic> _assetPayload(
  String fileName, {
  Object? size = 1048576,
  Object? digest,
  Object? label,
}) {
  return <String, dynamic>{
    'url': 'https://api.github.com/repos/owner/repo/releases/assets/1',
    'id': 1,
    'name': fileName,
    'label': label,
    'uploader': <String, dynamic>{'login': 'rustdroid-ci'},
    'content_type': 'application/zip',
    'state': 'uploaded',
    'size': size,
    'digest': digest,
    'download_count': 0,
    'created_at': '2026-10-20T11:30:00Z',
    'updated_at': '2026-10-20T11:45:00Z',
    'browser_download_url': '$_downloadBase/$fileName',
  };
}

/// Builds a `toolchain-release.json` manifest payload.
Map<String, dynamic> _manifestPayload() {
  return <String, dynamic>{
    'version': '1.0.0',
    'tag': 'clang-toolchain-v1.0.0',
    'generated_at': '2026-10-20T11:50:00Z',
    'assets': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'clang_toolchain',
        'file': 'clang_toolchain_aarch64.zip',
        'name': 'Clang Toolchain (aarch64)',
        'sha256': _clangDigest,
        'size': 1048576,
        'description': 'LLVM/Clang compiler toolchain for aarch64 Android.',
        'installPath': 'clang',
      },
      <String, dynamic>{
        'id': 'rust_aarch64',
        'file': 'rust_aarch64.zip',
        'name': 'Rust Compiler & Cargo (aarch64)',
        'sha256': _rustDigest,
        'size': 2097152,
        'description': 'rustc, cargo and the aarch64 standard library.',
        'installPath': 'rust',
      },
    ],
  };
}

/// The metadata the release script publishes for an archive.
class _ScriptAssetMeta {
  const _ScriptAssetMeta({
    required this.id,
    required this.installPath,
    required this.requires,
  });

  /// The component id of the archive.
  final String id;

  /// The sub directory the archive is installed into.
  final String installPath;

  /// The ids of the components the archive requires.
  final List<String> requires;
}

/// The line that opens an entry of the `ASSET_META` table.
final RegExp _assetMetaKeyPattern = RegExp(
  r'^"(?<archive>[^"]+)"\s*:\s*\{\s*$',
);

/// The line that publishes the component id of an entry.
final RegExp _assetMetaIdPattern = RegExp(
  r'^"id"\s*:\s*"(?<value>[^"]*)"\s*,?$',
);

/// The line that publishes the install path of an entry.
final RegExp _assetMetaInstallPathPattern = RegExp(
  r'^"installPath"\s*:\s*"(?<value>[^"]*)"\s*,?$',
);

/// The line that publishes the relation of an entry.
final RegExp _assetMetaRequiresPattern = RegExp(
  r'^"requires"\s*:\s*\[(?<value>[^\]]*)\]\s*,?$',
);

/// The line that opens the `ASSET_META` table.
final RegExp _assetMetaTablePattern = RegExp(r'^\s*ASSET_META\s*=\s*\{');

/// Parses the `ASSET_META` table of the release script.
///
/// The table is a python dictionary that the release script embeds in the
/// writer of the release manifest: it maps the name of a published archive to
/// the metadata the manifest publishes for it (the component id, the install
/// path and the components the archive requires).
///
/// The table is parsed line by line, so the indentation of the script does
/// not matter. A table that cannot be parsed is an error: the contract
/// between the CI pipeline and the app must be checked, a silent mismatch
/// would ship a broken toolchain.
Map<String, _ScriptAssetMeta> _parseAssetMeta(String script) {
  final lines = script.split('\n');
  final start = lines.indexWhere(_assetMetaTablePattern.hasMatch);
  if (start < 0) {
    throw StateError('the release script publishes no "ASSET_META" table');
  }

  final entries = <String, _ScriptAssetMeta>{};
  String? archive;
  String? id;
  String? installPath;
  List<String>? requires;

  for (var index = start + 1; index < lines.length; index++) {
    final line = lines[index].trim();
    if (line.isEmpty || line.startsWith('#')) continue;

    if (archive == null) {
      final key = _assetMetaKeyPattern.firstMatch(line);
      if (key != null) {
        // The named group always takes part in the match.
        archive = key.namedGroup('archive')!;
        id = null;
        installPath = null;
        requires = null;
        continue;
      }
      // The table itself ends with a closing brace of its own.
      if (line == '}') break;
      continue;
    }

    // The entry ends with a closing brace of its own.
    if (line == '}' || line == '},') {
      if (id == null || installPath == null || requires == null) {
        throw StateError(
          'the release script publishes the archive "$archive" without a '
          'complete metadata (id: $id, installPath: $installPath, '
          'requires: $requires)',
        );
      }
      entries[archive] = _ScriptAssetMeta(
        id: id,
        installPath: installPath,
        requires: List<String>.unmodifiable(requires),
      );
      archive = null;
      continue;
    }

    final publishedId = _assetMetaIdPattern.firstMatch(line);
    if (publishedId != null) {
      id = publishedId.namedGroup('value');
      continue;
    }

    final publishedPath = _assetMetaInstallPathPattern.firstMatch(line);
    if (publishedPath != null) {
      installPath = publishedPath.namedGroup('value');
      continue;
    }

    final publishedRequires = _assetMetaRequiresPattern.firstMatch(line);
    if (publishedRequires != null) {
      requires = RegExp(r'"([^"]*)"')
          .allMatches(publishedRequires.namedGroup('value')!)
          .map((match) => match.group(1)!)
          .toList();
      continue;
    }
  }

  if (entries.isEmpty) {
    throw StateError('the "ASSET_META" table of the release script is empty');
  }
  return entries;
}

/// The root directory of the package the tests belong to.
///
/// The root is the directory that holds the `pubspec.yaml` and the `lib`
/// directory of the package. It is resolved from the entry point of the test
/// run, so the checks of the repository do not depend on the working
/// directory the tests are started in.
Directory _packageRoot() {
  final anchors = <String>[
    p.dirname(Platform.script.toFilePath()),
    Directory.current.path,
  ];

  for (final anchor in anchors) {
    var directory = Directory(anchor);
    while (true) {
      final isPackageRoot =
          File(p.join(directory.path, 'pubspec.yaml')).existsSync() &&
          Directory(p.join(directory.path, 'lib')).existsSync();
      if (isPackageRoot) return directory;

      final parent = directory.parent;
      if (parent.path == directory.path) break;
      directory = parent;
    }
  }

  fail('the root of the package could not be resolved');
}

/// Reads the release script of the repository.
///
/// The path of the script is resolved from the root of the package, so the
/// check of the contract does not depend on the working directory the tests
/// run in. A script that is not part of the checkout is an error: the
/// contract between the CI pipeline and the app cannot be checked without it.
String _readReleaseScript() {
  final script = File(
    p.join(_packageRoot().path, 'scripts', 'build_clang_toolchain.sh'),
  );
  if (!script.existsSync()) {
    fail('the release script is not part of this checkout (${script.path})');
  }
  return script.readAsStringSync();
}

void main() {
  group('ToolchainRelease parsing', () {
    test('parses a realistic GitHub releases/latest payload', () async {
      final client = MockClient((request) async {
        if (request.url.toString() != _latestReleaseUrl) {
          // The release publishes no manifest, the checksum list is asked
          // for as the fallback of the digests.
          return http.Response('not found', 404);
        }
        expect(request.headers['Accept'], 'application/vnd.github+json');
        expect(request.headers['X-GitHub-Api-Version'], '2022-11-28');
        expect(request.headers.containsKey('Authorization'), isFalse);

        return http.Response(
          jsonEncode(
            _releasePayload(
              assets: <Map<String, dynamic>>[
                _assetPayload(
                  'clang_toolchain_aarch64.zip',
                  size: 1048576,
                  digest: 'sha256:$_clangDigest',
                ),
                _assetPayload(
                  'rust_aarch64.zip',
                  size: 2097152,
                  digest: 'sha256:$_rustDigest',
                ),
                _assetPayload('SHA256SUMS', size: 512),
              ],
            ),
          ),
          200,
        );
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      expect(release.tag, 'clang-toolchain-v1.0.0');
      expect(release.title, 'Clang Toolchain v1.0.0');
      expect(release.version, '1.0.0');
      expect(release.publishedAt, DateTime.utc(2026, 10, 20, 12));
      expect(
        release.htmlUrl,
        'https://github.com/owner/repo/releases/tag/clang-toolchain-v1.0.0',
      );
      expect(release.assets, hasLength(3));

      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      expect(clang.id, 'clang_toolchain');
      expect(clang.name, 'Clang Toolchain Aarch64');
      expect(clang.sizeBytes, 1048576);
      expect(clang.sizeMb, closeTo(1.0, 0.0001));
      expect(clang.downloadUrl, '$_downloadBase/clang_toolchain_aarch64.zip');
      // The digest of the asset is the hex part of "sha256:<hex>".
      expect(clang.sha256, _clangDigest);

      final rust = release.assets.firstWhere(
        (asset) => asset.fileName == 'rust_aarch64.zip',
      );
      expect(rust.id, 'rust_aarch64');
      expect(rust.sha256, _rustDigest);
      expect(rust.sizeBytes, 2097152);
      expect(rust.sizeMb, closeTo(2.0, 0.0001));
    });

    test('tolerates missing optional fields and a non numeric size', () {
      final release = ToolchainRelease.fromGitHubJson(
        _releasePayload(
          name: null,
          publishedAt: null,
          htmlUrl: null,
          assets: <Map<String, dynamic>>[
            _assetPayload('rust_analyzer.zip', size: '2048'),
          ],
        ),
      );

      expect(release.title, 'clang-toolchain-v1.0.0');
      expect(release.publishedAt, isNull);
      expect(release.htmlUrl, isNull);
      expect(release.assets, hasLength(1));
      expect(release.assets.first.sizeBytes, 2048);
      expect(release.assets.first.id, 'rust_analyzer');
    });

    test('derives the component id of a tar.xz archive', () {
      final release = ToolchainRelease.fromGitHubJson(
        _releasePayload(
          assets: <Map<String, dynamic>>[
            _assetPayload('rust_std.tar.xz'),
            _assetPayload('shell_utils_aarch64.tar.xz'),
            _assetPayload('git_aarch64.tar.xz'),
            _assetPayload('RUST_ANALYZER.TAR.XZ'),
          ],
        ),
      );

      expect(
        release.assets.map((asset) => asset.id).toList(),
        equals(<String>[
          'rust_std',
          'shell_utils',
          'git_aarch64',
          'rust_analyzer',
        ]),
      );
      // The compound extension is stripped as a whole: the archive is not
      // displayed as "Rust Std Tar". The suffix match ignores the case; the
      // display keeps the case of the published name.
      expect(release.assets.first.name, equals('Rust Std'));
      expect(release.assets.last.name, equals('RUST ANALYZER'));
    });

    test('derives the component id of every published archive', () {
      const archives = <String, String>{
        'clang_toolchain_aarch64.tar.xz': 'clang_toolchain',
        'linker_tools.tar.xz': 'linker_tools',
        'rust_std.tar.xz': 'rust_std',
        'rustc.tar.xz': 'rustc',
        'cargo.tar.xz': 'cargo',
        'rust_analyzer.tar.xz': 'rust_analyzer',
        'rust_src.tar.xz': 'rust_src',
        'clippy_fmt.tar.xz': 'clippy_fmt',
        'git_aarch64.tar.xz': 'git_aarch64',
        'shell_utils_aarch64.tar.xz': 'shell_utils',
        'curl_aarch64.tar.xz': 'curl_aarch64',
      };

      for (final entry in archives.entries) {
        final asset = ToolchainReleaseAsset.fromJson(_assetPayload(entry.key));
        expect(asset.id, equals(entry.value), reason: entry.key);
        expect(
          kEssentialToolchainAssetIds,
          contains(entry.value),
          reason: 'the app does not know the "${entry.value}" component',
        );
      }
    });

    test('rejects a payload without a tag name', () async {
      final client = MockClient(
        (request) async =>
            http.Response(jsonEncode(_releasePayload(tag: '')), 200),
      );
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      await expectLater(
        service.fetchRelease(),
        throwsA(
          isA<ToolchainReleaseException>().having(
            (error) => error.message,
            'message',
            contains('tag_name'),
          ),
        ),
      );
    });

    test('rejects a payload whose assets are not a list', () async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode(<String, dynamic>{'tag_name': 'v1.0.0', 'assets': 'nope'}),
          200,
        ),
      );
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      await expectLater(
        service.fetchRelease(),
        throwsA(
          isA<ToolchainReleaseException>().having(
            (error) => error.message,
            'message',
            contains('assets'),
          ),
        ),
      );
    });

    test('truncates a long tag in an error message', () {
      final tag = 'v' * 5000;
      expect(
        () => ToolchainRelease.fromGitHubJson(<String, dynamic>{
          'tag_name': tag,
          'assets': 'not a list',
        }),
        throwsA(
          isA<ToolchainReleaseException>().having(
            (error) => error.message,
            'message',
            allOf(
              isNot(contains(tag)),
              contains('…'),
              (String message) => message.length < 400,
            ),
          ),
        ),
      );
    });

    test('exposes an unmodifiable asset list', () async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode(
            _releasePayload(
              assets: <Map<String, dynamic>>[_assetPayload('rust_aarch64.zip')],
            ),
          ),
          200,
        ),
      );
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      expect(
        () => release.assets.add(release.assets.first),
        throwsUnsupportedError,
      );
    });
  });

  group('ToolchainReleaseAsset.requires', () {
    test('parses the relation published by the release manifest', () {
      final asset = ToolchainReleaseAsset.fromJson(
        _assetPayload('clippy_fmt.zip'),
        manifestEntry: <String, dynamic>{
          'id': 'clippy_fmt',
          'file': 'clippy_fmt.zip',
          'requires': <String>['rust_aarch64'],
        },
      );

      expect(asset.id, 'clippy_fmt');
      expect(asset.requires, <String>['rust_aarch64']);
    });

    test('parses a relation of several assets', () {
      final asset = ToolchainReleaseAsset.fromJson(
        _assetPayload('linker_tools.zip'),
        manifestEntry: <String, dynamic>{
          'id': 'linker_tools',
          'requires': <String>['clang_toolchain', 'rust_aarch64'],
        },
      );

      expect(asset.requires, <String>['clang_toolchain', 'rust_aarch64']);
    });

    test('defaults to an empty relation for a plain GitHub asset', () {
      final asset = ToolchainReleaseAsset.fromJson(
        _assetPayload('rust_aarch64.zip'),
      );

      expect(asset.requires, isEmpty);
    });

    test('ignores a malformed relation', () {
      final asset = ToolchainReleaseAsset.fromJson(
        _assetPayload('clippy_fmt.zip'),
        manifestEntry: <String, dynamic>{
          'id': 'clippy_fmt',
          'requires': <dynamic>['rust_aarch64', 42, '', '  ', null],
        },
      );

      expect(asset.requires, <String>['rust_aarch64']);
    });

    test('ignores a relation that is not a list', () {
      final asset = ToolchainReleaseAsset.fromJson(
        _assetPayload('clippy_fmt.zip'),
        manifestEntry: <String, dynamic>{
          'id': 'clippy_fmt',
          'requires': 'rust_aarch64',
        },
      );

      expect(asset.requires, isEmpty);
    });

    test('keeps the relation in a copy and exposes it unmodifiable', () {
      const asset = ToolchainReleaseAsset(
        id: 'clippy_fmt',
        name: 'Clippy & rustfmt',
        fileName: 'clippy_fmt.zip',
        sizeBytes: 1024,
        downloadUrl: '$_downloadBase/clippy_fmt.zip',
        requires: <String>['rust_aarch64'],
      );

      expect(asset.requires, <String>['rust_aarch64']);
      expect(
        () => asset.requires.add('clang_toolchain'),
        throwsUnsupportedError,
      );

      final copy = asset.copyWith(requires: <String>['clang_toolchain']);
      expect(copy.requires, <String>['clang_toolchain']);
      expect(() => copy.requires.add('rust_aarch64'), throwsUnsupportedError);
      // The original asset is not changed by the copy.
      expect(asset.requires, <String>['rust_aarch64']);
    });

    test('publishes the relation of every manifest entry', () async {
      final manifest = _manifestPayload();
      final assets = manifest['assets']! as List<dynamic>;
      final entries = assets.cast<Map<String, dynamic>>();
      // The CI pipeline publishes the relation of every component.
      entries.first['requires'] = <String>[];
      entries.last['requires'] = <String>['clang_toolchain'];

      final client = MockClient((request) async {
        if (request.url.toString() == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload('clang_toolchain_aarch64.zip'),
                  _assetPayload('rust_aarch64.zip'),
                  _assetPayload('toolchain-release.json', size: 1024),
                ],
              ),
            ),
            200,
          );
        }
        if (request.url.toString().endsWith('toolchain-release.json')) {
          return http.Response(jsonEncode(manifest), 200);
        }
        return http.Response('not found', 404);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      final rust = release.assets.firstWhere(
        (asset) => asset.fileName == 'rust_aarch64.zip',
      );
      expect(clang.requires, isEmpty);
      expect(rust.requires, <String>['clang_toolchain']);
    });
  });

  group('ToolchainReleaseService.fetchRelease', () {
    test('reports the status code of a failed lookup', () async {
      final client = MockClient(
        (request) async => http.Response('{"message": "Not Found"}', 404),
      );
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      await expectLater(
        service.fetchRelease(),
        throwsA(
          isA<ToolchainReleaseException>()
              .having((error) => error.message, 'message', contains('HTTP 404'))
              .having(
                (error) => error.message,
                'message',
                contains('repository "$_repository"'),
              ),
        ),
      );
    });

    test('wraps transport failures', () async {
      final client = MockClient(
        (request) async => throw const SocketException('no route to host'),
      );
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      await expectLater(
        service.fetchRelease(),
        throwsA(isA<ToolchainReleaseException>()),
      );
    });

    test('wraps a malformed response body', () async {
      final client = MockClient(
        (request) async => http.Response('not json at all', 200),
      );
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      await expectLater(
        service.fetchRelease(),
        throwsA(isA<ToolchainReleaseException>()),
      );
    });

    test('sends the bearer token when one is configured', () async {
      final client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer secret-token');
        return http.Response(jsonEncode(_releasePayload()), 200);
      });
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
        token: ' secret-token ',
      );

      await service.fetchRelease();
    });

    test('merges the release manifest into the assets', () async {
      final client = MockClient((request) async {
        if (request.url.toString() == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload(
                    'clang_toolchain_aarch64.zip',
                    digest: 'sha256:$_clangDigest',
                  ),
                  _assetPayload(
                    'rust_aarch64.zip',
                    digest: 'sha256:$_rustDigest',
                  ),
                  _assetPayload('toolchain-release.json', size: 1024),
                ],
              ),
            ),
            200,
          );
        }
        if (request.url.toString().endsWith('toolchain-release.json')) {
          return http.Response(jsonEncode(_manifestPayload()), 200);
        }
        return http.Response('not found', 404);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      expect(clang.id, 'clang_toolchain');
      expect(clang.sha256, _clangDigest);
      expect(
        clang.description,
        'LLVM/Clang compiler toolchain for aarch64 Android.',
      );
      expect(clang.installPath, 'clang');

      final rust = release.assets.firstWhere(
        (asset) => asset.fileName == 'rust_aarch64.zip',
      );
      expect(rust.id, 'rust_aarch64');
      expect(rust.sha256, _rustDigest);
      expect(rust.installPath, 'rust');

      // The manifest itself stays part of the published files.
      expect(
        release.assets.any(
          (asset) => asset.fileName == 'toolchain-release.json',
        ),
        isTrue,
      );
    });

    test('reads the filename key published by the release manifest', () async {
      final manifest = _manifestPayload();
      final entries = (manifest['assets']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      // The rustdroid-toolchain manifest publishes the human readable label
      // in "name" and the archive in "filename".
      for (final entry in entries) {
        entry['filename'] = entry.remove('file');
      }
      entries.last['requires'] = <String>['clang_toolchain'];

      final client = MockClient((request) async {
        if (request.url.toString() == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload(
                    'clang_toolchain_aarch64.zip',
                    digest: 'sha256:$_clangDigest',
                  ),
                  _assetPayload(
                    'rust_aarch64.zip',
                    digest: 'sha256:$_rustDigest',
                  ),
                  _assetPayload('toolchain-release.json', size: 1024),
                ],
              ),
            ),
            200,
          );
        }
        if (request.url.toString().endsWith('toolchain-release.json')) {
          return http.Response(jsonEncode(manifest), 200);
        }
        return http.Response('not found', 404);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      expect(clang.id, 'clang_toolchain');
      expect(clang.installPath, 'clang');

      final rust = release.assets.firstWhere(
        (asset) => asset.fileName == 'rust_aarch64.zip',
      );
      expect(rust.id, 'rust_aarch64');
      expect(rust.installPath, 'rust');
      expect(rust.requires, <String>['clang_toolchain']);
    });

    test('reads the sizeBytes key published by the release manifest', () async {
      final manifest = _manifestPayload();
      final assets = manifest['assets']! as List<dynamic>;
      // The CI pipeline publishes the size as "sizeBytes".
      for (final entry in assets.cast<Map<String, dynamic>>()) {
        entry['sizeBytes'] = entry.remove('size');
      }

      final client = MockClient((request) async {
        if (request.url.toString() == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload(
                    'clang_toolchain_aarch64.zip',
                    size: 4096,
                    digest: 'sha256:$_clangDigest',
                  ),
                  _assetPayload('toolchain-release.json', size: 1024),
                ],
              ),
            ),
            200,
          );
        }
        if (request.url.toString().endsWith('toolchain-release.json')) {
          return http.Response(jsonEncode(manifest), 200);
        }
        return http.Response('not found', 404);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      expect(clang.sizeBytes, 1048576);
    });

    test('rejects a malformed digest of the release manifest', () async {
      final manifest = _manifestPayload();
      final entries = (manifest['assets']! as List<dynamic>)
          .cast<Map<String, dynamic>>();
      // A digest that is not a hexadecimal SHA-256 digest is worthless, the
      // asset must not carry it.
      entries.first['sha256'] = 'not-a-digest';
      entries.last['sha256'] = 'sha256:${_rustDigest.substring(0, 63)}';

      final client = MockClient((request) async {
        if (request.url.toString() == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload('clang_toolchain_aarch64.zip'),
                  _assetPayload('rust_aarch64.zip'),
                  _assetPayload('toolchain-release.json', size: 1024),
                ],
              ),
            ),
            200,
          );
        }
        if (request.url.toString().endsWith('toolchain-release.json')) {
          return http.Response(jsonEncode(manifest), 200);
        }
        return http.Response('not found', 404);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      final rust = release.assets.firstWhere(
        (asset) => asset.fileName == 'rust_aarch64.zip',
      );
      // The malformed digests are treated like a missing one.
      expect(clang.sha256, isNull);
      expect(rust.sha256, isNull);
    });

    test(
      'prefers the larger of the manifest size and the asset size',
      () async {
        final manifest = _manifestPayload();
        final entries = (manifest['assets']! as List<dynamic>)
            .cast<Map<String, dynamic>>();
        // The manifest publishes a stale size, GitHub publishes the real one.
        entries.first['sizeBytes'] = 1024;
        entries.first.remove('size');
        entries.last['sizeBytes'] = 4194304;
        entries.last.remove('size');

        final client = MockClient((request) async {
          if (request.url.toString() == _latestReleaseUrl) {
            return http.Response(
              jsonEncode(
                _releasePayload(
                  assets: <Map<String, dynamic>>[
                    _assetPayload('clang_toolchain_aarch64.zip', size: 1048576),
                    _assetPayload('rust_aarch64.zip', size: 2097152),
                    _assetPayload('toolchain-release.json', size: 1024),
                  ],
                ),
              ),
              200,
            );
          }
          if (request.url.toString().endsWith('toolchain-release.json')) {
            return http.Response(jsonEncode(manifest), 200);
          }
          return http.Response('not found', 404);
        });

        final service = ToolchainReleaseService(
          client: client,
          repository: _repository,
        );
        final release = await service.fetchRelease();

        final clang = release.assets.firstWhere(
          (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
        );
        final rust = release.assets.firstWhere(
          (asset) => asset.fileName == 'rust_aarch64.zip',
        );
        // A stale manifest must not shrink the size of the asset, a download
        // would be aborted because of it.
        expect(clang.sizeBytes, 1048576);
        expect(rust.sizeBytes, 4194304);
      },
    );

    test('succeeds without a manifest and keeps the digest unknown', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode(
            _releasePayload(
              assets: <Map<String, dynamic>>[
                _assetPayload('clang_toolchain_aarch64.zip'),
              ],
            ),
          ),
          200,
        );
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      expect(release.assets, hasLength(1));
      expect(release.assets.first.sha256, isNull);
      expect(release.assets.first.installPath, isNull);
      expect(release.assets.first.id, 'clang_toolchain');
    });

    test('succeeds when the manifest is malformed', () async {
      final client = MockClient((request) async {
        if (request.url.toString() == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload('clang_toolchain_aarch64.zip'),
                  _assetPayload('toolchain-release.json'),
                ],
              ),
            ),
            200,
          );
        }
        return http.Response('this is not json', 200);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      expect(release.assets, hasLength(2));
      expect(release.assets.first.sha256, isNull);
    });

    test('refuses a manifest that is published on a foreign host', () async {
      final requested = <String>[];
      final client = MockClient((request) async {
        requested.add(request.url.toString());
        if (request.url.toString() == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload('clang_toolchain_aarch64.zip'),
                  <String, dynamic>{
                    'name': 'toolchain-release.json',
                    'size': 1024,
                    'browser_download_url':
                        'https://evil.example.com/toolchain-release.json',
                  },
                ],
              ),
            ),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      // The foreign host is never requested.
      expect(requested, <String>[_latestReleaseUrl]);
      expect(release.assets, hasLength(2));
      expect(release.assets.first.sha256, isNull);
    });

    test('follows the redirect of the manifest download', () async {
      final requested = <String>[];
      const cdnUrl =
          'https://objects.githubusercontent.com/github-production-release-asset/'
          'toolchain-release.json';
      final client = MockClient((request) async {
        final url = request.url.toString();
        requested.add(url);
        if (url == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload('clang_toolchain_aarch64.zip'),
                  _assetPayload('toolchain-release.json', size: 1024),
                ],
              ),
            ),
            200,
          );
        }
        if (url.startsWith(_downloadBase)) {
          return http.Response(
            'moved',
            302,
            headers: <String, String>{'location': cdnUrl},
          );
        }
        return http.Response(jsonEncode(_manifestPayload()), 200);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      // The redirect was followed and the manifest was applied.
      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      expect(clang.sha256, _clangDigest);
      expect(requested, contains(cdnUrl));
    });

    test('refuses a redirect of the manifest to a foreign host', () async {
      final requested = <String>[];
      final client = MockClient((request) async {
        final url = request.url.toString();
        requested.add(url);
        if (url == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload('clang_toolchain_aarch64.zip'),
                  _assetPayload('toolchain-release.json', size: 1024),
                ],
              ),
            ),
            200,
          );
        }
        return http.Response(
          'moved',
          302,
          headers: <String, String>{
            'location': 'https://evil.example.com/toolchain-release.json',
          },
        );
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      // The manifest was not applied, the digest of the asset stays unknown.
      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      expect(clang.sha256, isNull);
      // The foreign host was never requested.
      expect(
        requested.where((url) => url.contains('evil.example.com')),
        isEmpty,
      );
    });

    test('follows the redirect of the checksum list download', () async {
      final requested = <String>[];
      const cdnUrl =
          'https://objects.githubusercontent.com/github-production-release-asset/'
          'SHA256SUMS';
      final client = MockClient((request) async {
        final url = request.url.toString();
        requested.add(url);
        if (url == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload('clang_toolchain_aarch64.zip'),
                  _assetPayload('SHA256SUMS', size: 128),
                ],
              ),
            ),
            200,
          );
        }
        if (url.startsWith(_downloadBase)) {
          return http.Response(
            'moved',
            302,
            headers: <String, String>{'location': cdnUrl},
          );
        }
        return http.Response(
          '$_clangDigest  clang_toolchain_aarch64.zip\n',
          200,
        );
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      // The redirect was followed and the digest was recovered.
      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      expect(clang.sha256, _clangDigest);
      expect(requested, contains(cdnUrl));
    });

    test('rejects an invalid repository slug', () async {
      var requested = false;
      final client = MockClient((request) async {
        requested = true;
        return http.Response(jsonEncode(_releasePayload()), 200);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: 'not a slug',
      );

      await expectLater(
        service.fetchRelease(),
        throwsA(
          isA<ToolchainReleaseException>().having(
            (error) => error.message,
            'message',
            allOf(contains('not a slug'), contains('owner/repo')),
          ),
        ),
      );
      // The invalid slug is refused before a request is sent.
      expect(requested, isFalse);
    });

    test(
      'does not forward the bearer token to the manifest download',
      () async {
        String? apiAuthorization;
        String? manifestAuthorization;
        var manifestRequested = false;

        final client = MockClient((request) async {
          if (request.url.toString() == _latestReleaseUrl) {
            apiAuthorization = request.headers['Authorization'];
            return http.Response(
              jsonEncode(
                _releasePayload(
                  assets: <Map<String, dynamic>>[
                    _assetPayload('clang_toolchain_aarch64.zip'),
                    _assetPayload('toolchain-release.json', size: 1024),
                  ],
                ),
              ),
              200,
            );
          }
          manifestRequested = true;
          manifestAuthorization = request.headers['Authorization'];
          return http.Response(jsonEncode(_manifestPayload()), 200);
        });

        final service = ToolchainReleaseService(
          client: client,
          repository: _repository,
          token: 'secret-token',
        );
        final release = await service.fetchRelease();

        expect(apiAuthorization, 'Bearer secret-token');
        expect(manifestRequested, isTrue);
        // The token belongs to the API, the asset download must not carry it.
        expect(manifestAuthorization, isNull);

        final clang = release.assets.firstWhere(
          (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
        );
        expect(clang.sha256, _clangDigest);
      },
    );

    test('recovers the digests from the published checksum list', () async {
      final client = MockClient((request) async {
        if (request.url.toString() == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload('clang_toolchain_aarch64.zip'),
                  _assetPayload('rust_aarch64.zip'),
                  _assetPayload('SHA256SUMS', size: 128),
                ],
              ),
            ),
            200,
          );
        }
        if (request.url.toString().endsWith('SHA256SUMS')) {
          return http.Response(
            '$_clangDigest  clang_toolchain_aarch64.zip\n'
            '$_rustDigest  rust_aarch64.zip\n',
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      final rust = release.assets.firstWhere(
        (asset) => asset.fileName == 'rust_aarch64.zip',
      );
      expect(clang.sha256, _clangDigest);
      expect(rust.sha256, _rustDigest);
    });

    test(
      'keeps the digests unknown when the checksum list is malformed',
      () async {
        final client = MockClient((request) async {
          if (request.url.toString() == _latestReleaseUrl) {
            return http.Response(
              jsonEncode(
                _releasePayload(
                  assets: <Map<String, dynamic>>[
                    _assetPayload('clang_toolchain_aarch64.zip'),
                    _assetPayload('SHA256SUMS', size: 128),
                  ],
                ),
              ),
              200,
            );
          }
          if (request.url.toString().endsWith('SHA256SUMS')) {
            return http.Response('this is not a checksum list', 200);
          }
          return http.Response('not found', 404);
        });

        final service = ToolchainReleaseService(
          client: client,
          repository: _repository,
        );
        final release = await service.fetchRelease();

        expect(release.assets, hasLength(2));
        expect(release.assets.first.sha256, isNull);
      },
    );

    test('keeps the digests unknown when neither the manifest nor the checksum '
        'list is published', () async {
      final client = MockClient((request) async {
        if (request.url.toString() == _latestReleaseUrl) {
          return http.Response(
            jsonEncode(
              _releasePayload(
                assets: <Map<String, dynamic>>[
                  _assetPayload('clang_toolchain_aarch64.zip'),
                ],
              ),
            ),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      expect(release.assets, hasLength(1));
      expect(release.assets.first.sha256, isNull);
    });

    test('truncates a long server body in an error message', () async {
      final body = 'x' * 5000;
      final client = MockClient((request) async => http.Response(body, 200));

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      await expectLater(
        service.fetchRelease(),
        throwsA(
          isA<ToolchainReleaseException>().having(
            (error) => error.message,
            'message',
            allOf(
              // Only a short chunk of the body reaches the message.
              isNot(contains(body)),
              contains('x' * 40),
              (String message) => message.length < 400,
            ),
          ),
        ),
      );
    });

    test('truncates a long error text in an error message', () async {
      final client = MockClient(
        (request) async => throw http.ClientException('y' * 5000),
      );

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      await expectLater(
        service.fetchRelease(),
        throwsA(
          isA<ToolchainReleaseException>().having(
            (error) => error.message,
            'message',
            allOf(
              isNot(contains('y' * 5000)),
              contains('…'),
              (String message) => message.length < 400,
            ),
          ),
        ),
      );
    });
  });

  group('ToolchainRelease.essentialAssets', () {
    test('reports the known components in a deterministic order', () async {
      final client = MockClient((request) async {
        if (request.url.toString() != _latestReleaseUrl) {
          return http.Response('not found', 404);
        }
        return http.Response(
          jsonEncode(
            _releasePayload(
              assets: <Map<String, dynamic>>[
                _assetPayload('rust_analyzer.zip'),
                _assetPayload('SHA256SUMS'),
                _assetPayload('linker_tools.zip'),
                _assetPayload('clang_toolchain_aarch64.zip'),
                _assetPayload('rust_aarch64.zip'),
                _assetPayload('clippy_fmt.zip'),
                _assetPayload('toolchain-release.json'),
              ],
            ),
          ),
          200,
        );
      });

      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );
      final release = await service.fetchRelease();

      expect(
        release.essentialAssets.map((asset) => asset.id).toList(),
        orderedEquals(<String>[
          'clang_toolchain',
          'linker_tools',
          'rust_analyzer',
          'clippy_fmt',
        ]),
      );
    });

    test('reports every known component in the install order', () {
      final release = ToolchainRelease.fromGitHubJson(
        _releasePayload(
          assets: <Map<String, dynamic>>[
            for (final id in kEssentialToolchainAssetIds.reversed)
              _assetPayload('$id.tar.xz'),
            _assetPayload('SHA256SUMS'),
            _assetPayload('toolchain-release.json'),
          ],
        ),
      );

      expect(
        release.essentialAssets.map((asset) => asset.id).toList(),
        orderedEquals(kEssentialToolchainAssetIds),
      );
      // The list is an install order, a duplicated id would install twice.
      expect(
        kEssentialToolchainAssetIds.toSet(),
        hasLength(kEssentialToolchainAssetIds.length),
      );
    });

    test('is stable across differently ordered payloads', () {
      final first = ToolchainRelease.fromGitHubJson(
        _releasePayload(
          assets: <Map<String, dynamic>>[
            _assetPayload('rust_analyzer.tar.xz'),
            _assetPayload('clang_toolchain_aarch64.tar.xz'),
          ],
        ),
      );
      final second = ToolchainRelease.fromGitHubJson(
        _releasePayload(
          assets: <Map<String, dynamic>>[
            _assetPayload('clang_toolchain_aarch64.tar.xz'),
            _assetPayload('rust_analyzer.tar.xz'),
          ],
        ),
      );

      expect(
        first.essentialAssets.map((asset) => asset.id).toList(),
        orderedEquals(<String>['clang_toolchain', 'rust_analyzer']),
      );
      expect(
        second.essentialAssets.map((asset) => asset.id).toList(),
        orderedEquals(<String>['clang_toolchain', 'rust_analyzer']),
      );
    });
  });

  group('Release script contract', () {
    // The in-repo ZIP pipeline predates the rustdroid-toolchain release; the
    // app no longer consumes it. These checks still pin the manifest field
    // names the app reads and the archives the script builds.
    late String script;

    setUp(() {
      script = _readReleaseScript();
    });

    test('publishes the archive names the pipeline builds', () {
      const archives = <String>[
        'clang_toolchain_aarch64.zip',
        'rust_aarch64.zip',
        'rust_analyzer.zip',
        'clippy_fmt.zip',
        'linker_tools.zip',
      ];
      for (final archive in archives) {
        expect(
          script,
          contains(archive),
          reason: 'the release script does not build "$archive"',
        );
      }
    });

    test('writes every manifest field the app reads', () {
      const fields = <String>[
        'schemaVersion',
        'version',
        'tag',
        'publishedAt',
        'target',
        'androidApiLevel',
        'id',
        'name',
        'file',
        'sizeBytes',
        'sha256',
        'installPath',
        'requires',
        'description',
      ];
      for (final field in fields) {
        expect(
          script,
          contains('"$field"'),
          reason: 'the release manifest does not publish the "$field" field',
        );
      }
    });

    test('maps every published archive to the component the app installs', () {
      // The table of the release script is the contract between the CI
      // pipeline and the app: it names the component every published archive
      // belongs to and the components it has to be installed after. A wrong
      // relation ships a broken toolchain (clippy without the Rust compiler,
      // the linkers without the LLVM libraries), so it is pinned here.
      final published = _parseAssetMeta(script);

      const expected = <String, ({String id, List<String> requires})>{
        'clang_toolchain_aarch64.zip': (
          id: 'clang_toolchain',
          requires: <String>[],
        ),
        'rust_aarch64.zip': (id: 'rust_aarch64', requires: <String>[]),
        'rust_analyzer.zip': (id: 'rust_analyzer', requires: <String>[]),
        'clippy_fmt.zip': (
          id: 'clippy_fmt',
          requires: <String>['rust_aarch64'],
        ),
        'linker_tools.zip': (
          id: 'linker_tools',
          requires: <String>['clang_toolchain'],
        ),
      };

      // The table publishes exactly the archives the app downloads.
      expect(
        published.keys.toSet(),
        equals(expected.keys.toSet()),
        reason: 'the release script publishes another set of archives',
      );

      for (final entry in expected.entries) {
        final meta = published[entry.key]!;
        expect(
          meta.id,
          equals(entry.value.id),
          reason:
              'the archive "${entry.key}" belongs to the component '
              '"${entry.value.id}"',
        );
        expect(
          meta.requires,
          equals(entry.value.requires),
          reason:
              'the archive "${entry.key}" requires '
              '${entry.value.requires.join(", ")}',
        );
        // Every archive is rooted at the toolchain directory, the app
        // installs it into the install directory itself.
        expect(
          meta.installPath,
          isEmpty,
          reason:
              'the archive "${entry.key}" is installed into the sub directory '
              '"${meta.installPath}"',
        );
      }
    });
  });

  group('ToolchainReleaseService tag pinning and listing', () {
    test('requests the pinned tag instead of the latest release', () async {
      final requested = <Uri>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        return http.Response(jsonEncode(_releasePayload()), 200);
      });
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
        tag: 'toolchain-v1.0.0',
      );

      expect(service.releaseTag, 'toolchain-v1.0.0');
      await service.fetchRelease();

      expect(
        requested.first,
        Uri.parse(
          'https://api.github.com/repos/$_repository/releases/tags/'
          'toolchain-v1.0.0',
        ),
      );
    });

    test('url-encodes the pinned tag', () async {
      final requested = <Uri>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        return http.Response(jsonEncode(_releasePayload()), 200);
      });
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
        tag: 'release/1.0 #1',
      );

      await service.fetchRelease();

      expect(requested.first.pathSegments.last, 'release/1.0 #1');
      expect(requested.first.toString(), contains('release%2F1.0%20%231'));
    });

    test('an empty tag means the latest release', () async {
      final requested = <Uri>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        return http.Response(jsonEncode(_releasePayload()), 200);
      });
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
        tag: '   ',
      );

      expect(service.releaseTag, isNull);
      await service.fetchRelease();

      expect(requested.first.path, endsWith('/releases/latest'));
    });

    test('lists the published releases, newest first', () async {
      final client = MockClient((request) async {
        expect(request.url.queryParameters['per_page'], '100');
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            _releasePayload(tag: 'toolchain-v2.0.0'),
            _releasePayload(tag: 'toolchain-v1.0.0'),
          ]),
          200,
        );
      });
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      final releases = await service.fetchAvailableReleaseTags();

      expect(releases.map((release) => release.tag), <String>[
        'toolchain-v2.0.0',
        'toolchain-v1.0.0',
      ]);
    });

    test('follows the next page link of api.github.com only', () async {
      final requested = <Uri>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        if (request.url.queryParameters['page'] == '2') {
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              _releasePayload(tag: 'toolchain-v1.0.0'),
            ]),
            200,
          );
        }
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            _releasePayload(tag: 'toolchain-v2.0.0'),
          ]),
          200,
          headers: <String, String>{
            'link':
                '<https://api.github.com/repos/$_repository/releases'
                '?per_page=100&page=2>; rel="next", '
                '<https://api.github.com/repos/$_repository/releases'
                '?per_page=100&page=1>; rel="prev"',
          },
        );
      });
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      final releases = await service.fetchAvailableReleaseTags();

      expect(requested, hasLength(2));
      expect(requested.last.queryParameters['page'], '2');
      expect(releases.map((release) => release.tag), <String>[
        'toolchain-v2.0.0',
        'toolchain-v1.0.0',
      ]);
    });

    test('refuses to follow a next page on another host', () async {
      final requested = <Uri>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            _releasePayload(tag: 'toolchain-v1.0.0'),
          ]),
          200,
          headers: <String, String>{
            'link': '<https://evil.example.com/releases?page=2>; rel="next"',
          },
        );
      });
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      final releases = await service.fetchAvailableReleaseTags();

      expect(requested, hasLength(1));
      expect(releases, hasLength(1));
    });

    test('bounds the number of release pages', () async {
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            _releasePayload(tag: 'toolchain-v1.0.0'),
          ]),
          200,
          headers: <String, String>{
            'link':
                '<https://api.github.com/repos/$_repository/releases'
                '?per_page=100&page=${requests + 1}>; rel="next"',
          },
        );
      });
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      await service.fetchAvailableReleaseTags(maxPages: 2);

      expect(requests, 2);
    });

    test('describes a repository without releases', () async {
      final client = MockClient(
        (request) async => http.Response('not found', 404),
      );
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      await expectLater(
        service.fetchAvailableReleaseTags(),
        throwsA(
          isA<ToolchainReleaseException>().having(
            (error) => error.message,
            'message',
            contains('has no published release'),
          ),
        ),
      );
    });

    test('skips drafts, empty tags and duplicate tags', () async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode(<dynamic>[
            _releasePayload(tag: 'toolchain-v2.0.0'),
            _releasePayload(tag: 'toolchain-v2.0.0'),
            <String, dynamic>{'tag_name': '', 'name': 'Empty'},
            <String, dynamic>{
              'tag_name': 'toolchain-v3.0.0',
              'name': 'Draft',
              'draft': true,
            },
            <String, dynamic>{'tag_name': 'toolchain-v1.0.0'},
            'not a release',
          ]),
          200,
        ),
      );
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      final releases = await service.fetchAvailableReleaseTags();

      expect(releases.map((release) => release.tag), <String>[
        'toolchain-v2.0.0',
        'toolchain-v1.0.0',
      ]);
    });

    test('keeps the prerelease flag of a release', () async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'tag_name': 'toolchain-v2.0.0-rc.1',
              'prerelease': true,
            },
            <String, dynamic>{'tag_name': 'toolchain-v1.0.0'},
          ]),
          200,
        ),
      );
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      final releases = await service.fetchAvailableReleaseTags();

      expect(releases.first.isPrerelease, isTrue);
      expect(releases.last.isPrerelease, isFalse);
    });

    test('refuses a downgraded or lookalike next page', () async {
      for (final String link in <String>[
        '<http://api.github.com/repos/$_repository/releases?page=2>',
        '<https://api.github.com.evil.example/releases?page=2>',
        '<https://api.github.com:8443/repos/$_repository/releases?page=2>',
        '<https://user@api.github.com/repos/$_repository/releases?page=2>',
      ]) {
        final requested = <Uri>[];
        final client = MockClient((request) async {
          requested.add(request.url);
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              _releasePayload(tag: 'toolchain-v1.0.0'),
            ]),
            200,
            headers: <String, String>{'link': '$link; rel="next"'},
          );
        });
        final service = ToolchainReleaseService(
          client: client,
          repository: _repository,
        );

        await service.fetchAvailableReleaseTags();

        expect(requested, hasLength(1), reason: 'followed "$link"');
      }
    });

    test('keeps the first page when a later page fails', () async {
      final client = MockClient((request) async {
        if (request.url.queryParameters['page'] == '2') {
          return http.Response('rate limited', 403);
        }
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            _releasePayload(tag: 'toolchain-v2.0.0'),
          ]),
          200,
          headers: <String, String>{
            'link':
                '<https://api.github.com/repos/$_repository/releases'
                '?per_page=100&page=2>; rel="next"',
          },
        );
      });
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
      );

      final releases = await service.fetchAvailableReleaseTags();

      expect(releases.map((release) => release.tag), <String>[
        'toolchain-v2.0.0',
      ]);
    });

    test('names the pinned tag when it does not exist', () async {
      final client = MockClient(
        (request) async => http.Response('not found', 404),
      );
      final service = ToolchainReleaseService(
        client: client,
        repository: _repository,
        tag: 'toolchain-v9.9.9',
      );

      await expectLater(
        service.fetchRelease(),
        throwsA(
          isA<ToolchainReleaseException>().having(
            (error) => error.message,
            'message',
            contains('toolchain-v9.9.9'),
          ),
        ),
      );
    });
  });

  group('ToolchainReleaseService.downloadSizeLimit', () {
    final service = ToolchainReleaseService(
      client: MockClient((_) async => http.Response('', 200)),
      repository: _repository,
    );

    ToolchainReleaseAsset asset(int sizeBytes) => ToolchainReleaseAsset(
      id: 'clang_toolchain',
      name: 'Clang Toolchain',
      fileName: 'clang_toolchain_aarch64.zip',
      sizeBytes: sizeBytes,
      downloadUrl: '$_downloadBase/clang_toolchain_aarch64.zip',
    );

    test('clamps a declared size to the hard ceiling', () {
      // 8 GiB is far above the ceiling the server metadata may not raise.
      expect(
        service.downloadSizeLimit(asset(8 * 1024 * 1024 * 1024)),
        kToolchainReleaseDownloadSizeCeilingBytes,
      );
    });

    test('an unknown size uses the ceiling', () {
      expect(
        service.downloadSizeLimit(asset(0)),
        kToolchainReleaseDownloadSizeCeilingBytes,
      );
    });

    test('a small declared size gets a tolerance', () {
      final limit = service.downloadSizeLimit(asset(1024));
      expect(limit, greaterThan(1024));
      expect(limit, lessThanOrEqualTo(kToolchainReleaseDownloadSizeCeilingBytes));
    });
  });

  group('Toolchain dependency graph', () {
    ToolchainReleaseAsset makeAsset(
      String id, {
      List<String> requires = const <String>[],
    }) => ToolchainReleaseAsset(
      id: id,
      name: id,
      fileName: '$id.tar.xz',
      sizeBytes: 1024,
      downloadUrl: '$_downloadBase/$id.tar.xz',
      requires: requires,
      isManifestComponent: true,
    );

    test('enriches rustc with linker_tools and leaves cargo without curl', () {
      final release = ToolchainRelease(
        tag: 'toolchain-v0.2.2',
        title: 'v0.2.2',
        assets: [
          makeAsset('clang_toolchain'),
          makeAsset('linker_tools', requires: ['clang_toolchain']),
          makeAsset('rust_std'),
          makeAsset('rustc', requires: ['rust_std']),
          makeAsset('cargo', requires: ['rustc']),
          makeAsset('curl_aarch64'),
        ],
      );

      final rustc = release.assetById('rustc')!;
      final cargo = release.assetById('cargo')!;

      expect(release.effectiveRequires(rustc), ['rust_std', 'linker_tools']);
      expect(release.effectiveRequires(cargo), ['rustc']);
      expect(
        release.resolveMissingDependencies(rustc, const <String>{}).map((a) => a.id),
        ['rust_std', 'clang_toolchain', 'linker_tools'],
      );
      expect(
        release.directDependents('rustc').map((a) => a.id),
        ['cargo'],
      );
    });

    test('never introduces a cycle when manifest reverses a default edge', () {
      final release = ToolchainRelease(
        tag: 'toolchain-custom',
        title: 'custom',
        assets: [
          makeAsset('clang_toolchain', requires: ['linker_tools']),
          makeAsset('linker_tools'),
        ],
      );

      final linker = release.assetById('linker_tools')!;
      // Default linker_tools -> clang_toolchain would form a cycle, so skip it.
      expect(release.effectiveRequires(linker), isEmpty);
    });
  });
}
