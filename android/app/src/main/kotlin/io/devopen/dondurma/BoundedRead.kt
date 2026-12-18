package io.devopen.dondurma

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream

/**
 * Reads a picked document to its end, never past [maxBytes].
 *
 * The size a document provider reports (OpenableColumns.SIZE) is not
 * trusted: the Downloads provider reports 0 B for a document written
 * through ACTION_CREATE_DOCUMENT, and a reader that sized its buffer from
 * it read nothing (D-2). Only the bytes actually read count.
 */
object BoundedRead {
    class TooLargeException(val limit: Long) : IOException("larger than $limit bytes")

    fun readAll(input: InputStream, maxBytes: Long): ByteArray {
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(64 * 1024)
        var total = 0L
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            total += n
            if (total > maxBytes) throw TooLargeException(maxBytes)
            out.write(buffer, 0, n)
        }
        return out.toByteArray()
    }
}
