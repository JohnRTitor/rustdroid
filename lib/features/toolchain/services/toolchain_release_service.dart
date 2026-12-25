import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:http/http.dart' as http;
import 'package:http/retry.dart';
import 'package:http_parser/http_parser.dart';
import 'package:path/path.dart' as p;

import '../../../core/services/app_logger.dart';
import '../models/toolchain_release.dart';

final Logger _log = appLogger('toolchain.release');

/// Default GitHub repository that hosts the published toolchain releases.
///
/// Override at build time with
/// `flutter build apk --dart-define=RUSTDROID_TOOLCHAIN_REPO=owner/repo`, or
/// at runtime in the advanced section of the settings.
const String kToolchainReleaseRepository = String.fromEnvironment(
  'RUSTDROID_TOOLCHAIN_REPO',
  defaultValue: 'JohnRTitor/rustdroid-toolchain',
);

/// Name of the machine readable manifest published with every toolchain
/// release.
///
/// The manifest lists the published components and their SHA-256 digests and
/// is merged into the release assets by [ToolchainReleaseService].
const String kToolchainReleaseManifestFile = 'toolchain-release.json';

/// Name of the checksum list published with every toolchain release.
///
/// The list holds one `<digest>  <file>` line per published file, the format
/// of the `sha256sum` tool. It is the fallback for the digests of the
/// manifest.
const String kToolchainReleaseChecksumsFile = 'SHA256SUMS';

/// The tolerance added to the size an asset declares.
///
/// The size published by GitHub is the size of the uploaded file; a server
/// that serves a slightly different size is tolerated, a grossly oversized
/// response is not.
const int _kDownloadSizeToleranceBytes = 1024 * 1024;

/// The hard ceiling of a release asset download.
///
/// The size a release declares is metadata that the server controls: it must
/// never be able to raise the limit of a download without bounds. The limit
/// of a download is therefore always clamped to this ceiling.
const int kToolchainReleaseDownloadSizeCeilingBytes = 2 * 1024 * 1024 * 1024;

/// The maximum number of redirects that are followed while downloading.
///
/// GitHub redirects the download of a release asset to its CDN
/// (`objects.githubusercontent.com`), which is a single hop. A chain of
/// redirects is bounded, so a malicious server cannot bounce the app around.
const int _kMaxDownloadRedirects = 5;

/// The maximum length of a server provided text embedded in an error message.
const int _kMaxServerTextLength = 200;

/// The largest manifest or checksum list that is accepted (4 MiB).
///
/// The metadata of a release is small: a response that grows beyond this cap
/// is not a manifest and is refused instead of filling the memory.
const int _kMaxTextDownloadBytes = 4 * 1024 * 1024;

/// The number of releases that are requested per page of the tag list.
const int _kReleaseListPageSize = 100;

/// The maximum number of release pages the tag list fetches.
const int _kMaxReleaseListPages = 3;

/// Matches a valid `owner/repo` repository slug.
final RegExp _repositorySlugPattern = RegExp(
  r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$',
);

/// Tells whether [slug] is a valid `owner/repo` repository slug.
bool isValidToolchainRepositorySlug(String slug) {
  return _repositorySlugPattern.hasMatch(slug);
}

/// Client for the GitHub Releases API.
///
/// The service discovers the configured toolchain release (the latest
/// published one unless a tag is pinned), merges the release manifest into its
/// assets and downloads the metadata of the release. The archives themselves
/// are streamed to disk by the Rust core, not by this service.
class ToolchainReleaseService {
  final http.Client _client;
  final String _repository;
  final String? _tag;
  final String? _token;
  final bool _ownsClient;

