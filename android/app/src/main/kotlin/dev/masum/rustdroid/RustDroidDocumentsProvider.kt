package dev.masum.rustdroid

import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.DocumentsProvider
import java.io.File
import java.io.FileNotFoundException

/**
 * Exposes the app-private Projects directory to the Android Files app and to
 * other apps through the Storage Access Framework.
 *
 * The directory is the one the IDE uses: `getDir("flutter")/RustDroid/Projects`
 * (the application documents directory of `path_provider`). Every document id
 * is a path relative to it and it is resolved against the canonical root, so
 * a crafted id can never reach outside of it.
 */
class RustDroidDocumentsProvider : DocumentsProvider() {

    companion object {
        /** The authority of the provider (declared in the manifest). */
        const val AUTHORITY = "dev.masum.rustdroid.documents"

        private const val ROOT_ID = "projects"
        private const val ROOT_DOC_ID = "root"
        private const val MIME_DIR = DocumentsContract.Document.MIME_TYPE_DIR

        private val DEFAULT_ROOT_PROJECTION = arrayOf(
            DocumentsContract.Root.COLUMN_ROOT_ID,
            DocumentsContract.Root.COLUMN_MIME_TYPES,
            DocumentsContract.Root.COLUMN_FLAGS,
            DocumentsContract.Root.COLUMN_TITLE,
            DocumentsContract.Root.COLUMN_SUMMARY,
        )
        private val DEFAULT_DOCUMENT_PROJECTION = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
            DocumentsContract.Document.COLUMN_FLAGS,
        )
    }

    private lateinit var projectsRoot: File

    override fun onCreate(): Boolean {
        val context = context ?: return false
        projectsRoot = File(
            context.getDir("flutter", Context.MODE_PRIVATE),
            "RustDroid/Projects",
        )
        projectsRoot.mkdirs()
        return true
    }

    /** The file of a document id, confined to the projects root. */
    private fun fileForDocId(docId: String): File {
        val root = projectsRoot.canonicalFile
        val target = if (docId == ROOT_DOC_ID || docId == ROOT_ID) {
            root
        } else {
            File(root, docId).canonicalFile
        }
        if (target != root && !target.path.startsWith(root.path + File.separator)) {
            throw FileNotFoundException("The document is not inside the projects directory.")
        }
        return target
    }

    /** The document id of a file below the root. */
    private fun docIdForFile(file: File): String {
        val root = projectsRoot.canonicalFile
        val canonical = file.canonicalFile
        if (canonical == root) return ROOT_DOC_ID
        return canonical.path.removePrefix(root.path + File.separator)
    }

    override fun queryRoots(projection: Array<String>?): Cursor {
        val columns = projection ?: DEFAULT_ROOT_PROJECTION
        val cursor = MatrixCursor(columns)
        val row = cursor.newRow()
        for (column in columns) {
            when (column) {
                DocumentsContract.Root.COLUMN_ROOT_ID -> row.add(ROOT_ID)
                DocumentsContract.Root.COLUMN_TITLE -> row.add("RustDroid Projects")
                DocumentsContract.Root.COLUMN_SUMMARY ->
                    row.add(projectsRoot.path)
                DocumentsContract.Root.COLUMN_MIME_TYPES -> row.add("$MIME_DIR\n*/*")
                DocumentsContract.Root.COLUMN_FLAGS ->
                    row.add(
                        DocumentsContract.Root.FLAG_LOCAL_ONLY or
                            DocumentsContract.Root.FLAG_SUPPORTS_CREATE
                    )
                else -> row.add(null)
            }
        }
        return cursor
    }

    override fun queryDocument(documentId: String, projection: Array<String>?): Cursor {
        val cursor = MatrixCursor(projection ?: DEFAULT_DOCUMENT_PROJECTION)
        addDocumentRow(cursor, fileForDocId(documentId))
        return cursor
    }

    override fun queryChildDocuments(
        parentDocumentId: String,
        projection: Array<String>?,
        sortOrder: String?,
    ): Cursor {
        val cursor = MatrixCursor(projection ?: DEFAULT_DOCUMENT_PROJECTION)
        val parent = fileForDocId(parentDocumentId)
        if (!parent.isDirectory) {
            throw FileNotFoundException("The document is not a directory.")
        }
        val children = parent.listFiles() ?: emptyArray()
        for (child in children.sortedBy { it.name.lowercase() }) {
            addDocumentRow(cursor, child)
        }
        return cursor
    }

    private fun addDocumentRow(cursor: MatrixCursor, file: File) {
        val columns = cursor.columnNames
        val row = cursor.newRow()
        for (column in columns) {
            when (column) {
                DocumentsContract.Document.COLUMN_DOCUMENT_ID ->
                    row.add(docIdForFile(file))
                DocumentsContract.Document.COLUMN_DISPLAY_NAME ->
                    row.add(file.name)
                DocumentsContract.Document.COLUMN_MIME_TYPE ->
                    row.add(if (file.isDirectory) MIME_DIR else mimeTypeOf(file))
                DocumentsContract.Document.COLUMN_SIZE ->
                    row.add(if (file.isDirectory) null else file.length())
                DocumentsContract.Document.COLUMN_LAST_MODIFIED ->
                    row.add(file.lastModified())
                DocumentsContract.Document.COLUMN_FLAGS -> row.add(
                    if (file.isDirectory) {
                        DocumentsContract.Document.FLAG_DIR_SUPPORTS_CREATE
                    } else {
                        DocumentsContract.Document.FLAG_SUPPORTS_WRITE or
                            DocumentsContract.Document.FLAG_SUPPORTS_DELETE
                    }
                )
                else -> row.add(null)
            }
        }
    }

    override fun openDocument(
        documentId: String,
        mode: String,
        signal: CancellationSignal?,
    ): ParcelFileDescriptor {
        val file = fileForDocId(documentId)
        if (file.isDirectory) {
            throw FileNotFoundException("A directory cannot be opened as a file.")
        }
        val accessMode = ParcelFileDescriptor.parseMode(mode)
        return ParcelFileDescriptor.open(file, accessMode)
    }

    override fun isChildDocument(parentDocumentId: String, documentId: String): Boolean {
        return try {
            val parent = fileForDocId(parentDocumentId)
            val child = fileForDocId(documentId)
            child.path.startsWith(parent.path + File.separator)
        } catch (_: FileNotFoundException) {
            false
        }
    }

    override fun createDocument(
        parentDocumentId: String,
        mimeType: String,
        displayName: String,
    ): String {
        val parent = fileForDocId(parentDocumentId)
        if (!parent.isDirectory) {
            throw FileNotFoundException("The parent is not a directory.")
        }
        // The display name comes from another app: it must not be able to
        // escape the parent directory.
        val name = File(displayName).name
        if (name.isBlank() || name == "." || name == "..") {
            throw FileNotFoundException("Invalid document name.")
        }
        val target = File(parent, name)
        val created = if (mimeType == MIME_DIR) {
            target.mkdirs()
        } else {
            target.createNewFile()
        }
        if (!created && !target.exists()) {
            throw FileNotFoundException("The document could not be created.")
        }
        return docIdForFile(target)
    }

    override fun deleteDocument(documentId: String) {
        val file = fileForDocId(documentId)
        if (file == projectsRoot.canonicalFile || !file.deleteRecursively() && file.exists()) {
            throw FileNotFoundException("The document could not be deleted.")
        }
    }

    override fun renameDocument(documentId: String, displayName: String): String? {
        val file = fileForDocId(documentId)
        val name = File(displayName).name
        if (name.isBlank() || name == "." || name == "..") {
            throw FileNotFoundException("Invalid document name.")
        }
        val renamed = File(file.parentFile, name)
        if (!file.renameTo(renamed)) {
            throw FileNotFoundException("The document could not be renamed.")
        }
        return docIdForFile(renamed)
    }

    private fun mimeTypeOf(file: File): String {
        return when (file.extension.lowercase()) {
            "rs" -> "text/x-rust"
            "toml" -> "text/x-toml"
            "md" -> "text/markdown"
            "json" -> "application/json"
            "yaml", "yml" -> "text/yaml"
            "txt" -> "text/plain"
            "png" -> "image/png"
            "jpg", "jpeg" -> "image/jpeg"
            "zip" -> "application/zip"
            else -> "application/octet-stream"
        }
    }
}
