import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/services/app_logger.dart';
import '../../../core/services/file_opener_service.dart';
import '../../../core/services/path_service.dart';
import '../../../src/rust/api/project.dart' as rust_api;
import '../../../src/rust/api/project.dart';

part 'projects_controller.freezed.dart';
part 'projects_controller.g.dart';

final Logger _log = appLogger('projects.controller');

/// The tab of the project list.
enum ProjectFilter { all, pinned, archived }

/// Name of the folder the platform puts the picked imports in.
///
/// The platform side (`MainActivity.kt`) stages every picked folder in
/// `filesDir/imports` and every picked archive in `cacheDir/imports`.
const String importStagingFolder = 'imports';

/// The state of the project list.
@freezed
abstract class ProjectsState with _$ProjectsState {
  const ProjectsState._();

  /// Creates the state of a fresh controller.
  ///
  /// The nullable fields are replaced by [copyWith] when they are passed:
  /// passing `null` for [errorMessage] clears it.
  const factory ProjectsState({
    /// Every project of the user.
    @Default(<ProjectInfo>[]) List<ProjectInfo> projects,

    /// Whether a project operation is running.
    @Default(false) bool isLoading,

    /// The error of the last operation, if it failed.
    String? errorMessage,

    /// The local search query.
    @Default('') String searchQuery,

    /// The selected tab of the list.
    @Default(ProjectFilter.all) ProjectFilter filter,
  }) = _ProjectsState;

  /// The projects that match [filter] and [searchQuery].
  List<ProjectInfo> get filteredProjects {
    return projects.where((p) {
      // 1. Filter match
      switch (filter) {
        case ProjectFilter.all:
          if (p.metadata.archivedAt != null) return false;
          break;
        case ProjectFilter.pinned:
          if (p.metadata.pin == null || p.metadata.archivedAt != null) {
            return false;
          }
          break;
        case ProjectFilter.archived:
          if (p.metadata.archivedAt == null) return false;
          break;
      }

      // 2. Search query match
      if (searchQuery.trim().isNotEmpty) {
        final query = searchQuery.trim().toLowerCase();
        final nameMatch = p.metadata.name.toLowerCase().contains(query);
        final editionMatch = p.metadata.edition.name.toLowerCase().contains(
          query,
        );
        return nameMatch || editionMatch;
      }

      return true;
    }).toList();
  }

  /// The number of pinned, unarchived projects.
  int get pinnedCount => projects
      .where((p) => p.metadata.pin != null && p.metadata.archivedAt == null)
      .length;

  /// The number of archived projects.
  int get archivedCount =>
      projects.where((p) => p.metadata.archivedAt != null).length;

  /// The number of unarchived projects.
  int get unarchivedCount =>
      projects.where((p) => p.metadata.archivedAt == null).length;
}

/// Controller of the projects of the user.
@Riverpod(keepAlive: true)
class ProjectsController extends _$ProjectsController {
  @override
  ProjectsState build() => const ProjectsState();

  /// Applies the local search query to the list.
  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  /// Selects the tab of the list.
  void setFilter(ProjectFilter filter) {
    state = state.copyWith(filter: filter);
  }

