package io.devopen.dondurma

import java.io.ByteArrayInputStream
import java.io.IOException
import java.io.InputStream
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

/**
 * D-2: a document provider's reported size is advisory. These streams stand
 * in for documents whose provider reports SIZE 0, null, too small or too
 * large — the reader never sees that value, only the bytes.
 */
class BoundedReadTest {
    private val backup = ByteArray(4_594_006) { (it % 251).toByte() }

    /** Hands out at most [chunk] bytes per read, like a provider pipe. */
    private class Trickle(private val bytes: ByteArray, private val chunk: Int, private val failAt: Int = -1) : InputStream() {
        private var pos = 0
        override fun read(): Int = throw UnsupportedOperationException()
        override fun read(b: ByteArray, off: Int, len: Int): Int {
            if (failAt in 0..pos) throw IOException("provider I/O error")
            if (pos >= bytes.size) return -1
            val n = minOf(len, chunk, bytes.size - pos)
            System.arraycopy(bytes, pos, b, off, n)
            pos += n
            return n
        }
    }

    @Test
    fun readsEveryByteWhateverSizeIsReported() {
        // The reader has no size input at all: SIZE 0, null, smaller or
        // larger than the content all lead to the same full read.
        assertArrayEquals(backup, BoundedRead.readAll(ByteArrayInputStream(backup), 64L shl 20))
    }

    @Test
    fun readsShortReadsToTheEnd() {
        assertArrayEquals(backup, BoundedRead.readAll(Trickle(backup, 1000), 64L shl 20))
    }

    @Test
    fun anEmptyDocumentIsEmpty() {
        assertEquals(0, BoundedRead.readAll(ByteArrayInputStream(ByteArray(0)), 10).size)
    }

    @Test
    fun aDocumentOverTheLimitIsRefused() {
        assertThrows(BoundedRead.TooLargeException::class.java) {
            BoundedRead.readAll(Trickle(backup, 8192), backup.size - 1L)
        }
    }

    @Test
    fun aDocumentExactlyAtTheLimitIsRead() {
        assertEquals(backup.size, BoundedRead.readAll(ByteArrayInputStream(backup), backup.size.toLong()).size)
    }

    @Test
    fun aMidStreamFailureIsAnErrorNotATruncatedDocument() {
        assertThrows(IOException::class.java) {
            BoundedRead.readAll(Trickle(backup, 8192, failAt = 100_000), 64L shl 20)
        }
    }
}
