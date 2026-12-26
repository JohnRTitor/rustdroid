package dev.masum.rustdroid

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.util.Log
import android.view.MotionEvent
import android.view.Surface
import android.view.View
import android.webkit.MimeTypeMap
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Hosts the Flutter UI and implements the typed host APIs that Pigeon
 * generates from `pigeons/host_apis.dart`.
 *
 * [ImportApi] drives the Android Storage Access Framework (SAF) pickers so a
 * project folder or a ZIP archive can be selected without asking for any
 * storage permission: the grant that comes with the picked document is
 * enough to read it.
 *
 * The picked content is copied into the app's own storage and the absolute
 * path of that copy is handed back to Dart:
 *
 *  - `pickFolder` copies the tree to `filesDir/imports/<id>/<name>`
 *  - `pickZip` copies the archive to `cacheDir/imports/<id>.zip`
 *
 * A dismissed picker answers with `null`. Everything that copies data runs on
 * a background thread; the API result is always delivered on the main
 * thread and is answered exactly once, also when the copy fails with an
 * `Error` such as an `OutOfMemoryError`.
 *
 * [ImportApi.discardStaging] removes a staged copy again. It only removes
 * paths that live inside the staging area of the app, so a bug on the Dart
 * side can not delete anything else.
 */
class MainActivity : FlutterActivity(), ImportApi, RuntimeApi, ServiceApi, ShareApi, SystemUiApi {

    /**
     * Whether the navigation bar is hidden while the guard is active.
     *
     * The system navigation bar sits on top of the app: a swipe that starts on
     * it belongs to the system (back, home), not to the app. The guard hides
     * it, so an edge swipe reaches the app - and the guard bands decide
     * whether the app acts on it.
     */
    private var immersiveNavigationEnabled = false

    /** Whether the software keyboard is visible. */
    private var imeVisible = false

    /** Whether the navigation bar is visible on Android < 11. */
    private var systemNavigationBarVisible =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.R

    /** Whether a touch sequence started on the navigation bar. */
    private var consumingBarTouch = false

    /** Whether the notification permission was requested already. */
    private var notificationPermissionRequested = false

    private val applyNavigation = Runnable { applyImmersiveNavigation() }

    /** The reply of the picker that is currently open, answered exactly once. */
    private var pendingResult: ((Result<String?>) -> Unit)? = null

    /**
     * Files the app was launched with (VIEW / SEND / SEND_MULTIPLE).
     *
     * They are copied into the staging area when Dart asks for them with
     * `takeSharedFiles`.
     */
    private val pendingSharedUris = LinkedHashSet<Uri>()

    /** Copies the picked content; the UI thread must never block on I/O. */
    private val copyExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    /** Set while a copy runs, so a second pick is refused. */
    private val copyInFlight = AtomicBoolean(false)

    /** Sends the import events to Dart. */
    private var importEventsApi: ImportEventsApi? = null

    /** Sends the foreground notification actions to Dart. */
    private var serviceEventsApi: ServiceEventsApi? = null

