package dev.masum.rustdroid

import java.io.File
import java.util.UUID

/**
 * The pure helpers of the SAF import feature.
 *
 * The object has no Android dependency on purpose: every function is a plain
 * computation on strings and paths, so it can be covered by a JVM unit test
 * without an emulator and without a device.
 *
 * The helpers own the rules that keep a picked document safe to copy into the
 * storage of the app:
 *
 *  - a document name never contains a path separator and never traverses out
 *    of the directory it is written to
 *  - a staged import always lives below the staging root of the app
 *  - a staged import gets a unique name, so two imports can never share a
 *    path
 */
object SafImportNames {

    /** The directory the picked imports are staged in. */
    const val STAGING_FOLDER = "imports"

    /** The name used when a document has no usable name. */
    const val DEFAULT_NAME = "imported_project"

    /** The longest file name a staged document may have. */
    const val MAX_NAME_LENGTH = 100

    /** Every character a file name may not contain. */
    private val UNSAFE_NAME_CHARACTERS = Regex("[^A-Za-z0-9._-]")

    /** A run of two or more dots, the start of a path traversal. */
    private val DOT_DOT = Regex("\\.{2,}")

    /** A name that only consists of dots. */
    private val ONLY_DOTS = Regex("^\\.+$")

    /** The mime types a ZIP archive is reported with by the document providers. */
    private val ZIP_MIME_TYPES = setOf(
        "application/zip",
        "application/x-zip",
        "application/x-zip-compressed",
        "multipart/x-zip",
    )

    /**
     * Makes [name] safe to use as a file name.
     *
     * The name is trimmed, every character an Android file system does not
     * accept is replaced by an underscore and a run of dots is broken up, so
     * the result can neither contain a path separator nor point at another
     * directory. A name that is empty afterwards falls back to
     * [DEFAULT_NAME].
     */
    fun sanitizeName(name: String?): String {
        val trimmed = name?.trim().orEmpty()
        val cleaned = trimmed
            .replace(UNSAFE_NAME_CHARACTERS, "_")
            .replace(DOT_DOT, "_")
        if (cleaned.isEmpty() || ONLY_DOTS.matches(cleaned)) {
            return DEFAULT_NAME
        }
        val shortened = if (cleaned.length > MAX_NAME_LENGTH) {
            cleaned.substring(0, MAX_NAME_LENGTH)
        } else {
            cleaned
        }
        return shortened.trimEnd('.')
    }

    /**
     * The file name a document is stored under.
     *
     * The display name of the document wins when it carries an extension. A
     * document without an extension gets the [extension] its mime type maps
     * to, so a document without a name is still stored with a usable name.
     */
    fun fileName(displayName: String?, extension: String?): String {
        val base = sanitizeName(displayName)
        if (base.contains('.')) {
            return base
        }
        val suffix = extension
            ?.trim()
            ?.trimStart('.')
            ?.replace(UNSAFE_NAME_CHARACTERS, "")
            ?.lowercase()
        return if (suffix.isNullOrEmpty()) base else "$base.$suffix"
    }

    /**
     * Whether the picked document is a ZIP archive.
     *
     * The mime type hint of the picker is only advisory: the provider decides
     * what it reports. A document is accepted when the provider reports a zip
     * mime type or when its name ends in `.zip`.
     */
    fun isZipDocument(mimeType: String?, displayName: String?): Boolean {
        val mime = mimeType?.trim()?.lowercase()
        if (mime != null && mime in ZIP_MIME_TYPES) {
            return true
        }
        val name = displayName?.trim()?.lowercase()
        return name != null && name.endsWith(".zip")
    }

    /** The directory the picked imports are staged in below [root]. */
    fun stagingRoot(root: File): File = File(root, STAGING_FOLDER)

    /** The directory a single staged import lives in below [root]. */
    fun stagingDirectory(root: File, id: String): File = File(stagingRoot(root), id)

    /** The directory a picked folder is copied to. */
    fun stagedFolderPath(root: File, id: String, displayName: String?): File =
        File(stagingDirectory(root, id), sanitizeName(displayName))

    /** The file a picked archive is copied to. */
    fun stagedArchivePath(root: File, id: String): File =
        File(stagingRoot(root), "$id.zip")

    /**
     * A unique name for a staged import.
     *
     * The name is a random UUID and not a timestamp: two imports that start
     * in the same millisecond must not share a staging path.
     */
    fun newStagingId(): String = UUID.randomUUID().toString()
}
