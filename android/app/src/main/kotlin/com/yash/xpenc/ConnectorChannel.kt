package com.yash.xpenc

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

private const val CHANNEL = "xpenc/connector"
private const val CHANGES = "xpenc/connector/changes"
private const val CONNECTOR_PACKAGE = "com.yash.xpenc.conectr"

// The Connector app's XpencProvider. (The authority's name predates the
// backup hand-off.)
private const val AUTHORITY = "com.yash.xpenc.conectr.friends"

/**
 * `xpenc/connector`: what the Connector app shares with XPENC on the phone,
 * through its `XpencProvider` — which answers XPENC alone, checked by
 * package name and signing certificate on its side:
 *
 * - `load`: the friends list, so a person can be linked to a friend.
 * - `inbox` / `readPending` / `confirmImport`: a backup Connector pulled from
 *   another device, taken in without Import from file, and Connector told.
 * - `shared` / `sharedOp` / `sharedSync`: entries shared with Connector
 *   friends — what Connector last saw, queueing an add / edit / delete /
 *   answer, and asking it to sync now. `xpenc/connector/changes` fires when
 *   any of it (or the friends list) changes, while XPENC listens.
 * - `publishDues`: XPENC's upcoming dues (or null: stop sharing them), kept
 *   by Connector for PLANR's reminders — `core/connector/dues/dues_feed.dart`.
 * - `publishAiSnapshot`, `aiRequests`, `aiAnswer`, `aiSync`: "Share with AI
 *   through CONECTR" — the snapshot AI apps may read, and their suggestions
 *   back — `core/connector/ai/`.
 * - `prices`, `priceSearch`: prices of funds and coins, which Connector looks
 *   up on the internet — `core/connector/prices/live_prices.dart`.
 * - `open`: opens Connector.
 *
 * App to app on the device — XPENC still has no INTERNET permission. Dart
 * side: `lib/core/connector/friends/connector_friends_source.dart` and
 * `lib/core/connector/inbox/connector_inbox.dart`.
 */
class ConnectorChannel(private val context: Context) {
    companion object AiLaunch {
        private const val EXTRA_ACCEPT = "com.yash.xpenc.conectr.extra.AI_ACCEPT"
        private const val EXTRA_TOKEN = "com.yash.xpenc.conectr.extra.AI_TOKEN"
        private const val EXTRA_OPEN = "com.yash.xpenc.conectr.extra.AI_OPEN"

        /**
         * Connector opened XPENC from an AI suggestion's notification: the
         * suggestion to accept (with its token), or just the list. Dart takes
         * it with `aiLaunch` on launch and resume.
         */
        @Volatile
        private var pendingAiLaunch: Map<String, Any?>? = null

        fun takeAiLaunch(intent: android.content.Intent?) {
            intent ?: return
            val accept = intent.getStringExtra(EXTRA_ACCEPT)
            val token = intent.getStringExtra(EXTRA_TOKEN)
            val open = intent.getBooleanExtra(EXTRA_OPEN, false)
            if (accept == null && !open) return
            pendingAiLaunch = mapOf("accept" to accept, "token" to token)
            intent.removeExtra(EXTRA_ACCEPT)
            intent.removeExtra(EXTRA_TOKEN)
            intent.removeExtra(EXTRA_OPEN)
        }
    }