    /** Whether the Stop action of the notification is waiting for Dart. */
    private var pendingStopSessions = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        ImportApi.setUp(messenger, this)
        RuntimeApi.setUp(messenger, this)
        ServiceApi.setUp(messenger, this)
        ShareApi.setUp(messenger, this)
        SystemUiApi.setUp(messenger, this)
        importEventsApi = ImportEventsApi(messenger)
        serviceEventsApi = ServiceEventsApi(messenger)
        RustDroidService.stopSessionsCallback = {
            val api = serviceEventsApi
            if (api == null) {
                false
            } else {
                api.stopSessionsRequested { result ->
                    if (result.isFailure) {
                        Log.w(
                            TAG,
                            "The stop action could not be delivered from service.",
                            result.exceptionOrNull(),
                        )
                        RustDroidService.stop(this)
                    }
                }
                true
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        ImportApi.setUp(messenger, null)
        RuntimeApi.setUp(messenger, null)
        ServiceApi.setUp(messenger, null)
        ShareApi.setUp(messenger, null)
        SystemUiApi.setUp(messenger, null)
        RustDroidService.stopSessionsCallback = null
        importEventsApi = null
        serviceEventsApi = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        collectNotificationAction(intent)
        collectSharedUris(intent)
        // A staged copy that outlived the process is garbage: nothing would
        // ever remove it. The sweep runs in the background, the UI thread
        // must not wait for the file system.
        copyExecutor.execute { sweepStaleStaging() }
        copyExecutor.execute { sweepSharedFiles() }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            window.decorView.setOnSystemUiVisibilityChangeListener { visibility ->
                systemNavigationBarVisible =
                    visibility and View.SYSTEM_UI_FLAG_HIDE_NAVIGATION == 0
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        collectNotificationAction(intent)
        deliverNotificationAction()
        collectSharedUris(intent)
        // Tell Dart that new files arrived while the app is running.
        importEventsApi?.sharedFilesAvailable { _ -> }
    }

    override fun onDestroy() {
        copyExecutor.shutdown()
        window.decorView.removeCallbacks(applyNavigation)
        // A picker that is still open loses its result when the activity goes
        // away: answer it, so the Dart future does not wait forever.
        pendingResult?.let { reply ->
            pendingResult = null
            reply(Result.failure<String?>(FlutterError(ERROR_COPY_FAILED, "The import was interrupted.", null)))
        }
        super.onDestroy()
    }

    /**
     * The app consumes the shared files itself ([ImportApi]), so a VIEW
     * intent must not be turned into a deep link: the `content://` URI is not
     * a route and would replace the navigation stack.
     */
    override fun shouldHandleDeeplinking(): Boolean = false

    override fun onPostResume() {
        super.onPostResume()
        applyImmersiveNavigation()
        deliverNotificationAction()
    }

    /**
     * Remembers the Stop action of the notification in the launch intent.
     *
     * The action is consumed (the intent action is cleared) so a configuration
     * change does not deliver it twice.
     */
    private fun collectNotificationAction(intent: Intent?) {
        if (intent?.action != RustDroidService.ACTION_STOP_SESSIONS) return
        intent.action = null
        // Only the PendingIntent of this process carries the token: a
        // forged intent with the public action is ignored.
        if (intent.getStringExtra(RustDroidService.EXTRA_STOP_TOKEN) !=
            RustDroidService.stopToken
        ) {
            Log.w(TAG, "Ignoring a Stop action without the process token.")
            return
        }
        pendingStopSessions = true
    }

    /**
     * Sends the remembered Stop action to Dart once the channel exists.
     *
     * The action stays pending until Dart answered: a call that fails (the
     * handler is not installed yet) is retried on the next resume instead of
     * being lost.
     */
    private fun deliverNotificationAction() {
        if (!pendingStopSessions) return
        val api = serviceEventsApi ?: return
        api.stopSessionsRequested { result ->
            if (result.isSuccess) {
                pendingStopSessions = false
            } else {
                result.exceptionOrNull()?.let {
                    Log.w(TAG, "The stop action could not be delivered.", it)
                }
            }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) applyImmersiveNavigation()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        applyImmersiveNavigation()
    }

    /**
     * Keeps touches in the visible navigation bar band out of the app.
     *
     * While the navigation bar is hidden the system still shows it
     * transiently for an edge swipe. A touch that lands on that band belongs
     * to the system gesture, not to the content below it: it is consumed here
     * so the app decides what happens with it.
     */
    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (!immersiveNavigationEnabled || imeVisible) {
            consumingBarTouch = false
            return super.dispatchTouchEvent(event)
        }
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            val insets = ViewCompat.getRootWindowInsets(window.decorView)
            val barInsets = insets?.let(::navigationBarInsets)
            val width = window.decorView.width
            val height = window.decorView.height
            consumingBarTouch = barInsets != null && (
                (barInsets.bottom > 0 && event.y >= height - barInsets.bottom) ||
                    (barInsets.right > 0 && event.x >= width - barInsets.right) ||
                    (barInsets.left > 0 && event.x <= barInsets.left)
                )
        }
        if (consumingBarTouch) {
            if (event.actionMasked == MotionEvent.ACTION_UP ||
                event.actionMasked == MotionEvent.ACTION_CANCEL
            ) {
                consumingBarTouch = false
            }
            return true
        }
        return super.dispatchTouchEvent(event)
    }

