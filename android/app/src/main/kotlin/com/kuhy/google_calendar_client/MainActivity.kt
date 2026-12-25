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

    override fun onCreate(savedInstanceState: Bundle?) {
        // An app that comes back, or is opened from the list of recent ones, gets its old
        // intent again: those events were already shown.
        val again = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!again) handed = intent.getStringExtra(AddEventsActivity.EVENTS)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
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
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handed = intent.getStringExtra(AddEventsActivity.EVENTS) ?: return
        channel?.invokeMethod("arrived", null)
    }
}
