package dev.masum.rustdroid

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * The tests of the pure helpers of the SAF import.
 *
 * The helpers have no Android dependency, so they run on a plain JVM without
 * an emulator.
 */
class SafImportNamesTest {

    private val root = File(System.getProperty("java.io.tmpdir"), "rustdroid-saf-root")

    @Test
    fun `sanitizeName removes a path traversal`() {
        val sanitized = SafImportNames.sanitizeName("../evil")

        assertFalse("a file name must not contain a separator", sanitized.contains('/'))
        assertFalse("a file name must not contain a separator", sanitized.contains('\\'))
        assertFalse("a file name must not traverse into another directory", sanitized.contains(".."))
        assertTrue("a file name must not be empty", sanitized.isNotEmpty())
    }

    @Test
    fun `sanitizeName removes every path traversal`() {
        listOf("../../etc/passwd", "..", "./..", "a/../../b").forEach { name ->
            val sanitized = SafImportNames.sanitizeName(name)

            assertFalse("$name must not keep a separator", sanitized.contains('/'))
            assertFalse("$name must not keep a separator", sanitized.contains('\\'))
            assertFalse("$name must not keep a traversal", sanitized.contains(".."))
        }
    }

    @Test
    fun `sanitizeName falls back to a safe default`() {
        assertEquals(SafImportNames.DEFAULT_NAME, SafImportNames.sanitizeName("  "))
        assertEquals(SafImportNames.DEFAULT_NAME, SafImportNames.sanitizeName(""))
        assertEquals(SafImportNames.DEFAULT_NAME, SafImportNames.sanitizeName(null))
        assertEquals(SafImportNames.DEFAULT_NAME, SafImportNames.sanitizeName("..."))
        assertEquals(SafImportNames.DEFAULT_NAME, SafImportNames.sanitizeName(".."))
    }

    @Test
    fun `sanitizeName keeps a usable file name`() {
        val sanitized = SafImportNames.sanitizeName("my crate")

        assertEquals("my_crate", sanitized)
        assertFalse(sanitized.contains('/'))
        assertFalse(sanitized.contains(' '))
        assertTrue(sanitized.isNotEmpty())
    }

    @Test
    fun `sanitizeName shortens a very long name`() {
        val sanitized = SafImportNames.sanitizeName("n".repeat(500))

        assertTrue(sanitized.length <= SafImportNames.MAX_NAME_LENGTH)
    }

    @Test
    fun `the staged folder lives inside the staging root`() {
        val staged = SafImportNames.stagedFolderPath(root, "id-1", "my crate")

        assertTrue(
            "$staged must live inside $root",
            staged.canonicalPath.startsWith(root.canonicalPath + File.separator),
        )
        assertEquals(
            File(SafImportNames.stagingRoot(root), "id-1").canonicalPath,
            staged.parentFile?.canonicalPath,
        )
        assertEquals("my_crate", staged.name)
    }

    @Test
    fun `the staged archive lives inside the staging root`() {
        val staged = SafImportNames.stagedArchivePath(root, "id-1")

        assertTrue(
            "$staged must live inside $root",
            staged.canonicalPath.startsWith(root.canonicalPath + File.separator),
        )
        assertEquals("id-1.zip", staged.name)
    }

    @Test
    fun `the staging root is the imports folder`() {
        assertEquals("imports", SafImportNames.stagingRoot(root).name)
        assertEquals(
            SafImportNames.stagingRoot(root).canonicalPath,
            SafImportNames.stagingDirectory(root, "id-1").parentFile?.canonicalPath,
        )
    }

    @Test
    fun `two staged imports never share a path`() {
        val first = SafImportNames.newStagingId()
        val second = SafImportNames.newStagingId()

        assertNotEquals(first, second)
        assertNotEquals(
            SafImportNames.stagedFolderPath(root, first, "crate").canonicalPath,
            SafImportNames.stagedFolderPath(root, second, "crate").canonicalPath,
        )
    }

    @Test
    fun `fileName uses the extension of the mime type`() {
        assertEquals("README.txt", SafImportNames.fileName("README", "txt"))
        assertEquals("archive.zip", SafImportNames.fileName("archive", "zip"))
    }

    @Test
    fun `fileName keeps the name of the document`() {
        assertEquals("archive.zip", SafImportNames.fileName("archive.zip", "zip"))
        assertEquals(SafImportNames.DEFAULT_NAME, SafImportNames.fileName(null, null))
        assertEquals(
            "imported_project.bin",
            SafImportNames.fileName(null, "bin"),
        )
    }

    @Test
    fun `fileName never escapes the directory it is written to`() {
        val name = SafImportNames.fileName("../../evil", "txt")

        assertFalse(name.contains('/'))
        assertFalse(name.contains(".."))
    }

    @Test
    fun `a zip document is recognised by its mime type`() {
        assertTrue(SafImportNames.isZipDocument("application/zip", "project"))
        assertTrue(SafImportNames.isZipDocument("application/x-zip-compressed", "project"))
    }

    @Test
    fun `a zip document is recognised by its name`() {
        assertTrue(SafImportNames.isZipDocument("application/octet-stream", "project.ZIP"))
        assertTrue(SafImportNames.isZipDocument(null, "project.zip"))
    }

    @Test
    fun `a document that is not a zip is rejected`() {
        assertFalse(SafImportNames.isZipDocument("text/plain", "notes.txt"))
        assertFalse(SafImportNames.isZipDocument("application/octet-stream", "installer"))
        assertFalse(SafImportNames.isZipDocument(null, null))
    }
}
