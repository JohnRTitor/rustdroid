import 'dart:convert';

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/services/app_http_client.dart';
import '../../../core/services/secret_store.dart';
import '../models/github_repo.dart';

part 'github_controller.freezed.dart';
part 'github_controller.g.dart';

/// The state of the GitHub hub controller.
@freezed
abstract class GithubState with _$GithubState {
  const GithubState._();

  /// Creates the state of a fresh controller.
  ///
  /// The nullable fields are replaced by [copyWith] when they are passed:
  /// passing `null` for [userProfile] or [errorMessage] clears them.
  const factory GithubState({
    /// The GitHub token the controller works with.
    ///
    /// The token is never logged.
    @Default('') String token,

    /// The repositories that were loaded last.
    @Default(<GithubRepo>[]) List<GithubRepo> repos,

    /// The profile of the connected user.
    Map<String, dynamic>? userProfile,

    /// Whether a request is running.
    @Default(false) bool isLoading,

    /// The error of the last request, if it failed.
    String? errorMessage,

    /// The local filter of the repository list.
    @Default('') String searchQuery,

    /// The selected filter chip.
    @Default('all') String filter,
  }) = _GithubState;

  /// Whether a GitHub token is available.
  bool get hasToken => token.isNotEmpty;

  /// The repositories that match [filter] and [searchQuery].
  List<GithubRepo> get filteredRepos {
    return repos.where((r) {
      if (filter == 'public' && r.isPrivate) return false;
      if (filter == 'private' && !r.isPrivate) return false;
      if (filter == 'forks' && !r.isFork) return false;

      if (searchQuery.trim().isNotEmpty) {
        final query = searchQuery.trim().toLowerCase();
        final nameMatch = r.name.toLowerCase().contains(query);
        final descMatch = r.description?.toLowerCase().contains(query) ?? false;
        final langMatch = r.language?.toLowerCase().contains(query) ?? false;
        return nameMatch || descMatch || langMatch;
      }
      return true;
    }).toList();
  }

  /// Never prints the token: the state may end up in a log record or a
  /// provider observer, and the token is a secret.
  @override
  String toString() =>
      'GithubState(repos: ${repos.length}, userProfile: $userProfile, '
      'isLoading: $isLoading, errorMessage: $errorMessage)';
}

/// The client the GitHub API is talked to (backed by Rust `reqwest`).
///
/// The tests override it with a fake [AppHttpClient].
@Riverpod(keepAlive: true)
AppHttpClient githubHttpClient(Ref ref) {
  const client = RustAppHttpClient();
  ref.onDispose(client.close);
  return client;
}

/// Controller of the GitHub hub: the token, the repositories and the profile.
@Riverpod(keepAlive: true)
class GithubController extends _$GithubController {
  @override
  GithubState build() => const GithubState();

  AppHttpClient get _client => ref.read(githubHttpClientProvider);

  /// Applies the local search query to the repository list.
  void setSearchQuery(String q) {
    state = state.copyWith(searchQuery: q);
  }

  /// Selects the filter chip of the repository list.
  void setFilter(String f) {
    state = state.copyWith(filter: f);
  }

  /// Loads the stored token into the controller.
  ///
  /// The token is read from the Keystore backed [SecretStore], so that the
  /// token only has to be entered once for the whole app. The token is
  /// returned, the page can pre-fill its field with it.
  Future<String> loadStoredToken() async {
    final String stored = await SecretStore.shared.githubToken();
    if (stored != state.token) {
      state = state.copyWith(token: stored);
    }
    return stored;
  }

  /// Stores the token in the secret storage and loads the user repositories.
  ///
  /// The token is written to the Keystore backed storage, so the GitHub page
  /// and the settings page always use the same token.
  Future<void> connect(String pat) async {
    final String token = pat.trim();
    state = state.copyWith(token: token);

    await SecretStore.shared.setGithubPat(token);

    if (token.isEmpty) return;
    await fetchUserRepos(token);
  }

  /// Fetch user profile and repositories using a GitHub Personal Access Token.
  ///
  /// Without a [pat] the token of the shared settings is used.
  Future<void> fetchUserRepos([String? pat]) async {
    final String token = (pat ?? state.token).trim();
    if (token.isEmpty) return;

    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final headers = {
        'Accept': 'application/vnd.github.v3+json',
        'Authorization': 'Bearer $token',
      };

      // 1. Fetch user info
      final userRes = await _client.get(
        Uri.parse('https://api.github.com/user'),
        headers: headers,
      );
      if (userRes.statusCode == 200) {
        state = state.copyWith(
          userProfile: jsonDecode(userRes.body) as Map<String, dynamic>,
        );
      }

      // 2. Fetch repos
      final reposRes = await _client.get(
        Uri.parse(
          'https://api.github.com/user/repos?per_page=100&sort=updated',
        ),
        headers: headers,
      );

      if (reposRes.statusCode == 200) {
        final List<dynamic> data = jsonDecode(reposRes.body);
        state = state.copyWith(
          repos: data.map((json) => GithubRepo.fromJson(json)).toList(),
        );
      } else {
        state = state.copyWith(
          errorMessage: 'GitHub API Error: ${reposRes.statusCode}',
        );
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: 'Failed to load GitHub repositories: $e',
      );
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  /// Search public repositories by query (e.g. "rust android", "tokio", etc.).
  Future<void> searchPublicRepos(String query) async {
    if (query.trim().isEmpty) return;

    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final res = await _client.get(
        Uri.parse(
          'https://api.github.com/search/repositories?q=${Uri.encodeComponent(query)}&sort=stars&per_page=30',
        ),
        headers: {'Accept': 'application/vnd.github.v3+json'},
      );

      if (res.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(res.body);
        final List<dynamic> items = data['items'] ?? [];
        state = state.copyWith(
          repos: items.map((json) => GithubRepo.fromJson(json)).toList(),
        );
      } else {
        state = state.copyWith(errorMessage: 'Search Error: ${res.statusCode}');
      }
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to search repositories: $e');
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }
}
