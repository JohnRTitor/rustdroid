import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:http/http.dart' as http;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/services/app_logger.dart';
import '../../../src/rust/api/project.dart' as rust_api;
import '../models/template_catalog.dart';

part 'template_hub_controller.freezed.dart';
part 'template_hub_controller.g.dart';

final Logger _log = appLogger('templates.hub');

/// The URL of the community template index.
///
/// The index is a JSON document that lists the templates the community
/// published, e.g.
/// ```json
/// {
///   "templates": [
///     {
///       "id": "axum_web",
///       "name": "Web Service (Axum)",
///       "category": "Console & Core",
///       "description": "Asynchronous HTTP service built on Axum.",
///       "author": "rustdroid-community",
///       "tags": ["web", "async", "http"],
///       "projectType": "binary",
///       "files": ["Cargo.toml", "src/main.rs"]
///     }
///   ]
/// }
/// ```
///
/// The URL is a placeholder: the community index does not exist yet, so the
/// sync of the hub degrades to "no remote templates" until the index is
/// published. A different index can be used by overriding
/// [templateIndexUrlProvider].
const String kRemoteTemplateIndexUrl =
    'https://raw.githubusercontent.com/RustDroid/rustdroid-templates/main/index.json';

/// The repository the community templates are contributed to.
///
/// The hub shows the address in the contribution dialog and opens it in the
/// browser (falling back to the clipboard).
const String kTemplateContributionUrl =
    'https://github.com/RustDroid/rustdroid-templates';

/// The maximum time the download of the remote template index may take.
const Duration kRemoteTemplateSyncTimeout = Duration(seconds: 10);

/// The maximum size of the remote template index.
///
/// The index is a small JSON document, so a body that is bigger than this is
/// refused instead of being buffered into the memory of the app.
const int kRemoteTemplateIndexMaxBytes = 2 * 1024 * 1024;

/// The message shown when the native catalog cannot be read.
const String kTemplateCatalogUnavailableMessage =
    'The native template catalog is not available on this device.';

/// The HTTP client the remote template index is downloaded with.
///
/// The tests override it with a mock client.
@Riverpod(keepAlive: true)
http.Client templateHubHttpClient(Ref ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
}

/// The URL the remote template index is read from.
@Riverpod(keepAlive: true)
String templateIndexUrl(Ref ref) => kRemoteTemplateIndexUrl;

/// The state of the Template Hub.
///
/// The collections are stored as they are passed in: the visible templates are
/// cached between two filter changes, and a wrapper that is rebuilt on every
/// read would break that cache (see [TemplateHubController.visibleTemplates]).
@Freezed(makeCollectionsUnmodifiable: false)
abstract class TemplateHubState with _$TemplateHubState {
  /// Creates the state of a fresh hub.
  ///
  /// The nullable fields are replaced by [copyWith] when they are passed:
  /// passing `null` for [selectedCategory], [errorMessage] or
  /// [syncErrorMessage] clears them.
  const factory TemplateHubState({
    /// Every known template, the builtin ones and the synced remote ones.
    @Default(<ProjectTemplate>[]) List<ProjectTemplate> templates,

    /// The categories the hub filters by.
    @Default(<String>[]) List<String> categories,

    /// The templates of the hub after the category filter and the search.
    @Default(<ProjectTemplate>[]) List<ProjectTemplate> visibleTemplates,

    /// The selected category, `null` when every category is shown.
    String? selectedCategory,

    /// The free text search of the hub.
    @Default('') String searchQuery,

    /// The failure of the last catalog load, `null` when it succeeded.
    String? errorMessage,

    /// The failure of the last remote sync, `null` when it succeeded.
    String? syncErrorMessage,

    /// Whether the catalog is being loaded.
    @Default(false) bool isLoading,

    /// Whether the remote template index is being downloaded.
    @Default(false) bool isSyncing,
  }) = _TemplateHubState;
}

/// Loads the project templates of the Template Hub.
///
/// The controller holds the builtin catalog of the native backend, merges the
/// templates of the remote community index into it and filters the result by
/// a category and by a free text search.
@Riverpod(keepAlive: true)
class TemplateHubController extends _$TemplateHubController {
  /// The client the remote template index is downloaded with.
  http.Client get _client => ref.read(templateHubHttpClientProvider);

  /// The URL the remote template index is read from.
  String get remoteIndexUrl => ref.read(templateIndexUrlProvider);

