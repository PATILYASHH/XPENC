package com.yash.xpenc

import android.content.ContentUris
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

private const val CHANNEL = "xpenc/backup_files"

/**
 * Tidies the backup folder (GitHub #239).
 *
 * `media_store_plus` saves a backup by inserting a MediaStore row with
 * `IS_PENDING = 1` — which Android puts on disk as an empty
 * `.pending-<expiry>-<name>.json` — then copying the data in and clearing the
 * flag. When the copy throws, the plugin only logs it, so the empty pending
 * file stays (until Android's own week-long expiry). This deletes this app's
 * own pending rows in the backup folder; MediaStore only ever shows an app its
 * own pending items, so nobody else's file can be touched.
 */
class BackupFilesChannel(private val context: Context) {
    private val io = Executors.newSingleThreadExecutor()

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "clearPending" -> {
                    val folder = call.argument<String>("folder")
                    if (folder.isNullOrBlank() || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                        result.success(0)
                        return@setMethodCallHandler
                    }
                    io.execute {
                        val removed = try {
                            clearPending("${android.os.Environment.DIRECTORY_DOWNLOADS}/$folder/")
                        } catch (e: Exception) {
                            Log.w("BackupFiles", "clearPending failed", e)
                            0
                        }
                        android.os.Handler(context.mainLooper).post { result.success(removed) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun clearPending(relativePath: String): Int {
        val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val resolver = context.contentResolver
        val projection = arrayOf(MediaStore.MediaColumns._ID)
        val selection =
            "${MediaStore.MediaColumns.IS_PENDING} = 1 AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?"
        val args = arrayOf(relativePath)

        val cursor: Cursor? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            resolver.query(
                collection,
                projection,
                Bundle().apply {
                    putString(android.content.ContentResolver.QUERY_ARG_SQL_SELECTION, selection)
                    putStringArray(android.content.ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, args)
                    putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE)
                },
                null,
            )
        } else {
            @Suppress("DEPRECATION")
            resolver.query(MediaStore.setIncludePending(collection), projection, selection, args, null)
        }

        val ids = mutableListOf<Long>()
        cursor?.use { while (it.moveToNext()) ids.add(it.getLong(0)) }
        var removed = 0
        for (id in ids) {
            val uri: Uri = ContentUris.withAppendedId(collection, id)
            removed += try {
                resolver.delete(uri, null, null)
            } catch (e: Exception) {
                Log.w("BackupFiles", "could not delete pending $uri", e)
                0
            }
        }
        return removed
    }
}