  /// Creates a service talking to the releases of [repository].
  ///
  /// When [tag] is given, the release with that tag is used instead of the
  /// latest published one. An optional [token] is sent as a bearer token,
  /// which lifts the GitHub API rate limit and allows private repositories
  /// to be read. When no [client] is given the service creates (and owns)
  /// its own, wrapped in a [RetryClient] so a transient 429/5xx or a broken
  /// connection is retried instead of failing the lookup.
  ToolchainReleaseService({
    http.Client? client,
    this._repository = kToolchainReleaseRepository,
    String? tag,
    String? token,
  }) : _client =
           client ??
           RetryClient(
             http.Client(),
             retries: 2,
             when: (response) =>
                 response.statusCode == 429 || response.statusCode >= 500,
             whenError: (error, _) =>
                 error is http.ClientException ||
                 error is SocketException ||
                 error is TimeoutException,
           ),
       _tag = _normalizeTag(tag),
       _token = (token != null && token.trim().isNotEmpty)
           ? token.trim()
           : null,
       _ownsClient = client == null;

  /// The `owner/repo` slug the toolchain releases are published to.
  String get repository => _repository;

  /// The pinned release tag, `null` when the latest release is used.
  String? get releaseTag => _tag;

  /// Fetches the release of [repository] that is used.
  ///
  /// The latest published release is fetched unless a [releaseTag] was
  /// pinned when the service was created.
  ///
  /// When the release publishes a `toolchain-release.json` manifest, the
  /// manifest is downloaded and merged into the assets so every component
  /// carries its id, its expected SHA-256 digest, its description, its
  /// install path and the assets it requires. A missing or malformed
  /// manifest is not an error: the digests of the published `SHA256SUMS`
  /// list are used instead and, when that list is missing as well, the
  /// release is returned with the plain GitHub asset list.
  ///
  /// Throws a [ToolchainReleaseException] when the release cannot be
  /// fetched or parsed.
  Future<ToolchainRelease> fetchRelease() async {
    _checkRepository();

    final Uri uri;
    final String? tag = _tag;
    if (tag == null) {
      uri = Uri.parse(
        'https://api.github.com/repos/$_repository/releases/latest',
      );
    } else {
      uri = Uri.parse(
        'https://api.github.com/repos/$_repository/releases/tags/'
        '${Uri.encodeComponent(tag)}',
      );
    }

    final http.Response response = await _getApi(uri);
    final Map<String, dynamic> payload = _decodeObject(response, tag: tag);

    final release = ToolchainRelease.fromGitHubJson(payload);
    return _mergeManifest(release, payload);
  }

  /// Fetches the published releases of [repository], newest first.
  ///
  /// The list is used to offer the tags that can be pinned. It is paginated:
  /// up to [maxPages] pages of [_kReleaseListPageSize] releases are fetched,
  /// so a repository with a long release history cannot make the app issue
  /// requests without bound. Drafts and entries that describe no release are
  /// skipped and a tag is listed once.
  ///
  /// Throws a [ToolchainReleaseException] when the first page cannot be
  /// fetched. A later page only adds older releases: its failure stops the
  /// listing and keeps what was fetched.
  Future<List<ToolchainReleaseRef>> fetchAvailableReleaseTags({
    int maxPages = _kMaxReleaseListPages,
  }) async {
    _checkRepository();

    final releases = <ToolchainReleaseRef>[];
    final seenTags = <String>{};
    Uri uri = Uri.parse(
      'https://api.github.com/repos/$_repository/releases'
      '?per_page=$_kReleaseListPageSize',
    );

    for (var page = 0; page < maxPages; page++) {
      final http.Response response;
      final List<dynamic> payload;
      try {
        response = await _getApi(uri);
        if (response.statusCode != 200) {
          throw ToolchainReleaseException(
            _describeLookupFailure(response.statusCode),
          );
        }
        payload = _decodeList(response);
      } catch (error) {
        if (page == 0) rethrow;
        _log.warning('Stopping the release list after page $page: $error');
        break;
      }

      for (final raw in payload) {
        if (raw is! Map<String, dynamic>) continue;
        final release = ToolchainReleaseRef.fromGitHubJson(raw);
        if (release == null || !seenTags.add(release.tag)) continue;
        releases.add(release);
      }

      final Uri? next = _nextPage(response);
      if (next == null) break;
      uri = next;
    }

    return List<ToolchainReleaseRef>.unmodifiable(releases);
  }