    /** The insets of the navigation bar, in pixels. */
    private fun navigationBarInsets(insets: WindowInsetsCompat): Insets {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            return insets.getInsetsIgnoringVisibility(
                WindowInsetsCompat.Type.navigationBars(),
            )
        }
        val stable = insets.stableInsets
        if (stable.left + stable.right + stable.bottom > 0) {
            return Insets.of(stable.left, 0, stable.right, stable.bottom)
        }
        val bars = insets.getInsets(WindowInsetsCompat.Type.navigationBars())
        if (bars.left + bars.right + bars.bottom > 0) return bars
        return legacyNavigationBarInsets()
    }

    /** The navigation bar insets of Android < 11, from the system resources. */
    private fun legacyNavigationBarInsets(): Insets {
        val rotation = windowManager.defaultDisplay.rotation
        if (resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE) {
            val width = systemDimension("navigation_bar_width")
            if (width > 0) {
                return if (rotation == Surface.ROTATION_270) {
                    Insets.of(width, 0, 0, 0)
                } else {
                    Insets.of(0, 0, width, 0)
                }
            }
        }
        val height = systemDimension("navigation_bar_height")
        return Insets.of(0, 0, 0, height)
    }

    /** A dimension of the Android framework resources, 0 when it is unknown. */
    private fun systemDimension(name: String): Int {
        val id = resources.getIdentifier(name, "dimen", "android")
        return if (id > 0) resources.getDimensionPixelSize(id) else 0
    }

    /** Hides the navigation bar while the guard is active. */
    private fun applyImmersiveNavigation() {
        if (!immersiveNavigationEnabled) return

        val controller = WindowCompat.getInsetsController(window, window.decorView)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        controller.show(WindowInsetsCompat.Type.statusBars())
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (imeVisible) {
            controller.show(WindowInsetsCompat.Type.navigationBars())
        } else {
            controller.hide(WindowInsetsCompat.Type.navigationBars())
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            val hidden =
                window.decorView.systemUiVisibility and
                    View.SYSTEM_UI_FLAG_HIDE_NAVIGATION != 0
            systemNavigationBarVisible = !hidden
        }
    }

    /** Shows the navigation bar again. */
    private fun restoreNavigationBar() {
        immersiveNavigationEnabled = false
        window.decorView.removeCallbacks(applyNavigation)
        window.decorView.post {
            val controller = WindowCompat.getInsetsController(window, window.decorView)
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
            controller.show(WindowInsetsCompat.Type.navigationBars())
        }
    }

    override fun getNativeLibraryDir(): String = applicationInfo.nativeLibraryDir

    /**
     * Whether the app may read and write the shared storage.
     *
     * The all-files access exists from Android 11; below it the legacy
     * storage permission is enough.
     */
    override fun hasAllFilesAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            android.os.Environment.isExternalStorageManager()
        } else {
            true
        }
    }

    /** Starts (or updates) the foreground IDE session. */
    override fun startSession(label: String?) {
        val sessionLabel = label ?: RustDroidService.DEFAULT_LABEL
        requestNotificationPermission()
        RustDroidService.start(this, sessionLabel)
    }

    /** Stops the foreground IDE session. */
    override fun stopSession() {
        RustDroidService.stop(this)
    }

    /** Hides the navigation bar while the guard is active. */
    override fun enableImmersiveNavigation() {
        immersiveNavigationEnabled = true
        window.decorView.post(applyNavigation)
    }

    /** Shows the navigation bar again. */
    override fun disableImmersiveNavigation() {
        restoreNavigationBar()
    }

    /** Reports the visibility of the software keyboard. */
    override fun setImeVisible(visible: Boolean?) {
        val visibleValue = visible ?: false
        if (visibleValue != imeVisible) {
            imeVisible = visibleValue
            window.decorView.removeCallbacks(applyNavigation)
            window.decorView.post(applyNavigation)
        }
    }

    /** The insets of the navigation bar, in logical pixels. */
    override fun getNavigationBarInsets(): NavigationBarInsets {
        val rootInsets = ViewCompat.getRootWindowInsets(window.decorView)
        val bars = rootInsets?.let(::navigationBarInsets)
        // The left and right edges are the back gesture area of
        // the system, which is reported as the system gestures
        // and not as the navigation bar.
        val gestures = rootInsets?.getInsets(WindowInsetsCompat.Type.systemGestures())
        val density = resources.displayMetrics.density.toDouble()
        return NavigationBarInsets(
            left = ((gestures?.left ?: 0).takeIf { it > 0 }
                ?: bars?.left ?: 0).toDouble() / density,
            right = ((gestures?.right ?: 0).takeIf { it > 0 }
                ?: bars?.right ?: 0).toDouble() / density,
            bottom = (bars?.bottom ?: 0).toDouble() / density,
        )
    }

    /**
     * Asks for the notification permission of Android 13+.
     *
     * The notification of the foreground service carries the Return and Stop
     * actions: without the permission the service still runs, but the user
     * cannot see or act on it. The request is best effort: a denied
     * permission does not block the session.
     */
    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        if (notificationPermissionRequested) return
        notificationPermissionRequested = true
        requestPermissions(
            arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
            REQUEST_NOTIFICATIONS,
        )
    }

    /** Opens the system screen that grants the all-files access. */
    override fun requestAllFilesAccess() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val intent = Intent(
            android.provider.Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
            android.net.Uri.parse("package:$packageName"),
        )
        try {
            startActivity(intent)
        } catch (e: ActivityNotFoundException) {
            startActivity(Intent(android.provider.Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
        }
    }

    /**
     * Shares a file through the Android share sheet (ACTION_SEND).
     *
     * The file is copied into the shared cache directory first so another app
     * can only read the granted content URI.
     */
    override fun shareFile(
        path: String,
        subject: String?,
        callback: (Result<Unit>) -> Unit,
    ) {
        if (path.isBlank()) {
            callback(
                Result.failure(
                    FlutterError(ERROR_FILE_MISSING, "The file path is missing.", null),
                ),
            )
            return
        }
        copyExecutor.execute {
            val prepared = try {
                Result.success(prepareShare(path))
            } catch (error: Throwable) {
                Result.failure(error)
            }
            runOnUiThread {
                val file = prepared.getOrNull()
                if (file == null) {
                    callback(Result.failure(prepared.exceptionOrNull()!!))
                    return@runOnUiThread
                }
                val (uri, mimeType) = file
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = mimeType
                    putExtra(Intent.EXTRA_STREAM, uri)
                    if (!subject.isNullOrBlank()) {
                        putExtra(Intent.EXTRA_SUBJECT, subject)
                        putExtra(Intent.EXTRA_TITLE, subject)
                    }
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    clipData = android.content.ClipData.newUri(
                        contentResolver,
                        subject ?: "Shared file",
                        uri,
                    )
                }
                try {
                    startActivity(Intent.createChooser(intent, subject ?: "Share"))
                    callback(Result.success(Unit))
                } catch (error: ActivityNotFoundException) {
                    callback(
                        Result.failure(
                            FlutterError(ERROR_NO_VIEWER, "No app can share this file.", null)
                        )
                    )
                } catch (error: RuntimeException) {
                    Log.w(TAG, "Share chooser failed for $path", error)
                    callback(
                        Result.failure(
                            FlutterError(ERROR_SHARE_FAILED, "The file could not be shared.", null)
                        )
                    )
                }
            }
        }
    }

    /**
     * Opens a file with another app through the Android chooser.
     *
     * The file can live anywhere in the private storage, so it is copied into
     * the shared cache directory first: another app can only read a URI we
     * grant, and the FileProvider exposes exactly that directory.
     */
    override fun openWithSystemApp(path: String, callback: (Result<Unit>) -> Unit) {
        // The copy of a large file must not run on the UI thread: it runs on the
        // copy executor and the chooser (and the reply) come back to it.
        copyExecutor.execute {
            val prepared = try {
                Result.success(prepareShare(path))
            } catch (error: Throwable) {
                Result.failure(error)
            }
            runOnUiThread {
                val file = prepared.getOrNull()
                if (file == null) {
                    callback(Result.failure(prepared.exceptionOrNull()!!))
                    return@runOnUiThread
                }
                val (uri, mimeType) = file
                val intent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, mimeType)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                try {
                    startActivity(Intent.createChooser(intent, "Open with"))
                    callback(Result.success(Unit))
                } catch (error: ActivityNotFoundException) {
                    callback(
                        Result.failure(
                            FlutterError(ERROR_NO_VIEWER, "No app can open this file.", null)
                        )
                    )
                } catch (error: RuntimeException) {
                    Log.w(TAG, "Open-with chooser failed for $path", error)
                    callback(
                        Result.failure(
                            FlutterError(ERROR_SHARE_FAILED, "The file could not be opened.", null)
                        )
                    )
                }
            }
        }
    }

    /**
     * Copies [path] into the shared cache and returns its content URI and MIME type.
     *
     * Only a file inside the projects (or the import staging area) is shared:
     * the canonical path is checked, so a symlink of a project cannot hand out
     * a private file such as an SSH key. The copy has a unique name, so a grant
     * of an earlier share can never read a later file.
     */
    private fun prepareShare(path: String): Pair<Uri, String> {
        val source = File(path).canonicalFile
        if (!source.isFile) {
            throw FlutterError(ERROR_FILE_MISSING, "The file does not exist.", null)
        }
        if (!isInsideShareRoots(source)) {
            throw FlutterError(
                ERROR_SHARE_DENIED,
                "Only files of the projects can be opened in another app.",
                null,
            )
        }
        if (source.length() > MAX_SHARED_FILE_BYTES) {
            throw FlutterError(
                ERROR_FILE_TOO_LARGE,
                "The file is too large to open in another app.",
                null,
            )
        }
        val directory = File(cacheDir, SHARED_DIRECTORY)
        if (!directory.exists() && !directory.mkdirs()) {
            throw FlutterError(ERROR_SHARE_FAILED, "The shared directory could not be created.", null)
        }
        val destination = File(directory, "${SafImportNames.newStagingId()}-${source.name}")
        try {
            source.inputStream().use { input ->
                destination.outputStream().use { output ->
                    val buffer = ByteArray(COPY_BUFFER_SIZE)
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        output.write(buffer, 0, read)
                    }
                }
            }
        } catch (error: IOException) {
            destination.delete()
            throw FlutterError(
                ERROR_SHARE_FAILED,
                error.message ?: "The file could not be shared.",
                null,
            )
        }

        val uri = try {
            FileProvider.getUriForFile(this, "$packageName.fileprovider", destination)
        } catch (error: IllegalArgumentException) {
            throw FlutterError(ERROR_SHARE_FAILED, "The file could not be shared.", null)
        }
        val mimeType = contentResolver.getType(uri)
            ?: MimeTypeMap.getSingleton().getMimeTypeFromExtension(source.extension.lowercase())
            ?: MIME_OCTET_STREAM
        return uri to mimeType
    }

    /** Whether [file] (canonical) lives inside a directory a file may be shared from. */
    private fun isInsideShareRoots(file: File): Boolean {
        val roots = listOf(
            File(getDir("flutter", MODE_PRIVATE), "RustDroid/Projects"),
            File(getDir("flutter", MODE_PRIVATE), "RustDroid/exports"),
            File("/storage/emulated/0/RustDroid/Projects"),
            File("/storage/emulated/0/RustDroid/exports"),
            SafImportNames.stagingRoot(filesDir),
            SafImportNames.stagingRoot(cacheDir),
        )
        return roots.any { root ->
            val canonical = root.canonicalFile
            file.path == canonical.path ||
                file.path.startsWith(canonical.path + File.separator)
        }
    }

    override fun pickFolder(callback: (Result<String?>) -> Unit) {
        launchPicker(REQUEST_PICK_FOLDER, callback, ::createFolderIntent)
    }

    override fun pickZip(callback: (Result<String?>) -> Unit) {
        launchPicker(REQUEST_PICK_ZIP, callback, ::createZipIntent)
    }

    /**
     * Collects the URIs of a VIEW / SEND / SEND_MULTIPLE intent.
     *
     * The action of the intent is cleared afterwards, so a re-delivery of the
     * same intent (a configuration change for example) does not collect the
     * files twice.
     */
    private fun collectSharedUris(intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        val isShareAction =
            action == Intent.ACTION_VIEW ||
                action == Intent.ACTION_SEND ||
                action == Intent.ACTION_SEND_MULTIPLE
        if (!isShareAction) return
        when (action) {
            Intent.ACTION_VIEW -> intent.data?.let { pendingSharedUris.add(it) }
            Intent.ACTION_SEND ->
                (intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)?.let { pendingSharedUris.add(it) }
            Intent.ACTION_SEND_MULTIPLE ->
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let { pendingSharedUris.addAll(it) }
        }
        if (pendingSharedUris.isEmpty()) {
            val clip = intent.clipData
            for (index in 0 until (clip?.itemCount ?: 0)) {
                clip?.getItemAt(index)?.uri?.let { pendingSharedUris.add(it) }
            }
        }
        intent.action = null
    }

    /**
     * Copies the shared URIs into the staging area and answers Dart with the
     * local paths.
     */
    override fun takeSharedFiles(callback: (Result<List<String>>) -> Unit) {
        if (pendingSharedUris.isEmpty()) {
            callback(Result.success(emptyList<String>()))
            return
        }
        val uris = pendingSharedUris.toList()
        pendingSharedUris.clear()

        copyInFlight.set(true)
        val answer = PendingAnswer<List<String>>(callback)
        try {
            copyExecutor.execute {
                try {
                    // One workspace directory for the whole batch, so the
                    // shared files open together in the editor.
                    val directory = File(File(cacheDir, "imports"), "shared-${SafImportNames.newStagingId()}")
                    if (!directory.exists() && !directory.mkdirs()) {
                        throw IOException("Cannot create ${directory.absolutePath}")
                    }
                    answer.success(uris.map { copySharedToCache(it, directory) })
                } catch (error: Throwable) {
                    answer.error(ERROR_COPY_FAILED, describeCopyError(error), null)
                } finally {
                    answer.errorIfPending(ERROR_COPY_FAILED, "The shared file was not copied.")
                    copyInFlight.set(false)
                }
            }
        } catch (error: Throwable) {
            copyInFlight.set(false)
            answer.error(ERROR_COPY_FAILED, describeCopyError(error), null)
        }
    }

    /** Copies one shared URI into [directory]. */
    private fun copySharedToCache(uri: Uri, directory: File): String {
        val displayName = queryOpenableName(uri) ?: uri.lastPathSegment ?: "shared_file"
        val destination = File(directory, File(displayName).name)
        copyDocument(uri, destination, CopyBudget())
        return destination.absolutePath
    }

    /** Reads the display name of a document, `null` when the provider has none. */
    private fun queryOpenableName(uri: Uri): String? {
        val cursor = contentResolver.query(
            uri,
            arrayOf(OpenableColumns.DISPLAY_NAME),
            null,
            null,
            null
        ) ?: return null
        cursor.use {
            if (!it.moveToFirst()) return null
            val index = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            return if (index >= 0) it.getString(index) else null
        }
    }

    /**
     * Opens the platform picker and remembers the API reply until the
     * activity reports back.
     */
    private fun launchPicker(
        requestCode: Int,
        reply: (Result<String?>) -> Unit,
        createIntent: () -> Intent
    ) {
        if (pendingResult != null) {
            reply(Result.failure<String?>(FlutterError(ERROR_BUSY, "Another import picker is already open.", null)))
            return
        }
        if (copyInFlight.get()) {
            reply(Result.failure<String?>(FlutterError(ERROR_BUSY, "An import is still running.", null)))
            return
        }

        val intent = try {
            createIntent()
        } catch (e: Exception) {
            reply(Result.failure<String?>(FlutterError(ERROR_NO_PICKER, "No document picker is available on this device.", null)))
            return
        }

        pendingResult = reply
        try {
            startActivityForResult(intent, requestCode)
        } catch (e: ActivityNotFoundException) {
            pendingResult = null
            reply(Result.failure<String?>(FlutterError(ERROR_NO_PICKER, "No document picker is available on this device.", null)))
        }
    }

    private fun createFolderIntent(): Intent {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        intent.addFlags(
            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
        )
        return intent
    }

    private fun createZipIntent(): Intent {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
        intent.addCategory(Intent.CATEGORY_OPENABLE)
        intent.type = "*/*"
        intent.putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(MIME_ZIP, MIME_OCTET_STREAM))
        intent.addFlags(
            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
        )
        return intent
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_PICK_FOLDER && requestCode != REQUEST_PICK_ZIP) {
            return
        }

        val reply = pendingResult
        pendingResult = null
        if (reply == null) {
            return
        }

        val pickedUri = data?.data
        if (resultCode != Activity.RESULT_OK || pickedUri == null) {
            // The user dismissed the picker: there is nothing to import.
            reply(Result.success<String?>(null))
            return
        }

        copyInFlight.set(true)
        val answer = PendingAnswer<String?>(reply)
        try {
            copyExecutor.execute {
                try {
                    val localPath = if (requestCode == REQUEST_PICK_FOLDER) {
                        copyTreeToAppStorage(pickedUri)
                    } else {
                        copyArchiveToCache(pickedUri)
                    }
                    answer.success(localPath)
                } catch (error: Throwable) {
                    // An `Error` (an `OutOfMemoryError` for example) is not an
                    // `Exception`: it has to be caught here as well, or the
                    // result would never be answered and the Dart future
                    // would wait forever.
                    answer.error(ERROR_COPY_FAILED, describeCopyError(error), null)
                } finally {
                    // The result is answered exactly once: this is the last
                    // chance for a copy that ended in an unexpected way.
                    answer.errorIfPending(ERROR_COPY_FAILED, "The import did not finish.")
                    copyInFlight.set(false)
                }
            }
        } catch (error: Throwable) {
            // The executor is gone, the activity is being destroyed.
            copyInFlight.set(false)
            answer.error(ERROR_COPY_FAILED, describeCopyError(error), null)
        }
    }

    /**
     * Removes a staged copy the platform made for an import.
     *
     * Only a path inside the staging area of the app is removed: the method
     * is called with a path that comes from the Dart side, so it must not be
     * able to delete anything else.
     */
    override fun discardStaging(path: String?, callback: (Result<Boolean>) -> Unit) {
        if (path.isNullOrBlank()) {
            callback(Result.failure<Boolean>(FlutterError(ERROR_BAD_ARGUMENT, "No staging path was given.", null)))
            return
        }

        val answer = PendingAnswer<Boolean>(callback)
        try {
            copyExecutor.execute {
                try {
                    val removed = deleteStagedPath(path)
                    answer.success(removed)
                } catch (error: Throwable) {
                    answer.error(ERROR_DISCARD_FAILED, describeCopyError(error), null)
                } finally {
                    answer.errorIfPending(ERROR_DISCARD_FAILED, "The staged copy was not removed.")
                }
            }
        } catch (error: Throwable) {
            answer.error(ERROR_DISCARD_FAILED, describeCopyError(error), null)
        }
    }

    /**
     * Deletes the staged copy at [path] and reports whether something was
     * removed.
     *
     * The path must live inside `filesDir/imports` or `cacheDir/imports`. The
     * canonical path is compared, so neither a relative path nor a path with
     * a `..` segment can escape the staging area. The empty directory of the
     * staged import is removed as well.
     */
    private fun deleteStagedPath(path: String): Boolean {
        val target = File(path).canonicalFile
        val roots = listOf(
            SafImportNames.stagingRoot(filesDir).canonicalFile,
            SafImportNames.stagingRoot(cacheDir).canonicalFile,
        )
        val inside = roots.any { root ->
            target.path == root.path || target.path.startsWith(root.path + File.separator)
        }
        if (!inside) {
            throw IOException("The path is not inside the import staging area.")
        }

        val existed = target.exists()
        if (existed && !target.deleteRecursively() && target.exists()) {
            throw IOException("The staged copy could not be removed.")
        }
        deleteEmptyStagingDirectory(target.parentFile, roots)
        return existed
    }

    /**
     * Removes the directory of a staged import when it is empty.
     *
     * The staged copy of a folder lives in a directory of its own, so the
     * directory would stay behind as an empty folder after the copy was
     * removed.
     */
    private fun deleteEmptyStagingDirectory(directory: File?, roots: List<File>) {
        if (directory == null || !directory.isDirectory) {
            return
        }
        val inside = roots.any { root ->
            directory.path != root.path && directory.path.startsWith(root.path + File.separator)
        }
        if (!inside) {
            return
        }
        val empty = directory.list()?.isEmpty() == true
        if (empty) {
            directory.delete()
        }
    }

    /**
     * Removes the staged imports of an earlier run.
     *
     * A staged copy is a temporary copy of a picked folder or archive. When
     * the process died while a copy was staged, nothing would ever remove it.
     * Entries that are younger than [STAGING_MAX_AGE_MILLIS] are kept: they
     * can belong to a pick that is still running.
     */
    private fun sweepStaleStaging() {
        val deadline = System.currentTimeMillis() - STAGING_MAX_AGE_MILLIS
        sweepStagingDirectory(SafImportNames.stagingRoot(filesDir), deadline)
        sweepStagingDirectory(SafImportNames.stagingRoot(cacheDir), deadline)
    }

    private fun sweepStagingDirectory(directory: File, deadline: Long) {
        val children = directory.listFiles() ?: return
        for (child in children) {
            if (child.lastModified() < deadline) {
                child.deleteRecursively()
            }
        }
    }

    /**
     * Removes the copies that were made to open a file in another app.
     *
     * The other app reads the copy asynchronously, so it cannot be deleted
     * right after the chooser returns: the copies are swept at the next start
     * instead.
     */
    private fun sweepSharedFiles() {
        val directory = File(cacheDir, SHARED_DIRECTORY)
        val deadline = System.currentTimeMillis() - SHARED_MAX_AGE_MILLIS
        for (child in directory.listFiles() ?: return) {
            if (child.lastModified() < deadline) {
                child.deleteRecursively()
            }
        }
    }

    /**
     * Copies the picked tree into `filesDir/imports/<id>/<name>` and
     * returns the absolute path of the copy.
     *
     * The picked folder name is kept as the leaf directory so the imported
     * project keeps the name the user gave it.
     */
    private fun copyTreeToAppStorage(pickedUri: Uri): String {
        val tree = DocumentTree(pickedUri)
        val rootId = tree.rootDocumentId()
        val rootName = queryDisplayName(tree.documentUri(rootId)) ?: SafImportNames.DEFAULT_NAME

        val stagingId = SafImportNames.newStagingId()
        val destination = SafImportNames.stagedFolderPath(filesDir, stagingId, rootName)
        val importDir = destination.parentFile
        if (importDir == null) {
            throw IOException("Cannot create ${destination.absolutePath}")
        }
        if (!importDir.exists() && !importDir.mkdirs()) {
            throw IOException("Cannot create ${importDir.absolutePath}")
        }

        if (!destination.exists() && !destination.mkdirs()) {
            // Do not keep an empty staging directory behind.
            importDir.delete()
            throw IOException("Cannot create ${destination.absolutePath}")
        }

        try {
            tree.copyInto(rootId, destination, 0, CopyBudget())
        } catch (error: Throwable) {
            // Do not keep a half copied folder around.
            destination.deleteRecursively()
            importDir.delete()
            throw error
        }
        return destination.absolutePath
    }

    /**
     * Copies the picked archive into `cacheDir/imports/<id>.zip` and
     * returns the absolute path of the copy.
     *
     * The picked file is checked before it is copied: the mime type hint of
     * the picker is only advisory, so a document that is not a ZIP archive is
     * rejected with a readable message.
     */
    private fun copyArchiveToCache(pickedUri: Uri): String {
        val displayName = queryDisplayName(pickedUri)
        val mimeType = queryMimeType(pickedUri)
        if (!SafImportNames.isZipDocument(mimeType, displayName)) {
            throw IOException("The selected file is not a ZIP archive.")
        }

        val stagingId = SafImportNames.newStagingId()
        val destination = SafImportNames.stagedArchivePath(cacheDir, stagingId)
        val stagingDir = destination.parentFile
        if (stagingDir == null) {
            throw IOException("Cannot create ${destination.absolutePath}")
        }
        if (!stagingDir.exists() && !stagingDir.mkdirs()) {
            throw IOException("Cannot create ${stagingDir.absolutePath}")
        }

        try {
            copyDocument(pickedUri, destination, CopyBudget())
        } catch (error: Throwable) {
            // Do not keep a half copied archive behind.
            destination.delete()
            stagingDir.delete()
            throw error
        }
        return destination.absolutePath
    }

    /** Reads the display name of a document, `null` when the provider has none. */
    private fun queryDisplayName(documentUri: Uri): String? =
        queryDocumentColumn(documentUri, DocumentsContract.Document.COLUMN_DISPLAY_NAME)

    /** Reads the mime type of a document, `null` when the provider has none. */
    private fun queryMimeType(documentUri: Uri): String? =
        queryDocumentColumn(documentUri, DocumentsContract.Document.COLUMN_MIME_TYPE)

    /** Reads a single column of a document, `null` when it is not available. */
    private fun queryDocumentColumn(documentUri: Uri, column: String): String? {
        val cursor = contentResolver.query(
            documentUri,
            arrayOf(column),
            null,
            null,
            null
        ) ?: return null

        cursor.use {
            if (!it.moveToFirst()) {
                return null
            }
            val index = it.getColumnIndex(column)
            return if (index >= 0) it.getString(index) else null
        }
    }

    /**
     * Copies a single document into [destination] with a buffer.
     *
     * The copied bytes are counted against the budget of the import, so a
     * document that is bigger than the budget stops the copy instead of
     * filling the storage of the device.
     */
    private fun copyDocument(sourceUri: Uri, destination: File, budget: CopyBudget) {
        val parent = destination.parentFile
        if (parent != null && !parent.exists() && !parent.mkdirs()) {
            throw IOException("Cannot create ${parent.absolutePath}")
        }

        val input: InputStream = contentResolver.openInputStream(sourceUri)
            ?: throw IOException("Cannot open the selected file.")
        try {
            input.use { source ->
                FileOutputStream(destination).use { target ->
                    val buffer = ByteArray(COPY_BUFFER_SIZE)
                    while (true) {
                        val read = source.read(buffer)
                        if (read < 0) {
                            break
                        }
                        budget.addBytes(read.toLong())
                        target.write(buffer, 0, read)
                    }
                    target.flush()
                }
            }
        } catch (error: Throwable) {
            // Do not keep a half copied document behind.
            destination.delete()
            throw error
        }
    }

    /** A readable description of a failed copy. */
    private fun describeCopyError(error: Throwable): String {
        return when (error) {
            is OutOfMemoryError -> "The selection is too large to import."
            is StackOverflowError -> "The selected folder is nested too deeply to import."
            else -> error.message ?: "The selected item could not be copied."
        }
    }

    /**
     * Walks a picked document tree with the [DocumentsContract] tree API.
     *
     * `ACTION_OPEN_DOCUMENT_TREE` hands out a tree URI, but a few providers
     * return a plain document URI, so both flavours are supported.
     */
    private inner class DocumentTree(private val rootUri: Uri) {

        private val treeId: String? = try {
            DocumentsContract.getTreeDocumentId(rootUri)
        } catch (e: IllegalArgumentException) {
            null
        }

        fun rootDocumentId(): String {
            if (treeId != null) {
                return treeId
            }
            return try {
                DocumentsContract.getDocumentId(rootUri)
            } catch (e: IllegalArgumentException) {
                throw IOException("The selected folder cannot be read.")
            }
        }

        fun documentUri(documentId: String): Uri {
            if (treeId != null) {
                return DocumentsContract.buildDocumentUriUsingTree(rootUri, documentId)
            }
            val authority = rootUri.getAuthority()
                ?: throw IOException("The selected folder cannot be read.")
            return DocumentsContract.buildDocumentUri(authority, documentId)
        }

        fun childrenUri(documentId: String): Uri {
            if (treeId != null) {
                return DocumentsContract.buildChildDocumentsUriUsingTree(rootUri, documentId)
            }
            val authority = rootUri.getAuthority()
                ?: throw IOException("The selected folder cannot be read.")
            return DocumentsContract.buildChildDocumentsUri(authority, documentId)
        }

        /**
         * Recursively copies the content of [directoryId] into [destination].
         *
         * The copy is bounded: it stops after [MAX_DEPTH] levels, after
         * [MAX_TOTAL_BYTES] bytes and after [MAX_FILE_COUNT] files. A picked
         * tree is controlled by whoever shares the storage with the app, so
         * it must not be able to exhaust the memory or the storage of the
         * device.
         */
        fun copyInto(directoryId: String, destination: File, depth: Int, budget: CopyBudget) {
            if (depth > MAX_DEPTH) {
                throw IOException(
                    "The selected folder is nested too deeply (more than $MAX_DEPTH levels)."
                )
            }

            val projection = arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE
            )
            val cursor = contentResolver.query(
                childrenUri(directoryId),
                projection,
                null,
                null,
                null
            ) ?: throw IOException("The selected folder cannot be read.")

            cursor.use {
                val idIndex = it.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIndex = it.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeIndex = it.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)

                while (it.moveToNext()) {
                    if (idIndex < 0) {
                        continue
                    }
                    val documentId = it.getString(idIndex) ?: continue
                    val displayName = if (nameIndex >= 0) it.getString(nameIndex) else null
                    val mimeType = if (mimeIndex >= 0) it.getString(mimeIndex) else null

                    budget.addFile()
                    val target = File(destination, fileName(displayName, mimeType))
                    if (mimeType == DocumentsContract.Document.MIME_TYPE_DIR) {
                        if (!target.exists() && !target.mkdirs()) {
                            throw IOException("Cannot create ${target.absolutePath}")
                        }
                        copyInto(documentId, target, depth + 1, budget)
                    } else {
                        copyDocument(documentUri(documentId), target, budget)
                    }
                }
            }
        }

        /** Builds a file name, falling back to the mime type for the extension. */
        private fun fileName(displayName: String?, mimeType: String?): String {
            val extension = mimeType?.let { MimeTypeMap.getSingleton().getExtensionFromMimeType(it) }
            return SafImportNames.fileName(displayName, extension)
        }
    }

    /**
     * The budget of a single import.
     *
     * The budget keeps a hostile or broken document tree from filling the
     * storage of the device: at most [MAX_TOTAL_BYTES] bytes and
     * [MAX_FILE_COUNT] files are copied.
     */
    private class CopyBudget {
        private var totalBytes = 0L
        private var fileCount = 0

        /** Counts the bytes that were copied. */
        fun addBytes(count: Long) {
            totalBytes += count
            if (totalBytes > MAX_TOTAL_BYTES) {
                throw IOException(
                    "The selection is too large to import (more than " +
                        "${MAX_TOTAL_BYTES / (1024 * 1024)} MB)."
                )
            }
        }

        /** Counts a copied file. */
        fun addFile() {
            fileCount += 1
            if (fileCount > MAX_FILE_COUNT) {
                throw IOException(
                    "The selection contains too many files (more than $MAX_FILE_COUNT)."
                )
            }
        }
    }

    /**
     * Answers an API reply exactly once.
     *
     * The copy runs on a background thread while the reply has to be
     * delivered on the main thread. The flag makes sure that the success,
     * the error and the fallback of the `finally` block never answer the
     * reply twice.
     */
    private inner class PendingAnswer<T>(private val reply: (Result<T>) -> Unit) {

        private val answered = AtomicBoolean(false)

        /** Answers with the value of the API call. */
        fun success(value: T) {
            answer { reply(Result.success(value)) }
        }

        /** Answers with an error. */
        fun error(code: String, message: String, details: Any?) {
            answer { reply(Result.failure<T>(FlutterError(code, message, details))) }
        }

        /** Answers with an error when nothing answered the reply yet. */
        fun errorIfPending(code: String, message: String) {
            answer { reply(Result.failure<T>(FlutterError(code, message, null))) }
        }

        private fun answer(block: () -> Unit) {
            runOnUiThread {
                if (!answered.compareAndSet(false, true)) {
                    return@runOnUiThread
                }
                try {
                    block()
                } catch (error: Throwable) {
                    // The engine is gone: there is nobody left to answer.
                    Log.w(TAG, "The import result could not be delivered.", error)
                }
            }
        }
    }

    private companion object {
        const val TAG = "RustdroidImport"

        const val REQUEST_PICK_FOLDER = 4311
        const val REQUEST_PICK_ZIP = 4312
        const val REQUEST_NOTIFICATIONS = 4313

        const val ERROR_BUSY = "picker_busy"
        const val ERROR_NO_PICKER = "picker_unavailable"
        const val ERROR_COPY_FAILED = "copy_failed"
        const val ERROR_DISCARD_FAILED = "discard_failed"
        const val ERROR_BAD_ARGUMENT = "bad_argument"
        const val ERROR_FILE_MISSING = "file_missing"
        const val ERROR_FILE_TOO_LARGE = "file_too_large"
        const val ERROR_SHARE_FAILED = "share_failed"
        const val ERROR_SHARE_DENIED = "share_denied"
        const val ERROR_NO_VIEWER = "no_viewer"

        const val MIME_ZIP = "application/zip"
        const val MIME_OCTET_STREAM = "application/octet-stream"

        /** The cache directory the files opened by another app are copied to. */
        const val SHARED_DIRECTORY = "shared"

        /** The largest file that is handed to another app. */
        const val MAX_SHARED_FILE_BYTES = 128L * 1024L * 1024L

        /** The age a shared copy must have before the startup sweep removes it. */
        const val SHARED_MAX_AGE_MILLIS = 24L * 60L * 60L * 1000L

        const val COPY_BUFFER_SIZE = 64 * 1024

        /** The deepest level of a picked tree that is copied. */
        const val MAX_DEPTH = 64

        /** The number of bytes a single import may copy. */
        const val MAX_TOTAL_BYTES = 512L * 1024L * 1024L

        /** The number of files a single import may copy. */
        const val MAX_FILE_COUNT = 20_000

        /** The age a staged copy must have before the startup sweep removes it. */
        const val STAGING_MAX_AGE_MILLIS = 10L * 60L * 1000L
    }
}
