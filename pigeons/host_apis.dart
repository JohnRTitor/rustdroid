// The typed host APIs of the Android platform code.
//
// This file is the source of truth for the Dart <-> Kotlin bridge: it
// replaces the four untyped MethodChannels (`rustdroid/import`,
// `rustdroid/runtime`, `rustdroid/service` and `rustdroid/system_ui`).
//
// Regenerate the Dart and Kotlin code with:
//
//   dart run pigeon --input pigeons/host_apis.dart
import 'package:pigeon/pigeon.dart';

/// The insets of the navigation bar, in logical pixels.
@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/core/platform/host_apis.g.dart',
    kotlinOut: 'android/app/src/main/kotlin/dev/masum/rustdroid/HostApis.g.kt',
    kotlinOptions: KotlinOptions(package: 'dev.masum.rustdroid'),
  ),
)
class NavigationBarInsets {
  NavigationBarInsets({
    required this.left,
    required this.right,
    required this.bottom,
  });

  /// The left inset, the back gesture area of the system.
  double left;

  /// The right inset, the back gesture area of the system.
  double right;

  /// The bottom inset of the navigation bar.
  double bottom;
}

/// The SAF import pickers and the import staging area of the host.
///
/// The picked content is copied into the private storage of the app and the
/// absolute path of that copy is returned. A dismissed picker answers with
/// `null`.
@HostApi()
abstract class ImportApi {
  /// Opens the folder picker and stages the picked tree.
  @asyncCallback
  String? pickFolder();

  /// Opens the archive picker and stages the picked ZIP archive.
  @asyncCallback
  String? pickZip();

  /// Removes a staged copy again.
  ///
  /// Only paths inside the staging area of the app are removed. Returns
  /// whether something existed at [path].
  @asyncCallback
  bool discardStaging(String? path);

  /// Takes the files the app was launched with (VIEW / SEND).
  ///
  /// The host copies the shared documents into one workspace directory of the
  /// app storage and returns their absolute paths.
  @asyncCallback
  List<String> takeSharedFiles();
}

/// The events the host sends to Flutter.
@FlutterApi()
abstract class ImportEventsApi {
  /// Shared files arrived while the app is running.
  @asyncCallback
  void sharedFilesAvailable();
}

/// The app directories and the shared-storage permission of the host.
@HostApi()
abstract class RuntimeApi {
  /// The directory the native libraries are loaded from.
  String getNativeLibraryDir();

  /// Whether the app may read and write the shared storage.
  bool hasAllFilesAccess();

  /// Opens the system screen that grants the all-files access.
  void requestAllFilesAccess();
}

/// The foreground IDE session of the host.
@HostApi()
abstract class ServiceApi {
  /// Starts (or updates) the foreground session.
  void startSession(String? label);

  /// Stops the foreground session.
  void stopSession();
}

/// The actions the foreground notification sends to Flutter.
@FlutterApi()
abstract class ServiceEventsApi {
  /// The Stop action of the notification was tapped.
  ///
  /// The service cannot reach the Rust sessions itself: the app stops them
  /// (Cargo build, terminal sessions, language server) and then the service.
  @asyncCallback
  void stopSessionsRequested();
}

/// The system UI of the host activity.
@HostApi()
abstract class SystemUiApi {
  /// Hides the navigation bar while the app is in the foreground.
  void enableImmersiveNavigation();

  /// Shows the navigation bar again.
  void disableImmersiveNavigation();

  /// Reports whether the software keyboard is visible.
  void setImeVisible(bool? visible);

  /// The insets of the navigation bar in logical pixels.
  NavigationBarInsets getNavigationBarInsets();
}

/// Opening or sharing a file with another app of the device.
@HostApi()
abstract class ShareApi {
  /// Opens [path] with the app the user chooses.
  ///
  /// The host copies the file into a shared cache directory and hands it to
  /// the chooser as a read-only content URI. Only a file inside the projects
  /// (or the import staging area) is shared. A failure is reported as a
  /// [PlatformException] with a readable message.
  @asyncCallback
  void openWithSystemApp(String path);

  /// Shares [path] through the Android share sheet (`ACTION_SEND`).
  ///
  /// The host copies the file into a shared cache directory and hands it to
  /// the chooser as a read-only content URI. Only a file inside the projects,
  /// exports, or import staging area is shared. A failure is reported as a
  /// [PlatformException] with a readable message.
  @asyncCallback
  void shareFile(String path, String? subject);
}