  /// Performs the API request [uri] and returns the response.
  ///
  /// A transport failure is reported as a [ToolchainReleaseException].
  Future<http.Response> _getApi(Uri uri) async {
    try {
      return await _client.get(uri, headers: _apiHeaders);
    } catch (error) {
      throw ToolchainReleaseException(
        'GitHub release lookup failed: ${_sanitizeServerText('$error')}',
      );
    }
  }

  /// Refuses an invalid repository before any request is made.
  void _checkRepository() {
    if (isValidToolchainRepositorySlug(_repository)) return;
    throw ToolchainReleaseException(
      'Invalid toolchain release repository "$_repository": '
      'expected the "owner/repo" form',
    );
  }

  /// Decodes the JSON object of [response].
  ///
  /// A failed status and a malformed body are reported as a
  /// [ToolchainReleaseException]. [tag] names the pinned release of the
  /// lookup, if any.
  Map<String, dynamic> _decodeObject(http.Response response, {String? tag}) {
    if (response.statusCode != 200) {
      throw ToolchainReleaseException(
        _describeLookupFailure(response.statusCode, tag: tag),
      );
    }
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('release payload is not a JSON object');
      }
      return decoded;
    } catch (error) {
      throw ToolchainReleaseException(
        'GitHub release lookup failed: malformed response body '
        '(${_sanitizeServerText('$error')})',
      );
    }
  }

  /// Decodes the JSON list of [response].
  ///
  /// A malformed body is reported as a [ToolchainReleaseException], the
  /// status is checked by the caller.
  List<dynamic> _decodeList(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! List<dynamic>) {
        throw const FormatException('release list is not a JSON array');
      }
      return decoded;
    } catch (error) {
      throw ToolchainReleaseException(
        'GitHub release lookup failed: malformed response body '
        '(${_sanitizeServerText('$error')})',
      );
    }
  }

  /// The URI of the next page of a paginated response, `null` when the last
  /// page was fetched.
  ///
  /// Only a `https` link to `api.github.com` is followed: the bearer token is
  /// sent with the request, so the `Link` header must never be able to send it
  /// to another host.
  Uri? _nextPage(http.Response response) {
    final String? header = _headerValue(response, 'link');
    if (header == null) return null;

    final RegExpMatch? match = RegExp(r'<([^>]+)>\s*;\s*rel="next"')
        .firstMatch(header);
    if (match == null) return null;

    final Uri? next = Uri.tryParse(match.group(1)!.trim());
    if (next == null) return null;
    if (next.scheme != 'https' ||
        next.host != 'api.github.com' ||
        (next.hasPort && next.port != 443) ||
        next.userInfo.isNotEmpty) {
      _log.warning('Refusing to follow an untrusted release page link: $next');
      return null;
    }
    return next;
  }

  /// Closes the HTTP client when it is owned by this service.
  void close() {
    if (_ownsClient) _client.close();
  }

  /// Sends the request for a published file and follows the redirects.
  ///
  /// `package:http` follows the redirects transparently, which would only
  /// check the first URL against the allow list: a redirect to a foreign
  /// host would be followed without any check at all. The redirects are
  /// therefore followed by this method, and every hop is validated like the
  /// first URL: only `https` URLs of an allowed host are requested, a
  /// downgrade to `http://` is refused.
  ///
  /// [description] names the file that is downloaded (e.g. `the release
  /// manifest "toolchain-release.json"`), it is part of the error messages.
  ///
  /// At most [_kMaxDownloadRedirects] redirects are followed, a longer chain
  /// is refused.
  Future<http.StreamedResponse> _sendDownloadRequest(
    Uri uri,
    String description,
  ) async {
    var target = uri;
    for (var hop = 0; hop <= _kMaxDownloadRedirects; hop++) {
      final request = http.Request('GET', target);
      // The redirects are followed by this method, not by the client.
      request.followRedirects = false;
      // The download headers carry no `Authorization`: the assets are public
      // files, the API token must not leak to the CDN of GitHub.
      request.headers.addAll(_downloadHeaders);

      final response = await _client.send(request);
      if (!_isRedirectStatus(response.statusCode)) return response;

      final location = _headerValue(response, 'location');
      await _drainQuietly(response);

      if (location == null || location.trim().isEmpty) {
        throw ToolchainReleaseException(
          'Download of $description failed: the server answered '
          'HTTP ${response.statusCode} without a redirect target',
        );
      }
      if (hop == _kMaxDownloadRedirects) {
        throw ToolchainReleaseException(
          'Download of $description failed: the server redirected more than '
          '$_kMaxDownloadRedirects times',
        );
      }

      target = _trustedDownloadUri(
        _resolveRedirect(target, location.trim(), description),
        description: 'the redirect target of $description',
      );
    }

    throw ToolchainReleaseException(
      'Download of $description failed: the server redirected more than '
      '$_kMaxDownloadRedirects times',
    );
  }

  /// Resolves the redirect target [location] against the URL [base].
  ///
  /// A relative target is resolved against the URL the redirect came from, an
  /// absolute target is used as it is. A malformed target is refused.
  String _resolveRedirect(Uri base, String location, String description) {
    try {
      return base.resolve(location).toString();
    } catch (error) {
      throw ToolchainReleaseException(
        'Download of $description failed: the redirect target is malformed '
        '(${_sanitizeServerText('$error')})',
      );
    }
  }

  /// Downloads the text of [uri] and returns it.
  ///
  /// The download follows the redirects itself and validates every hop
  /// against the allow list of the download hosts, exactly like the download
  /// of a release asset does: the manifest and the checksum list carry the
  /// digest and the install path that gate the installation, a redirect to a
  /// foreign host must not be followed.
  ///
  /// A failed download is not an error: `null` is returned and the caller
  /// degrades to "no manifest" respectively "no digest". The failure is
  /// reported through the debug log, it never escapes this method.
  Future<String?> _downloadText(Uri uri, {required String description}) async {
    final http.StreamedResponse response;
    try {
      response = await _sendDownloadRequest(uri, description);
    } on ToolchainReleaseException catch (error) {
      _log.warning(
        '${_sentence(description)} could not be downloaded: ${error.message}',
      );
      return null;
    } catch (error) {
      _log.warning(
        '${_sentence(description)} could not be downloaded: '
        '${_sanitizeServerText('$error')}',
      );
      return null;
    }

    if (response.statusCode != 200) {
      // The body of a failed download is not used, but it has to be read so
      // the connection is returned to the idle pool of the client.
      await _drainQuietly(response);
      _log.warning(
        '${_sentence(description)} could not be downloaded: '
        'HTTP ${response.statusCode}',
      );
      return null;
    }

    try {
      // The manifest is small: anything bigger than the cap is not a
      // manifest and must not fill the memory of the device.
      final List<int> bytes = <int>[];
      await for (final List<int> chunk in response.stream) {
        bytes.addAll(chunk);
        if (bytes.length > _kMaxTextDownloadBytes) {
          throw const ToolchainReleaseException(
            'the response is larger than the allowed manifest size',
          );
        }
      }
      return utf8.decode(bytes, allowMalformed: true);
    } catch (error) {
      _log.warning(
        '${_sentence(description)} could not be read: '
        '${_sanitizeServerText('$error')}',
      );
      return null;
    }
  }

  /// Headers sent with every request against the GitHub API.
  ///
  /// The bearer token belongs to the API only, it is never sent to a
  /// release asset (see [_downloadHeaders]).
  Map<String, String> get _apiHeaders => <String, String>{
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  /// Headers sent with the download of the release metadata (the manifest and
  /// the checksum list).
  ///
  /// The `Authorization` header is deliberately missing: the release metadata
  /// are public files that GitHub redirects to its CDN
  /// (`objects.githubusercontent.com`). Forwarding the API token would leak
  /// it to that host, where it is not needed at all.
  Map<String, String> get _downloadHeaders => const <String, String>{
    'Accept': '*/*',
  };

  /// Downloads the release manifest and merges it into [release].
  ///
  /// The manifest is downloaded like a release asset: the redirects are
  /// followed by the service itself and every hop is validated against the
  /// allow list of the download hosts.
  ///
  /// A manifest that cannot be applied (missing, refused, not a JSON object
  /// or without any asset entry) is not an error: the digests of the
  /// published checksum list are used instead.
  Future<ToolchainRelease> _mergeManifest(
    ToolchainRelease release,
    Map<String, dynamic> payload,
  ) async {
    final manifestAsset = _findAssetByFileName(
      release,
      kToolchainReleaseManifestFile,
    );
    if (manifestAsset == null || manifestAsset.downloadUrl.isEmpty) {
      _log.warning(
        'The toolchain release publishes no "$kToolchainReleaseManifestFile" '
        'manifest, the published checksums are used instead.',
      );
      return _applyChecksums(release);
    }

    final Uri uri;
    try {
      uri = _trustedDownloadUri(
        manifestAsset.downloadUrl,
        description: 'the release manifest "$kToolchainReleaseManifestFile"',
      );
    } on ToolchainReleaseException catch (error) {
      _log.warning(
        'The toolchain release manifest was refused: ${error.message}',
      );
      return _applyChecksums(release);
    }

    final Map<String, dynamic> manifest;
    final body = await _downloadText(
      uri,
      description: 'the release manifest "$kToolchainReleaseManifestFile"',
    );
    if (body == null) {
      return _applyChecksums(release);
    }

    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('release manifest is not a JSON object');
      }
      manifest = decoded;
    } catch (error) {
      _log.warning(
        'The toolchain release manifest could not be read '
        '(${_sanitizeServerText('$error')}), the published checksums are used '
        'instead.',
      );
      return _applyChecksums(release);
    }

    final entries = _manifestEntries(manifest);
    if (entries.isEmpty) {
      _log.warning(
        'The toolchain release manifest describes no asset, the published '
        'checksums are used instead.',
      );
      return _applyChecksums(release);
    }

    return _applyManifest(release, manifest, entries, payload);
  }

  /// Fills the digests of the assets from the published checksum list.
  ///
  /// The checksum list is the fallback for the digests of the manifest: it
  /// is used when the manifest is missing or cannot be applied. It is
  /// downloaded like a release asset: the redirects are followed by the
  /// service itself and every hop is validated against the allow list of the
  /// download hosts.
  ///
  /// A missing or malformed checksum list is not an error, the digests simply
  /// stay unknown.
  Future<ToolchainRelease> _applyChecksums(ToolchainRelease release) async {
    final checksumAsset = _findAssetByFileName(
      release,
      kToolchainReleaseChecksumsFile,
    );
    if (checksumAsset == null || checksumAsset.downloadUrl.isEmpty) {
      _log.warning(
        'The toolchain release publishes no "$kToolchainReleaseChecksumsFile" '
        'checksum list, the digests of the assets stay unknown.',
      );
      return release;
    }

    final Uri uri;
    try {
      uri = _trustedDownloadUri(
        checksumAsset.downloadUrl,
        description:
            'the release checksum list "$kToolchainReleaseChecksumsFile"',
      );
    } on ToolchainReleaseException catch (error) {
      _log.warning(
        'The toolchain release checksum list was refused: ${error.message}',
      );
      return release;
    }

    final body = await _downloadText(
      uri,
      description:
          'the release checksum list "$kToolchainReleaseChecksumsFile"',
    );
    if (body == null) {
      return release;
    }

    final digests = _parseChecksums(body);
    if (digests.isEmpty) {
      _log.warning(
        'The toolchain release checksum list is malformed, the digests of the '
        'assets stay unknown.',
      );
      return release;
    }

    final merged = release.assets.map((asset) {
      if (asset.sha256 != null) return asset;
      final digest = digests[asset.fileName.toLowerCase()];
      if (digest == null) return asset;
      return asset.copyWith(sha256: digest);
    }).toList();

    return release.copyWith(assets: merged);
  }

  /// Merges the manifest entries into the assets of [release].
  ToolchainRelease _applyManifest(
    ToolchainRelease release,
    Map<String, dynamic> manifest,
    Map<String, Map<String, dynamic>> entries,
    Map<String, dynamic> payload,
  ) {
    final rawAssets = _rawAssetsByFileName(payload);
    final merged = <ToolchainReleaseAsset>[];
    for (final asset in release.assets) {
      final key = asset.fileName.toLowerCase();
      final entry = entries[key];
      final raw = rawAssets[key];
      if (entry == null || raw == null) {
        merged.add(asset);
        continue;
      }
      merged.add(ToolchainReleaseAsset.fromJson(raw, manifestEntry: entry));
    }

    return release.copyWith(
      assets: merged,
      version: _readManifestString(manifest['version']) ?? release.version,
    );
  }

  /// Maps the manifest entries by the file name they describe.
  Map<String, Map<String, dynamic>> _manifestEntries(
    Map<String, dynamic> manifest,
  ) {
    final rawAssets = manifest['assets'];
    if (rawAssets is! List) return const <String, Map<String, dynamic>>{};

    final entries = <String, Map<String, dynamic>>{};
    for (final raw in rawAssets) {
      if (raw is! Map<String, dynamic>) continue;
      final fileName =
          _readManifestString(raw['file']) ??
          _readManifestString(raw['filename']) ??
          _readManifestString(raw['fileName']) ??
          _readManifestString(raw['name']);
      if (fileName == null) continue;
      entries[fileName.toLowerCase()] = raw;
    }
    return entries;
  }

  /// Maps the raw release assets by their file name.
  Map<String, Map<String, dynamic>> _rawAssetsByFileName(
    Map<String, dynamic> payload,
  ) {
    final rawAssets = payload['assets'];
    if (rawAssets is! List) return const <String, Map<String, dynamic>>{};

    final assets = <String, Map<String, dynamic>>{};
    for (final raw in rawAssets) {
      if (raw is! Map<String, dynamic>) continue;
      final fileName = _readManifestString(raw['name']);
      if (fileName == null) continue;
      assets[fileName.toLowerCase()] = raw;
    }
    return assets;
  }

  /// Finds the asset of [release] that carries [fileName].
  ToolchainReleaseAsset? _findAssetByFileName(
    ToolchainRelease release,
    String fileName,
  ) {
    final needle = fileName.toLowerCase();
    return release.assets.firstWhereOrNull(
      (asset) => asset.fileName.toLowerCase() == needle,
    );
  }

  /// Parses a `sha256sum` checksum list into a map of file name to digest.
  ///
  /// Every line holds the digest and the name of the file it belongs to,
  /// separated by whitespace (`<digest>  <file>`). Malformed lines are
  /// ignored.
  Map<String, String> _parseChecksums(String body) {
    final digests = <String, String>{};
    for (final line in const LineSplitter().convert(body)) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;

      final separator = trimmed.indexOf(RegExp(r'\s'));
      if (separator <= 0) continue;

      final digest = trimmed.substring(0, separator).trim().toLowerCase();
      if (!_isSha256Hex(digest)) continue;

      var name = trimmed.substring(separator + 1).trim();
      // The binary mode of `sha256sum` marks the name with a star.
      if (name.startsWith('*')) name = name.substring(1);
      name = p.basename(name);
      if (name.isEmpty) continue;

      digests[name.toLowerCase()] = digest;
    }
    return digests;
  }

  /// The maximum number of bytes the download of [asset] may transfer.
  ///
  /// A known size is trusted up to a small tolerance, an unknown size is
  /// bounded by the hard ceiling. The limit is always clamped to the
  /// ceiling: the size a release declares is server controlled metadata and
  /// must never be able to raise the limit without bounds.
  int downloadSizeLimit(ToolchainReleaseAsset asset) {
    final declared = asset.sizeBytes;
    if (declared > 0) {
      return min(
        declared + _kDownloadSizeToleranceBytes,
        kToolchainReleaseDownloadSizeCeilingBytes,
      ).toInt();
    }
    return kToolchainReleaseDownloadSizeCeilingBytes;
  }

  /// Validates that [url] points at a trusted GitHub download location.
  ///
  /// Only `https` URLs served by `github.com` or by a
  /// `*.githubusercontent.com` host are accepted: the release assets are
  /// published there and GitHub redirects the download to its CDN. Every
  /// other URL is refused, the release metadata must never send the app to a
  /// foreign host.
  Uri _trustedDownloadUri(String url, {required String description}) {
    final Uri uri;
    try {
      uri = Uri.parse(url);
    } on FormatException catch (error) {
      throw ToolchainReleaseException(
        'Refusing to fetch $description: the URL is malformed '
        '(${_sanitizeServerText(error.message)})',
      );
    }

    final host = uri.host;
    if (uri.scheme != 'https') {
      throw ToolchainReleaseException(
        'Refusing to fetch $description from host "$host": '
        'only https URLs are allowed',
      );
    }
    if (!_isAllowedDownloadHost(host)) {
      throw ToolchainReleaseException(
        'Refusing to fetch $description from host "$host": '
        'the host is not allowed',
      );
    }
    if (uri.hasPort && uri.port != 443) {
      throw ToolchainReleaseException(
        'Refusing to fetch $description from host "$host": '
        'the port ${uri.port} is not allowed',
      );
    }
    return uri;
  }

  /// Describes a failed release lookup in a way that is actionable.
  ///
  /// [tag] names the pinned release of the lookup, if any.
  String _describeLookupFailure(int statusCode, {String? tag}) {
    final String reason;
    switch (statusCode) {
      case 404:
        reason = tag == null
            ? 'repository "$_repository" has no published release'
            : 'repository "$_repository" has no release with the tag "$tag"';
        break;
      case 401:
      case 403:
        reason =
            'access to repository "$_repository" was denied, check the API token';
        break;
      case 429:
        reason =
            'the GitHub API rate limit for repository "$_repository" is exhausted';
        break;
      default:
        reason = 'repository "$_repository" returned an unexpected response';
    }
    return 'GitHub release lookup failed: HTTP $statusCode ($reason)';
  }
}