  /// The lower case needle of the search, folded once per query.
  String _searchNeedle = '';

  /// Whether the builtin catalog was loaded at least once.
  bool _hasLoaded = false;

  /// Whether the hub was disposed; async work must not touch it afterwards.
  bool _isDisposed = false;

  @override
  TemplateHubState build() {
    ref.onDispose(() => _isDisposed = true);
    return const TemplateHubState();
  }

  /// Every known template, the builtin ones and the synced remote ones.
  List<ProjectTemplate> get templates => state.templates;

  /// The categories the hub filters by.
  List<String> get categories => state.categories;

  /// The templates of the hub after the category filter and the search.
  List<ProjectTemplate> get visibleTemplates => state.visibleTemplates;

  /// The selected category, `null` when every category is shown.
  String? get selectedCategory => state.selectedCategory;

  /// The free text search of the hub.
  String get searchQuery => state.searchQuery;

  /// The failure of the last catalog load, `null` when it succeeded.
  String? get errorMessage => state.errorMessage;

  /// The failure of the last remote sync, `null` when it succeeded.
  String? get syncErrorMessage => state.syncErrorMessage;

  /// Whether the catalog is being loaded.
  bool get isLoading => state.isLoading;

  /// Whether the remote template index is being downloaded.
  bool get isSyncing => state.isSyncing;

  /// The template with the given [id], `null` when it is not known.
  ProjectTemplate? templateById(String id) =>
      state.templates.firstWhereOrNull((template) => template.id == id);