  /// Reloads the project list from the Rust core.
  Future<void> loadProjects() async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final rootDir = await PathService.getProjectsRoot();
      final projects = await rust_api.listProjects(rootDir: rootDir);
      state = state.copyWith(projects: projects);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  /// Creates a project and reloads the list.
  Future<ProjectInfo?> createProject({
    required String name,
    required ProjectType projectType,
    required RustEdition edition,
    required bool initializeGit,
    String? author,
    String? customTemplateId,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final rootDir = await PathService.getProjectsRoot();
      final project = await rust_api.createProject(
        name: name,
        parentDir: rootDir,
        projectType: projectType,
        edition: edition,
        author: author,
        initializeGit: initializeGit,
        customTemplateId: customTemplateId,
      );
      await loadProjects();
      return project;
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString(), isLoading: false);
      return null;
    }
  }

  /// Imports an unpacked project folder and reloads the list.
  Future<ProjectInfo?> importFolder({required String sourceDir}) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final targetRoot = await PathService.getProjectsRoot();
      final project = await rust_api.importProjectFolder(
        sourceDir: sourceDir,
        targetRoot: targetRoot,
      );
      await loadProjects();
      return project;
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString(), isLoading: false);
      return null;
    }
  }

  /// Imports a ZIP archive and reloads the list.
  Future<ProjectInfo?> importZip({
    required Uint8List zipBytes,
    String? projectName,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final targetRoot = await PathService.getProjectsRoot();
      final project = await rust_api.importProjectZip(
        zipBytes: zipBytes,
        targetRoot: targetRoot,
        projectName: projectName,
      );
      await loadProjects();
      return project;
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString(), isLoading: false);
      return null;
    }
  }

  /// Imports a folder that was picked with the platform document picker.
  ///
  /// [sourceDir] is the local copy the platform made inside the storage of the
  /// app. The copy is only a staging area, so it is removed once the import
  /// finished.
  Future<ProjectInfo?> importPickedFolder({required String sourceDir}) async {
    try {
      return await importFolder(sourceDir: sourceDir);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
      return null;
    } finally {
      unawaited(_removeStagedCopy(sourceDir));
    }
  }

  /// Imports a ZIP archive that was picked with the platform document picker.
  ///
  /// [zipPath] is the local copy the platform made inside the storage of the
  /// app. The archive is streamed directly from disk via Rust and the staging
  /// copy is removed afterwards.
  Future<ProjectInfo?> importPickedZip({
    required String zipPath,
    String? projectName,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final file = File(zipPath);
      if (!await file.exists()) {
        state = state.copyWith(
          errorMessage: 'ZIP file not found: $zipPath',
          isLoading: false,
        );
        return null;
      }
      final targetRoot = await PathService.getProjectsRoot();
      final project = await rust_api.importProjectZipFromPath(
        zipPath: zipPath,
        targetRoot: targetRoot,
        projectName: projectName,
      );
      await loadProjects();
      return project;
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString(), isLoading: false);
      return null;
    } finally {
      unawaited(_removeStagedCopy(zipPath));
    }
  }

  /// Removes the copy the platform made for an import.
  ///
  /// Only paths inside the import staging area of the app are removed. The
  /// copy can hold a whole project, so the work happens off the UI thread and
  /// a failure is only logged.
  Future<void> _removeStagedCopy(String path) async {
    try {
      if (!_isStagedCopy(path)) {
        _log.warning('Refusing to remove $path: it is not a staged import.');
        return;
      }
      await Isolate.run(() {
        final file = File(path);
        if (file.existsSync()) {
          file.deleteSync();
          return;
        }
        final directory = Directory(path);
        if (directory.existsSync()) {
          directory.deleteSync(recursive: true);
        }
      });
    } catch (e) {
      _log.warning('Could not remove the staged import at $path: $e');
    }
  }

  /// Whether [path] points into the import staging area of the app.
  bool _isStagedCopy(String path) {
    final segments = path.split(Platform.pathSeparator);
    return segments.contains(importStagingFolder);
  }

  /// Zips the project at [projectPath].
  Future<Uint8List?> exportZip(String projectPath) async {
    try {
      return await rust_api.exportProjectZip(projectPath: projectPath);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
      return null;
    }
  }

  /// Exports [project] as a ZIP archive written into the app's `exports`
  /// folder and returns the saved file path (or `null` on failure).
  Future<String?> exportZipToFile(ProjectInfo project) async {
    final bytes = await exportZip(project.path);
    if (bytes == null) return null;
    try {
      final projectsRoot = await PathService.getProjectsRoot();
      final exportsDir = Directory(
        '${Directory(projectsRoot).parent.path}/exports',
      );
      if (!await exportsDir.exists()) {
        await exportsDir.create(recursive: true);
      }
      final safeName = project.metadata.name.trim().replaceAll(
        RegExp(r'[^a-zA-Z0-9._-]'),
        '_',
      );
      final fileName = '${safeName.isEmpty ? 'project' : safeName}.zip';
      final outFile = File('${exportsDir.path}/$fileName');
      await outFile.writeAsBytes(bytes, flush: true);
      return outFile.path;
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
      return null;
    }
  }

  /// Exports [project] as ZIP then opens the Android share sheet.
  ///
  /// Returns the exported path and an optional share error. A non-null path
  /// means the ZIP was created successfully even if sharing failed/canceled.
  Future<({String? path, String? shareError})> shareZip(
    ProjectInfo project,
  ) async {
    final savedPath = await exportZipToFile(project);
    if (savedPath == null) {
      return (path: null, shareError: state.errorMessage ?? 'Export failed');
    }
    try {
      await FileOpenerService.shareFile(
        savedPath,
        subject: project.metadata.name,
      );
      return (path: savedPath, shareError: null);
    } on FileOpenerException catch (e) {
      return (path: savedPath, shareError: e.message);
    } catch (e) {
      return (path: savedPath, shareError: e.toString());
    }
  }

  /// Refreshes a single project entry in place via the Rust core.
  Future<ProjectInfo?> refreshProject(String projectPath) async {
    try {
      final updated = await rust_api.getProjectInfo(projectPath: projectPath);
      final next = <ProjectInfo>[
        for (final ProjectInfo existing in state.projects)
          existing.path == updated.path ? updated : existing,
      ];
      if (!next.any((p) => p.path == updated.path)) {
        next.add(updated);
      }
      next.sort((a, b) {
        final int pinA = a.metadata.pin?.toInt() ?? -1;
        final int pinB = b.metadata.pin?.toInt() ?? -1;
        final int pinCmp = pinB.compareTo(pinA);
        if (pinCmp != 0) return pinCmp;
        return b.metadata.lastEditedAt.compareTo(a.metadata.lastEditedAt);
      });
      state = state.copyWith(projects: next);
      return updated;
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
      return null;
    }
  }

  /// Pins or unpins [project] and refreshes its entry.
  Future<void> togglePin(ProjectInfo project) async {
    try {
      await rust_api.setProjectPinned(
        projectPath: project.path,
        isPinned: project.metadata.pin == null,
      );
      await refreshProject(project.path);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  /// Archives or unarchives [project] and refreshes its entry.
  Future<void> toggleArchive(ProjectInfo project) async {
    try {
      await rust_api.setProjectArchived(
        projectPath: project.path,
        isArchived: project.metadata.archivedAt == null,
      );
      await refreshProject(project.path);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  /// Deletes [project] and reloads the list.
  Future<bool> deleteProject(ProjectInfo project) async {
    try {
      await rust_api.deleteProject(projectPath: project.path);
      await loadProjects();
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
      return false;
    }
  }
}
