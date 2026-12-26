import 'package:flutter/services.dart';

import '../platform/host_apis.g.dart';

/// A file that could not be handed to another app.
///
/// [message] is written for the user and can be shown as is.
class FileOpenerException implements Exception {
  /// Creates the failure.
  const FileOpenerException(this.message);

  /// The readable reason.
  final String message;

  @override
  String toString() => message;
}

/// Opens a file with another app of the device.
///
/// The IDE does not render every format itself: a PDF is handed to the
/// Android chooser, which lists the installed viewers.
class FileOpenerService {
  FileOpenerService._();

  /// Opens [path] with the app the user chooses.
  ///
  /// Throws a [FileOpenerException] when the file is missing, too large, when
  /// no app can open it or when the platform channel is unavailable.
  static Future<void> openWithSystemApp(String path) async {
    try {
      await ShareApi().openWithSystemApp(path);
    } on PlatformException catch (error) {
      throw FileOpenerException(
        error.message ?? 'The file could not be opened.',
      );
    } on MissingPluginException {
      throw const FileOpenerException(
        'Opening a file in another app is not available on this platform.',
      );
    }
  }

  /// Shares [path] through the Android share sheet (`ACTION_SEND`).
  ///
  /// Throws a [FileOpenerException] when the file is missing, too large, when
  /// no app can share it or when the platform channel is unavailable.
  static Future<void> shareFile(String path, {String? subject}) async {
    try {
      await ShareApi().shareFile(path, subject);
    } on PlatformException catch (error) {
      final String? message = error.message?.trim();
      throw FileOpenerException(
        (message == null || message.isEmpty) ? error.code : message,
      );
    } on MissingPluginException {
      throw const FileOpenerException(
        'Sharing a file is not available on this platform.',
      );
    }
  }
}
