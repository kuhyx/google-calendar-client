package com.kuhy.google_calendar_client

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.PersistableBundle
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/**
 * Brings what [KeepEventsProvider] took to Google as soon as there is a network. Android starts it
 * and lets the app use the network meanwhile, also when it is shut or behind other apps. The
 * screens do the work if there are any; without them `keepJob` of `lib/main.dart` does, with no
 * screen. Both write the same files, so they never run side by side: when the screens come or go,
 * the run ends and Android starts another one. A run that has to be repeated can wait for half an
 * hour, as Android starts such jobs in groups. All of it is on the main thread.
 */
class KeepJob : JobService() {
    private var engine: FlutterEngine? = null
    private var params: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        running?.end()
        running = this
        this.params = params
        val done = { went: Map<*, *>? -> if (this.params === params) finish(went) }
        if (!MainActivity.bringKept(done)) bringKept(done)
        return true
    }

    /**
     * Android wants it to end, for example because the network went: again later. When [schedule]
     * replaced a run, Android starts the new one here first and only then stops the old one, which
     * [onStartJob] ended already: that must not end the new one.
     */
    override fun onStopJob(params: JobParameters): Boolean {
        if (params.extras.getString(RUN) != this.params?.extras?.getString(RUN)) return false
        end()
        return true
    }

    private fun bringKept(done: (Map<*, *>?) -> Unit) {
        val engine = FlutterEngine(this).also { this.engine = it }
        PhoneAccounts(this).listen(engine.dartExecutor.binaryMessenger)
        MethodChannel(engine.dartExecutor.binaryMessenger, "google_calendar_client/kept")
            .setMethodCallHandler { call, result ->
                if (call.method == "done") {
                    result.success(null)
                    done(call.arguments as Map<*, *>)
                } else {
                    KeepEventsProvider.answer(this, call, result)
                }
            }
        val bundle = FlutterInjector.instance().flutterLoader().findAppBundlePath()
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(bundle, "keepJob"))
    }

    private fun finish(went: Map<*, *>?) {
        if (went != null) {
            state(this).edit()
                .putLong("at", System.currentTimeMillis())
                .putBoolean("signedIn", went["signedIn"] == true)
                .putInt("left", went["left"] as Int)
                .putInt("notices", went["notices"] as Int)
                .apply()
        }
        finish(again = went?.get("again") == true)
    }

    private fun finish(again: Boolean) {
        val params = params
        end()
        if (params != null) jobFinished(params, again)
    }

    private fun end() {
        engine?.destroy()
        engine = null
        params = null
        if (running === this) running = null
    }

    companion object {
        private const val ID = 1

        /** The extra that tells one run from the next: all have the same [ID]. */
        private const val RUN = "run"

        @Volatile
        private var running: KeepJob? = null

        private fun state(context: Context) =
            context.getSharedPreferences("keep_state", Context.MODE_PRIVATE)

        /**
         * Runs it once there is a network; one that waits already is replaced. Android may hold a
         * plain job back for hours to spare the battery, so it is an expedited one, unless the app
         * used up its share of those.
         */
        fun schedule(context: Context) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            val job = JobInfo.Builder(ID, ComponentName(context, KeepJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setExtras(PersistableBundle().apply { putString(RUN, UUID.randomUUID().toString()) })
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val taken = scheduler.schedule(job.setExpedited(true).build())
                if (taken == JobScheduler.RESULT_SUCCESS) return
                job.setExpedited(false)
            }
            scheduler.schedule(job.build())
        }

        /**
         * Reads Google again for an app that only looks, on any thread. A run that is at it already
         * does that too, and [schedule] would cut it off while it brings events.
         */
        fun read(context: Context) {
            if (running == null) schedule(context)
        }

        /** The screens come or go: what runs ends, and starts again later. */
        fun restart() {
            running?.finish(again = true)
        }

        /** How the last run went, for the app that asks; nothing about the events. */
        fun last(context: Context): Bundle = Bundle().apply {
            val state = state(context)
            putLong("at", state.getLong("at", 0))
            putBoolean("signedIn", state.getBoolean("signedIn", false))
            putInt("left", state.getInt("left", 0))
            putInt("notices", state.getInt("notices", 0))
        }
    }
}
