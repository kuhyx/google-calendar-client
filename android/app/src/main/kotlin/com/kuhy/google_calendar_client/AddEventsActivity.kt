package com.kuhy.google_calendar_client

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.provider.CalendarContract
import android.provider.CalendarContract.Events
import org.json.JSONArray
import org.json.JSONObject

/**
 * Takes events from other apps and gives them to [MainActivity]. Android would open that one a
 * second time inside the other app, and two of them would write over each other's files; from
 * here the one that is already open is asked for.
 */
class AddEventsActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val events = if (intent.action == ADD_EVENTS) intent.getStringExtra(EVENTS) else event().toString()
        startActivity(
            Intent(this, MainActivity::class.java)
                .putExtra(EVENTS, events)
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                ),
        )
        finish()
    }

    /** What Android's own "new event" intent says, in the words of `lib/core/handed.dart`. */
    private fun event(): JSONArray {
        val event = JSONObject()
            .putOpt("title", intent.getStringExtra(Events.TITLE))
            .putOpt("location", intent.getStringExtra(Events.EVENT_LOCATION))
            .putOpt("description", intent.getStringExtra(Events.DESCRIPTION))
            .putOpt("rule", intent.getStringExtra(Events.RRULE))
            .put("allDay", intent.getBooleanExtra(CalendarContract.EXTRA_EVENT_ALL_DAY, false))
        for ((name, extra) in listOf(
            "start" to CalendarContract.EXTRA_EVENT_BEGIN_TIME,
            "end" to CalendarContract.EXTRA_EVENT_END_TIME,
        )) {
            if (intent.hasExtra(extra)) event.put(name, intent.getLongExtra(extra, 0))
        }
        return JSONArray().put(event)
    }

    companion object {
        /** Adds all events of the extra [EVENTS] at once; Android itself only knows one. */
        const val ADD_EVENTS = "com.kuhy.google_calendar_client.ADD_EVENTS"

        /** A JSON list of events, see `lib/core/handed.dart`. */
        const val EVENTS = "events"
    }
}
