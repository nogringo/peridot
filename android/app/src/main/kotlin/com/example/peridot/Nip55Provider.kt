package io.github.nogringo.peridot

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.Handler
import android.os.Looper
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/**
 * The NIP-55 Content Resolver: answers what the rules decide. Null leaves the
 * rest to the user, for whom the app then opens [Nip55Activity].
 */
class Nip55Provider : ContentProvider() {
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate() = true

    override fun query(
        uri: Uri,
        projection: Array<String>?,
        selection: String?,
        selectionArgs: Array<String>?,
        sortOrder: String?,
    ): Cursor? {
        val context = context ?: return null
        val type = uri.authority?.substringAfterLast('.')?.lowercase() ?: return null
        // Not supported: without this answer, apps open Peridot for each private zap.
        if (type == "decrypt_zap_event") return row(mapOf("rejected" to "true"))

        val app = callingPackage ?: return null
        if (app == context.packageName) return null
        val certificate = certificateOf(context, app) ?: return null

        // NIP-55 calls them the selectionArgs, but its example sends them as the projection
        val params = projection ?: selectionArgs
        val call = mapOf(
            "package" to app,
            "certificate" to certificate,
            "type" to type,
            "payload" to params?.getOrNull(0),
            "pubkey" to params?.getOrNull(1),
            "currentUser" to params?.getOrNull(2),
        )
        val answer = CompletableFuture<Map<*, *>?>()
        mainHandler.post { SignerEngine.send(context, "query", call, answer::complete) }
        return try {
            answer.get(TIMEOUT_SECONDS, TimeUnit.SECONDS)?.let(::row)
        } catch (_: TimeoutException) {
            null
        }
    }

    private fun row(columns: Map<*, *>): Cursor =
        MatrixCursor(columns.keys.map { "$it" }.toTypedArray(), 1).apply {
            addRow(columns.values)
        }

    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<String>?) = 0
    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<String>?,
    ) = 0

    private companion object {
        const val TIMEOUT_SECONDS = 10L
    }
}