  /// Loads the builtin catalog of the native backend.
  ///
  /// A failure never escapes this method: the reason is reported through
  /// [errorMessage] and the templates that are known already are kept.
  Future<void> loadTemplates() async {
    if (_isDisposed) return;

    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final native = await rust_api.listProjectTemplates();
      final loaded = ProjectTemplate.fromNative(native);
      // The templates of the remote index survive a reload of the builtin
      // catalog.
      final builtinIds = loaded.map((template) => template.id).toSet();
      final remote = state.templates
          .where(
            (template) =>
                template.isRemote && !builtinIds.contains(template.id),
          )
          .toList();
      final templates = <ProjectTemplate>[...loaded, ...remote];
      _hasLoaded = true;
      state = state.copyWith(
        templates: templates,
        categories: _buildCategories(templates),
        visibleTemplates: _buildVisibleTemplates(
          templates,
          category: state.selectedCategory,
          needle: _searchNeedle,
        ),
        errorMessage: null,
      );
    } catch (error) {
      _log.warning('Failed to load the template catalog: $error');
      state = state.copyWith(errorMessage: _describeLoadFailure(error));
    } finally {
      if (!_isDisposed) state = state.copyWith(isLoading: false);
    }
  }

  /// Filters the templates by a category.
  ///
  /// A `null` category shows every template.
  void selectCategory(String? category) {
    if (state.selectedCategory == category) return;
    // A `null` category clears the filter and shows every template.
    state = state.copyWith(
      selectedCategory: category,
      visibleTemplates: _buildVisibleTemplates(
        state.templates,
        category: category,
        needle: _searchNeedle,
      ),
    );
  }

  /// Filters the templates by a free text search.
  void setSearchQuery(String query) {
    if (state.searchQuery == query) return;
    _searchNeedle = query.trim().toLowerCase();
    state = state.copyWith(
      searchQuery: query,
      visibleTemplates: _buildVisibleTemplates(
        state.templates,
        category: state.selectedCategory,
        needle: _searchNeedle,
      ),
    );
  }

  /// Downloads the remote template index and merges it into the catalog.
  ///
  /// The builtin catalog is loaded first when it was not loaded yet, so the
  /// remote templates are merged into the complete catalog.
  ///
  /// A remote template is merged by its id: a template the catalog does not
  /// know yet is appended, a template the catalog knows is updated with the
  /// metadata the index publishes.
  ///
  /// A failure never escapes this method: a network error, a body that is not
  /// a JSON document, a body that is too big and an index of an unexpected
  /// shape all degrade to "no remote templates". The reason is logged and
  /// reported through [syncErrorMessage], `false` is returned in that case.
  ///
  /// Only one sync runs at a time: a sync that is started while another one
  /// is still running is refused with `false`.
  Future<bool> syncRemoteTemplates() async {
    if (_isDisposed) return false;
    if (state.isSyncing) return false;

    // The guard is raised before the catalog is loaded, so a second sync
    // cannot slip in while the first one waits for the catalog.
    state = state.copyWith(isSyncing: true, syncErrorMessage: null);

    try {
      if (!_hasLoaded) {
        await loadTemplates();
        if (_isDisposed) return false;
      }

      final remote = await _fetchRemoteTemplates();
      if (remote == null) return false;

      _mergeTemplates(remote);
      return true;
    } finally {
      if (!_isDisposed) state = state.copyWith(isSyncing: false);
    }
  }

  /// Downloads the remote template index and reads the templates it describes.
  ///
  /// The index is downloaded as a stream, so the body is never bigger than
  /// [kRemoteTemplateIndexMaxBytes]: a body that is too big is refused
  /// instead of being buffered into the memory of the app. The request is
  /// aborted when the download is over, so the connection of a hostile
  /// endpoint is closed as well.
  ///
  /// Returns `null` when the index could not be downloaded or could not be
  /// read, the reason is reported through [syncErrorMessage].
  Future<List<ProjectTemplate>?> _fetchRemoteTemplates() async {
    final Uri uri;
    try {
      uri = Uri.parse(remoteIndexUrl);
    } on FormatException catch (error) {
      _log.warning('The remote template index URL is malformed: $error');
      _setSyncError('The address of the remote template index is invalid.');
      return null;
    }

    // The headers and the body share the time budget of the sync.
    final deadline = clock.now().add(kRemoteTemplateSyncTimeout);

    // The trigger of the abort closes the connection of the client.
    final abort = Completer<void>();
    void abortRequest() {
      if (!abort.isCompleted) abort.complete();
    }

    final http.StreamedResponse response;
    try {
      final request = http.AbortableRequest(
        'GET',
        uri,
        abortTrigger: abort.future,
      )..headers['Accept'] = 'application/json';
      response = await _client
          .send(request)
          .timeout(deadline.difference(clock.now()));
    } catch (error) {
      abortRequest();
      _log.warning('The remote template index could not be downloaded: $error');
      _setSyncError('The remote template index could not be downloaded.');
      return null;
    }

    if (response.statusCode != 200) {
      abortRequest();
      _log.warning(
        'The remote template index answered with HTTP ${response.statusCode}.',
      );
      _setSyncError(
        'The remote template index answered with HTTP ${response.statusCode}.',
      );
      return null;
    }

    // The announced size of the body is checked before it is read, so a huge
    // index is never downloaded.
    final contentLength = response.contentLength;
    if (contentLength != null && contentLength > kRemoteTemplateIndexMaxBytes) {
      abortRequest();
      _log.warning(
        'The remote template index announces $contentLength bytes, more than '
        'the $kRemoteTemplateIndexMaxBytes bytes the hub accepts.',
      );
      _setSyncError('The remote template index is too large to be used.');
      return null;
    }

    final bytes = await _readIndexBody(
      response,
      deadline.difference(clock.now()),
      abortRequest,
    );
    if (bytes == null) {
      abortRequest();
      return null;
    }
    abortRequest();

    final String body;
    try {
      body = utf8.decode(bytes);
    } catch (error) {
      _log.warning('The remote template index is not UTF-8 encoded: $error');
      _setSyncError('The remote template index is not a valid JSON file.');
      return null;
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (error) {
      _log.warning('The remote template index is not a JSON document: $error');
      _setSyncError('The remote template index is not a valid JSON file.');
      return null;
    }

    final entries = _indexEntries(decoded);
    if (entries == null) {
      _log.warning('The remote template index has an unexpected shape.');
      _setSyncError('The remote template index has an unexpected format.');
      return null;
    }

    final templates = <ProjectTemplate>[];
    for (final entry in entries) {
      final template = ProjectTemplate.fromJson(entry);
      if (template == null) {
        _log.warning(
          'A malformed entry of the remote template index is ignored.',
        );
        continue;
      }
      templates.add(template);
    }
    return templates;
  }

  /// Reads the body of the remote index, bounded in size and in time.
  ///
  /// The body is read from the stream of the response, so an index that does
  /// not announce its length cannot exhaust the memory of the app: the read
  /// is aborted as soon as the body is bigger than
  /// [kRemoteTemplateIndexMaxBytes].
  ///
  /// Returns `null` when the body is too big, when the download took too
  /// long or when the connection failed. The reason is reported through
  /// [syncErrorMessage].
  Future<Uint8List?> _readIndexBody(
    http.StreamedResponse response,
    Duration timeout,
    void Function() abortRequest,
  ) async {
    final builder = BytesBuilder(copy: false);

    // The read is a CancelableOperation so a timeout can cancel it: cancelling
    // aborts the request, which closes the connection of the response too.
    final CancelableOperation<Uint8List?> read =
        CancelableOperation<Uint8List?>.fromFuture(
          () async {
            await for (final chunk in response.stream) {
              if (builder.length + chunk.length >
                  kRemoteTemplateIndexMaxBytes) {
                _log.warning(
                  'The remote template index is bigger than the '
                  '$kRemoteTemplateIndexMaxBytes bytes the hub accepts.',
                );
                _setSyncError(
                  'The remote template index is too large to be used.',
                );
                abortRequest();
                return null;
              }
              builder.add(chunk);
            }
            return builder.takeBytes();
          }(),
          onCancel: abortRequest,
        );

    try {
      return await read.value.timeout(
        timeout.isNegative ? Duration.zero : timeout,
      );
    } on TimeoutException {
      _log.warning('The remote template index took too long.');
      _setSyncError('The remote template index could not be downloaded.');
      await read.cancel();
      return null;
    } catch (error) {
      _log.warning('The remote template index could not be read: $error');
      _setSyncError('The remote template index could not be downloaded.');
      abortRequest();
      return null;
    }
  }

  /// Reads the template entries of the decoded remote index.
  ///
  /// The index either holds the entries directly or holds them in a
  /// `templates` list. Returns `null` when the document holds neither.
  List<Map<String, dynamic>>? _indexEntries(Object? decoded) {
    if (decoded is List) {
      return decoded.whereType<Map<String, dynamic>>().toList();
    }

    if (decoded is Map<String, dynamic>) {
      final entries = decoded['templates'];
      if (entries is List) {
        return entries.whereType<Map<String, dynamic>>().toList();
      }
    }

    return null;
  }

  /// Merges the templates of the remote index into the catalog.
  void _mergeTemplates(List<ProjectTemplate> remote) {
    final merged = <String, ProjectTemplate>{
      for (final template in state.templates) template.id: template,
    };
    final order = state.templates.map((template) => template.id).toList();

    for (final template in remote) {
      final known = merged[template.id];
      if (known == null) {
        merged[template.id] = template.copyWith(isRemote: true);
        order.add(template.id);
        continue;
      }
      merged[template.id] = known.mergedWith(template);
    }

    final templates = order.map((id) => merged[id]!).toList();
    state = state.copyWith(
      templates: templates,
      categories: _buildCategories(templates),
      visibleTemplates: _buildVisibleTemplates(
        templates,
        category: state.selectedCategory,
        needle: _searchNeedle,
      ),
    );
  }

  /// Rebuilds the list of the categories of the hub.
  ///
  /// The categories only change when the catalog changes.
  List<String> _buildCategories(List<ProjectTemplate> templates) {
    return List<String>.unmodifiable(
      mergeTemplateCategories(templates.map((template) => template.category)),
    );
  }

  /// Rebuilds the list of the templates the hub shows.
  ///
  /// The search key of a template is folded once, when the template is
  /// created, so the search only compares the needle with the key of every
  /// template instead of folding the text of every template again.
  List<ProjectTemplate> _buildVisibleTemplates(
    List<ProjectTemplate> templates, {
    required String? category,
    required String needle,
  }) {
    return List<ProjectTemplate>.unmodifiable(
      templates.where((template) {
        if (category != null && template.category != category) return false;
        if (needle.isEmpty) return true;
        return template.searchKey.contains(needle);
      }),
    );
  }

  /// Reports a failed sync step without touching a disposed hub.
  void _setSyncError(String message) {
    if (_isDisposed) return;
    state = state.copyWith(syncErrorMessage: message);
  }

  /// Turns a failed catalog load into a message the user can read.
  String _describeLoadFailure(Object error) {
    final text = error.toString();
    if (text.contains('flutter_rust_bridge has not been initialized')) {
      return kTemplateCatalogUnavailableMessage;
    }
    return 'The template catalog could not be loaded: $text';
  }
}