/// Turns [text] into the beginning of a sentence.
String _sentence(String text) {
  if (text.isEmpty) return text;
  return text[0].toUpperCase() + text.substring(1);
}

/// Reads a non empty string of a manifest entry.
String? _readManifestString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// Tells whether [host] serves the published release assets.
///
/// GitHub serves the release assets from `github.com` and redirects the
/// download to its CDN (`objects.githubusercontent.com`).
bool _isAllowedDownloadHost(String host) {
  final normalized = host.toLowerCase();
  if (normalized == 'github.com') return true;
  return normalized.endsWith('.githubusercontent.com');
}

/// Tells whether [statusCode] asks the client to follow a redirect.
bool _isRedirectStatus(int statusCode) {
  return statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;
}

/// Reads the header [name] of [response], ignoring the case of its name.
String? _headerValue(http.BaseResponse response, String name) {
  return CaseInsensitiveMap<String>.from(response.headers)[name.toLowerCase()];
}

/// Reads the body of [response] and discards it.
///
/// The body of a redirect is not used, but it has to be read so the
/// connection can be reused for the next hop.
Future<void> _drainQuietly(http.StreamedResponse response) async {
  try {
    await response.stream.drain<void>();
  } catch (_) {
    // The body of the redirect is irrelevant, a broken body is not an error.
    return;
  }
}

/// Trims [tag], returning `null` for an empty value.
String? _normalizeTag(String? tag) {
  final String? trimmed = tag?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}

/// Tells whether [value] is a lower case hexadecimal SHA-256 digest.
bool _isSha256Hex(String value) {
  return RegExp(r'^[0-9a-f]{64}$').hasMatch(value);
}

/// Shortens a server provided text so it cannot flood the user interface.
///
/// The text of a server response (an error message, a response body) is
/// truncated to [_kMaxServerTextLength] characters and its whitespace is
/// collapsed, so a multi line body stays a single line.
String _sanitizeServerText(String text) {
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
