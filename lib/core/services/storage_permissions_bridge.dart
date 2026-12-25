import '../platform/host_apis.g.dart';
import 'app_logger.dart';

final Logger _log = appLogger('core.storage_permissions');

/// The all-files access of the shared storage.
///
/// It is optional: without it the projects stay in the app-private storage,
/// with it they can also live in `/storage/emulated/0/RustDroid/Projects`.
/// The app is a direct APK, so there is no Play Store policy barrier.
class StoragePermissionsBridge {
  StoragePermissionsBridge._();

  /// Whether the app may read and write the shared storage.
  static Future<bool> hasAllFilesAccess() async {
    try {
      return await RuntimeApi().hasAllFilesAccess();
    } catch (error) {
      _log.warning('Could not read the storage permission: $error');
      return false;
    }
  }

  /// Opens the system screen that grants the all-files access.
  static Future<void> requestAllFilesAccess() async {
    try {
      await RuntimeApi().requestAllFilesAccess();
    } catch (error) {
      _log.warning('Could not request the storage permission: $error');
    }
  }
}
