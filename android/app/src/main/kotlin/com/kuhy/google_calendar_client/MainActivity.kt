package com.kuhy.google_calendar_client

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /** Events of another app, as JSON, until the screens take them. */
    private var handed: String? = null
    private var channel: MethodChannel? = null
    private var ownKept: MethodChannel? = null
    private var accounts: PhoneAccounts? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // An app that comes back, or is opened from the list of recent ones, gets its old
        // intent again: those events were already shown.
        val again = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!again) handed = intent.getStringExtra(AddEventsActivity.EVENTS)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // Before the screens read the files that it writes too.
        KeepJob.restart()
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "google_calendar_client/handed")
            .apply {
                setMethodCallHandler { call, result ->
                    if (call.method == "take") {
                        result.success(handed)
                        handed = null
                    } else {
                        result.notImplemented()
                    }
                }
            }
        ownKept = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "google_calendar_client/kept")
            .apply {
                setMethodCallHandler { call, result ->
                    if (call.method == "take") {
                        result.success(KeepEventsProvider.take(this@MainActivity))
                    } else {
                        result.notImplemented()
                    }
                }
            }
        kept = ownKept
        accounts = PhoneAccounts(this, this).apply { listen(flutterEngine.dartExecutor.binaryMessenger) }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (accounts?.answered(requestCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // Opened again right after it was closed, the new one starts before the old one ends.
        if (kept === ownKept) {
            kept = null
            KeepJob.restart()
        }
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handed = intent.getStringExtra(AddEventsActivity.EVENTS) ?: return
        channel?.invokeMethod("arrived", null)
    }

    companion object {
        /** The way to the screens, while there are any. */
        private var kept: MethodChannel? = null

        /**
         * Has the screens bring what [KeepEventsProvider] took to Google. Returns whether there are
         * any; [done] gets how it went, or null while they are not ready: then they do it later.
         */
        fun bringKept(done: (Map<*, *>?) -> Unit): Boolean {
            val kept = kept ?: return false
            kept.invokeMethod(
                "arrived",
                null,
                object : MethodChannel.Result {
                    override fun success(result: Any?) = done(result as Map<*, *>)

                    override fun error(code: String, message: String?, details: Any?) = done(null)

                    override fun notImplemented() = done(null)
                },
            )
            return true
        }
    }
}
