package com.kuhy.google_calendar_client

import android.accounts.Account
import android.accounts.AccountManager
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

/**
 * Signs in with the Google accounts of the phone, for `lib/app/phone_accounts.dart`: no browser is
 * needed. Google knows the app by its name and its signing key, which have to be registered there.
 * [screen] shows what the user is asked; without one only an account that let the app in before
 * gives tokens. All of it is on the main thread.
 */
class PhoneAccounts(private val context: Context, private val screen: Activity? = null) {
    private val manager = AccountManager.get(context)

    /** The pick that waits for the user. */
    private var asked: Asked? = null

    private class Asked(val scopes: String, val result: MethodChannel.Result) {
        var email: String? = null
    }

    /** Answers the calls that come through [messenger]. */
    fun listen(messenger: BinaryMessenger) =
        MethodChannel(messenger, "google_calendar_client/accounts").setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> pick(call, result)
                "token" -> token(call, result)
                else -> result.notImplemented()
            }
        }

    private fun pick(call: MethodCall, result: MethodChannel.Result) {
        val screen = screen ?: return result.success(null)
        // The user gave up the one before.
        finish(null)
        asked = Asked(call.argument<String>("scopes")!!, result)
        val hint = call.argument<String>("hint")?.let { Account(it, GOOGLE) }
        val chooser = AccountManager.newChooseAccountIntent(hint, null, arrayOf(GOOGLE), null, null, null, null)
        screen.startActivityForResult(chooser, CHOSEN)
    }

    /** What the user did on a page that [pick] opened. Returns whether it was one of those. */
    fun answered(request: Int, data: Intent?): Boolean {
        if (request != CHOSEN && request != ALLOWED) return false
        // Android ended the app meanwhile: nobody waits any more.
        val asked = asked ?: return true
        if (request == CHOSEN) asked.email = data?.getStringExtra(AccountManager.KEY_ACCOUNT_NAME)
        val email = asked.email
        if (email == null) finish(null) else enter(asked, email, ask = request == CHOSEN)
        return true
    }

    /** Sees whether [email] lets the app in; if not, Google's page asks the user, but only once. */
    private fun enter(asked: Asked, email: String, ask: Boolean) = get(email, asked.scopes) { token, page, _ ->
        if (this.asked !== asked) return@get
        if (token == null && page != null && ask) {
            // In a task of its own it would seem to end at once.
            page.flags = page.flags and Intent.FLAG_ACTIVITY_NEW_TASK.inv()
            screen!!.startActivityForResult(page, ALLOWED)
        } else {
            finish(if (token == null) null else email)
        }
    }

    private fun finish(email: String?) {
        asked?.result?.success(email)
        asked = null
    }

    private fun token(call: MethodCall, result: MethodChannel.Result) {
        val email = call.argument<String>("email")!!
        val scopes = call.argument<String>("scopes")!!
        val done = { token: String?, _: Intent?, code: String ->
            if (token == null) result.error(code, null, null) else result.success(token)
        }
        if (call.argument<Boolean>("fresh") != true) return get(email, scopes, done)
        get(email, scopes) { old, page, code ->
            if (old == null) return@get done(null, page, code)
            manager.invalidateAuthToken(GOOGLE, old)
            get(email, scopes, done)
        }
    }

    /** Gives [done] a token, or the page where the user has to let the app in, or neither; and why. */
    private fun get(email: String, scopes: String, done: (String?, Intent?, String) -> Unit) {
        manager.getAuthToken(Account(email, GOOGLE), "oauth2:$scopes", null, false, { future ->
            var token: String? = null
            var page: Intent? = null
            var code = "refused"
            try {
                val answer = future.result
                token = answer.getString(AccountManager.KEY_AUTHTOKEN)
                @Suppress("DEPRECATION")
                page = answer.getParcelable(AccountManager.KEY_INTENT)
            } catch (e: IOException) {
                code = "network"
            } catch (e: Exception) {
                // A refusal of Google, or an account that left the phone.
                Log.w("PhoneAccounts", "No way in to the account", e)
            }
            done(token, page, code)
        }, null)
    }

    private companion object {
        const val GOOGLE = "com.google"
        const val CHOSEN = 4101
        const val ALLOWED = 4102
    }
}
