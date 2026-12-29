package com.kuhy.google_calendar_client

import android.app.Activity
import android.app.Instrumentation
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock

/**
 * Several events kept in a row, as an app does that keeps many: each call replaces the [KeepJob]
 * that runs, and the last one still has to come to its end. On a virtual phone without an account
 * (`tool/check_keep_job.sh`), so it never reaches Google.
 */
class KeepJobCheck : Instrumentation() {
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        start()
    }

    override fun onStart() {
        val hung = (1..ROUNDS).filterNot { ends(pause = it * 60L) }
        val text = if (hung.isEmpty()) "OK" else "HUNG in rounds $hung of $ROUNDS"
        finish(
            if (hung.isEmpty()) Activity.RESULT_OK else Activity.RESULT_CANCELED,
            Bundle().apply { putString("keepJob", text) },
        )
    }

    /** Whether the last run ends when three more calls come [pause] ms after the first. */
    private fun ends(pause: Long): Boolean {
        call("keep")
        SystemClock.sleep(pause)
        repeat(3) {
            call("keep")
            SystemClock.sleep(5)
        }
        val last = System.currentTimeMillis()
        val limit = SystemClock.elapsedRealtime() + LIMIT_MS
        while (SystemClock.elapsedRealtime() < limit) {
            if (call("state").getLong("at") >= last) return true
            SystemClock.sleep(100)
        }
        return false
    }

    private fun call(method: String): Bundle {
        val events = Bundle().apply { putString(AddEventsActivity.EVENTS, "[]") }
        val inbox = Uri.parse("content://${targetContext.packageName}.keep")
        return checkNotNull(targetContext.contentResolver.call(inbox, method, null, events))
    }

    private companion object {
        const val ROUNDS = 10
        const val LIMIT_MS = 15_000L
    }
}