    private val main = Handler(Looper.getMainLooper())

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "load" -> result.success(loadFriends())
                "open" -> result.success(open())
                "shared" -> result.success(shared())
                "sharedOp" -> result.success(
                    callOk("sharedOp", call.arguments as? String),
                )
                "sharedSync" -> result.success(callOk("sharedSync"))
                "publishDues" -> result.success(callOk("dues", call.arguments as? String))
                "inbox" -> result.success(inbox())
                "publishAiSnapshot" -> result.success(callOk("aiSnapshot", call.arguments as? String))
                "aiRequests" -> result.success(aiRequests())
                "aiAnswer" -> result.success(
                    aiAnswer(
                        call.argument<String>("id"),
                        call.argument<String>("status"),
                        call.argument<String>("result"),
                    ),
                )
                "aiSync" -> result.success(callOk("aiSync"))
                "aiLaunch" -> result.success(pendingAiLaunch.also { pendingAiLaunch = null })
                "aiConfirmAccept" -> result.success(
                    aiConfirmAccept(call.argument<String>("id"), call.argument<String>("token")),
                )
                "prices", "priceSearch" -> prices(call.method, call.arguments as? String, result)
                "readPending" -> readPending(result)
                "confirmImport" -> result.success(
                    confirmImport(
                        call.argument<String>("sha"),
                        call.argument<Number>("at")?.toLong() ?: 0L,
                    ),
                )
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, CHANGES).setStreamHandler(object : EventChannel.StreamHandler {
            private var observer: ContentObserver? = null

            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                if (!installed() || !providerIsConnector()) return
                val watcher = object : ContentObserver(main) {
                    override fun onChange(selfChange: Boolean) {
                        events.success(null)
                    }
                }
                try {
                    context.contentResolver.registerContentObserver(
                        Uri.parse("content://$AUTHORITY"),
                        true,
                        watcher,
                    )
                    observer = watcher
                } catch (e: SecurityException) {
                    // Nothing to watch; XPENC still reads on resume.
                }
            }

            override fun onCancel(arguments: Any?) {
                observer?.let { context.contentResolver.unregisterContentObserver(it) }
                observer = null
            }
        })
    }

    /** Connector's shared entries and its queue; `installed: false` without it. */
    private fun shared(): Map<String, Any?> {
        if (!installed()) return mapOf("installed" to false)
        if (!providerIsConnector()) return mapOf("installed" to true, "outdated" to true)
        val reply = try {
            call("shared")
        } catch (e: SecurityException) {
            return mapOf("installed" to true, "refused" to true)
        } catch (e: RuntimeException) {
            return mapOf("installed" to true, "outdated" to true)
        }
        // A Connector from before shared entries answers null.
        if (reply == null) return mapOf("installed" to true, "outdated" to true)
        return mapOf(
            "installed" to true,
            "json" to reply.getString("json"),
            "outbox" to reply.getString("outbox"),
        )
    }

    private fun callOk(method: String, arg: String? = null): Boolean {
        if (!installed() || !providerIsConnector()) return false
        return try {
            call(method, arg)?.getBoolean("ok") ?: false
        } catch (e: RuntimeException) {
            false
        }
    }

    /** The AI apps' suggestions Connector holds for XPENC (`requests.json`). */
    private fun aiRequests(): String? {
        if (!installed() || !providerIsConnector()) return null
        return try {
            call("aiRequests")?.getString("json")
        } catch (e: RuntimeException) {
            null
        }
    }

    /** Connector's one-time token for an Accept tapped on its notification. */
    private fun aiConfirmAccept(id: String?, token: String?): Boolean {
        if (id == null || token == null) return false
        if (!installed() || !providerIsConnector()) return false
        return try {
            call("aiConfirmAccept", id, Bundle().apply { putString("token", token) })
                ?.getBoolean("ok") ?: false
        } catch (e: RuntimeException) {
            false
        }
    }

    /** Hands Connector what the user did with suggestion [id]. */
    private fun aiAnswer(id: String?, status: String?, result: String?): Boolean {
        if (id == null || status == null) return false
        if (!installed() || !providerIsConnector()) return false
        return try {
            val extras = Bundle().apply {
                putString("status", status)
                if (result != null) putString("result", result)
            }
            call("aiAnswer", id, extras)?.getBoolean("ok") ?: false
        } catch (e: RuntimeException) {
            false
        }
    }

    private fun installed(): Boolean = try {
        context.packageManager.getPackageInfo(CONNECTOR_PACKAGE, 0)
        true
    } catch (e: PackageManager.NameNotFoundException) {
        false
    }

    /** Connector's provider, when it's Connector's — never an impostor's. */
    private fun providerIsConnector(): Boolean {
        @Suppress("DEPRECATION")
        val provider = context.packageManager.resolveContentProvider(AUTHORITY, 0)
        return provider != null && provider.packageName == CONNECTOR_PACKAGE
    }

    private fun call(method: String, arg: String? = null, extras: Bundle? = null): Bundle? =
        context.contentResolver.call(Uri.parse("content://$AUTHORITY"), method, arg, extras)

    private fun loadFriends(): Map<String, Any?> {
        if (!installed()) return mapOf("installed" to false)
        // A Connector from before friends were shared — or something else
        // answering to the name, which isn't asked.
        if (!providerIsConnector()) return mapOf("installed" to true, "outdated" to true)
        val reply = try {
            call("friends")
        } catch (e: SecurityException) {
            return mapOf("installed" to true, "refused" to true)
        } catch (e: IllegalArgumentException) {
            return mapOf("installed" to true, "outdated" to true)
        }
        return mapOf("installed" to true, "json" to reply?.getString("json"))
    }

    /** Connector's inbox JSON; null when there's no Connector that shares one. */
    private fun inbox(): String? {
        if (!installed() || !providerIsConnector()) return null
        return try {
            call("pendingBackup")?.getString("json")
        } catch (e: RuntimeException) {
            null
        }
    }

    /**
     * Connector goes to the internet for this, so it's asked off the main
     * thread. Null without a Connector that knows prices.
     */
    private fun prices(method: String, request: String?, result: MethodChannel.Result) {
        if (!installed() || !providerIsConnector()) return result.success(null)
        Thread {
            val json = try {
                call(method, request)?.getString("json")
            } catch (e: RuntimeException) {
                null
            }
            main.post { result.success(json) }
        }.start()
    }

    /** The waiting backup's bytes — read off the main thread. */
    private fun readPending(result: MethodChannel.Result) {
        if (!installed() || !providerIsConnector()) {
            result.error("unavailable", "Connector isn't installed.", null)
            return
        }
        Thread {
            try {
                val bytes = context.contentResolver
                    .openInputStream(Uri.parse("content://$AUTHORITY/pending-backup"))
                    ?.use { it.readBytes() }
                main.post {
                    if (bytes == null) {
                        result.error("missing", "No backup is waiting.", null)
                    } else {
                        result.success(bytes)
                    }
                }
            } catch (e: Exception) {
                main.post { result.error("unreadable", e.message, null) }
            }
        }.start()
    }

    private fun confirmImport(sha: String?, at: Long): Boolean {
        if (sha == null || at <= 0L || !installed() || !providerIsConnector()) return false
        return try {
            call("confirmImport", sha, Bundle().apply { putLong("at", at) })
                ?.getBoolean("ok") ?: false
        } catch (e: RuntimeException) {
            false
        }
    }

    /** Opens Connector — to sign in, add friends, or refresh what it shares. */
    private fun open(): Boolean {
        val launch = context.packageManager.getLaunchIntentForPackage(CONNECTOR_PACKAGE)
            ?: return false
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(launch)
        return true
    }
}
