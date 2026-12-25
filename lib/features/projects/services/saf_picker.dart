import 'package:flutter/services.dart';

import '../../../core/platform/host_apis.g.dart';
import '../../../core/services/app_logger.dart';

final Logger _log = appLogger('projects.saf_picker');

/// Raised when the platform picker is unavailable or the selection failed.
///
/// The [message] is written for the user and can be shown as is.
class SafPickerException implements Exception {
  /// Human readable description of the failure.
  final String message;

  const SafPickerException(this.message);

  @override
  String toString() => message;
}

/// Picks a folder or a ZIP archive with the platform document picker and
/// copies the selection into the app's own storage.
///
/// The Android side answers with the absolute path of the copy it made inside
/// the private storage of the app, so the selection can be handed to the
/// import API like any other local folder. No storage permission is needed:
/// the grant that comes with the picked document is enough.
///
/// A dismissed picker is not an error, it answers with `null`.
class SafPicker {
  /// Creates a picker that talks to [api], or to the default platform API
  /// when no api is given.
  const SafPicker({this.api});

  /// The API implemented by `MainActivity.kt`, `null` uses the default one.
  final ImportApi? api;

  ImportApi get _target => api ?? ImportApi();

  /// Opens the folder picker.
  ///
  /// Returns the absolute path of the copied folder, or `null` when the user
  /// dismissed the picker. Throws a [SafPickerException] when the picker is
  /// unavailable or the selection could not be copied.
  Future<String?> pickFolder() => _invoke((ImportApi api) => api.pickFolder());

  /// Opens the archive picker.
  ///
  /// Returns the absolute path of the copied ZIP archive, or `null` when the
  /// user dismissed the picker. Throws a [SafPickerException] when the picker
  /// is unavailable or the selection could not be copied.
  Future<String?> pickZip() => _invoke((ImportApi api) => api.pickZip());

  /// Takes the files the app was launched with (VIEW / SEND / SEND_MULTIPLE).
  ///
  /// The platform copies the shared documents into one workspace directory of
  /// the app storage and returns their absolute paths. The list is empty when
  /// there is nothing to open or when the platform does not support it.
  Future<List<String>> takeSharedFiles() async {
    try {
      return await _target.takeSharedFiles();
    } on MissingPluginException {
      return const <String>[];
    } on PlatformException catch (e) {
      if (_isMissingPlatform(e)) return const <String>[];
      throw SafPickerException(_describe(e));
    } catch (e) {
      _log.warning('Taking the shared files failed: $e');
      throw const SafPickerException('The shared file could not be opened.');
    }
  }

  Future<String?> _invoke(Future<String?> Function(ImportApi api) call) async {
    try {
      return await call(_target);
    } on MissingPluginException {
      throw _unavailable();
    } on PlatformException catch (e) {
      if (_isMissingPlatform(e)) throw _unavailable();
      throw SafPickerException(_describe(e));
    } catch (e) {
      _log.warning('The SAF picker failed: $e');
      throw const SafPickerException('The selection could not be completed.');
    }
  }

  /// The picker is not available on this platform.
  static SafPickerException _unavailable() => const SafPickerException(
    'The system file picker is not available on this platform.',
  );

  /// Whether [error] reports that no platform implementation answered.
  ///
  /// Pigeon has no handler for a platform without an implementation, so the
  /// missing plugin arrives as a connection error instead of a
  /// [MissingPluginException].
  static bool _isMissingPlatform(PlatformException error) =>
      error.code == 'channel-error';

  String _describe(PlatformException error) {
    final message = error.message?.trim();
    if (message == null || message.isEmpty) {
      return 'The selection could not be completed (${error.code}).';
    }
    return message;
  }
}
