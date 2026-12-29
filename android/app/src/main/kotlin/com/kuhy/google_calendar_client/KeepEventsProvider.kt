package com.kuhy.google_calendar_client

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.Process
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import org.json.JSONObject

/**
 * Lets the owner's other apps keep events here without a tap: such an app says which events it has
 * now, all of them each time, and the screens add, change and delete until that is so
 * (`lib/app/kept_inbox.dart`). They wait in the preferences until the screens open or [KeepJob]
 * runs; `state` tells how that went, and `tasks` gives what all of them keep here. `choose` takes
 * the days that the owner chose for one of those tasks in his to-do app. Only apps signed with the
 * same key get in; any other one has to ask through [AddEventsActivity].
 */
class KeepEventsProvider : ContentProvider() {
    override fun onCreate() = true

    /** Takes the JSON list `events` of [extras], see `lib/core/handed.dart`, for the calling app. */
    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        val here = checkNotNull(context)
        val app = callingPackage
        val same = here.packageManager.checkSignatures(Binder.getCallingUid(), Process.myUid())
        if (app == null || same < 0) throw SecurityException("Not signed with the key of this app")
        if (method == "state") {
            return KeepJob.last(here).apply { putInt("waiting", waiting(here).all.size) }
        }
        if (method == "tasks") return tasks(here, fresh = extras?.getBoolean("fresh") == true)
        val days = extras?.getString("days")
        if (method == "choose" && arg != null && days != null) {
            choose(here, arg, JSONObject(days))
            return Bundle().apply { putBoolean("chosen", true) }
        }
        val events = extras?.getString(AddEventsActivity.EVENTS)
        if (method != "keep" || events == null) return null
        waiting(here).edit().putString(app, events).commit()
        KeepJob.schedule(here)
        return Bundle().apply { putBoolean("kept", true) }
    }

    /**
     * What the owner's apps keep here, as `lib/sync/shared_tasks.dart` wrote it last; without
     * `tasks` when it never did. With [fresh], and then too, Google is read again as soon as there
     * is a network: ask again later and compare `readAt`.
     */
    private fun tasks(here: Context, fresh: Boolean): Bundle {
        val text = try {
            File(here.filesDir, "tasks.json").readText()
        } catch (_: IOException) {
            null
        }
        if (fresh || text == null) KeepJob.read(here)
        return Bundle().apply {
            putString("tasks", text)
            putString("chosen", JSONObject(chosen(here).all.mapValues { JSONObject(it.value as String) }).toString())
        }
    }

    /**
     * The [days] (`{"starts": "2027-01-11", "deadline": null}`, null for the app's own day again)
     * for the task [id], as `CalEvent.taskId` says it; a day that is not named stays as it is.
     */
    private fun choose(here: Context, id: String, days: JSONObject) = synchronized(KeepEventsProvider) {
        val all = JSONObject(chosen(here).getString(id, null) ?: "{}")
        days.keys().forEach { all.put(it, days.get(it)) }
        chosen(here).edit().putString(id, all.toString()).commit()
        KeepJob.schedule(here)
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ) = null

    override fun getType(uri: Uri) = null

    override fun insert(uri: Uri, values: ContentValues?) = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ) = 0

    companion object {
        private fun waiting(context: Context) = context.getSharedPreferences("kept", Context.MODE_PRIVATE)

        private fun chosen(context: Context) = context.getSharedPreferences("chosen", Context.MODE_PRIVATE)

        /** What `lib/app/kept_inbox.dart` asks for. */
        fun answer(context: Context, call: MethodCall, result: MethodChannel.Result) {
            when (call.method) {
                "take" -> result.success(take(context))
                "chosen" -> result.success(chosen(context).all)
                "saved" -> {
                    forget(context, call.arguments<Map<String, String>>().orEmpty())
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        /** The days [saved] are on the events; one chosen again since then still waits. */
        private fun forget(context: Context, saved: Map<String, String>) = synchronized(this) {
            val waiting = chosen(context)
            val edit = waiting.edit()
            saved.filter { waiting.getString(it.key, null) == it.value }.keys.forEach(edit::remove)
            edit.commit()
        }

        /** What waits, by the app it is from; it does not wait any more. */
        private fun take(context: Context): Map<String, String> {
            val all = waiting(context)
            val texts = all.all.mapValues { it.value as String }
            all.edit().clear().apply()
            return texts
        }
    }
}
