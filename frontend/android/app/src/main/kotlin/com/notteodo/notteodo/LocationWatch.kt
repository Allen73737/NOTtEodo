package com.notteodo.notteodo

import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Keeps place reminders honest when the phone's location is switched off.
 *
 * Android gives apps no position at all then: since Android 9 that includes cell towers and
 * Wi-Fi names. It also deletes every geofence, and does not bring them back. So this says
 * that reminders are paused, re-arms them once location returns (without the app being
 * opened), and fires the arrival reminders of a place reached in the meantime.
 *
 * Runs on the main thread only.
 */
object LocationWatch {
    const val ACTION_CHECK = "com.notteodo.notteodo.PLACE_LOCATION_CHECK"
    private const val PREFS = "notteodo_location_watch"

    /** Geofences were dropped and need registering again. */
    private const val KEY_DROPPED = "dropped"

    /** Location was off: compare where the person is now with [KEY_INSIDE]. */
    private const val KEY_CATCH_UP = "catch_up"
    private const val KEY_WARNED_DAY = "warned_day"

    /** Places the person was last known to be at. Absent until first known. */
    private const val KEY_INSIDE = "inside"
    private const val CHANNEL = "notteodo_location_off"
    private const val NOTIFICATION_ID = 69990
    private const val STALE_MS = 30 * 60_000L

    private var listening = false
    private var locating = false

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun locationOn(c: Context): Boolean {
        val lm = c.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return true
        return LocationManagerCompat.isLocationEnabled(lm)
    }

    /** Geofences are gone or could not be added; the next check registers them again. */
    fun markDropped(context: Context) = prefs(context).edit().putBoolean(KEY_DROPPED, true).apply()

    /** Looks at the location switch and does whatever it calls for. [done] always runs once. */
    fun check(context: Context, done: () -> Unit = {}) {
        val app = context.applicationContext
        val rules = PlaceTriggers.enabledRules(app)
        if (rules.isEmpty() || !PlaceTriggers.hasForegroundLocation(app) || !PlaceTriggers.hasBackgroundLocation(app)) {
            alarms(app).cancel(checkIntent(app))
            notifications(app).cancel(NOTIFICATION_ID)
            return done()
        }
        scheduleChecks(app)
        listen(app)
        val p = prefs(app)
        if (!locationOn(app)) {
            p.edit().putBoolean(KEY_DROPPED, true).putBoolean(KEY_CATCH_UP, true).apply()
            warn(app, rules)
            return done()
        }
        notifications(app).cancel(NOTIFICATION_ID)
        if (p.getBoolean(KEY_DROPPED, false)) {
            p.edit().putBoolean(KEY_DROPPED, false).remove(KEY_WARNED_DAY).apply()
            PlaceTriggers.registerAll(app)
        }
        if (p.getBoolean(KEY_CATCH_UP, false)) catchUp(app, done) else remember(app, rules, done)
    }

    /** A geofence fired, so where the person is has changed. */
    fun onTransition(context: Context, rule: JSONObject, transition: String) {
        // Still unknown: one place says nothing about the others, so leave it unknown.
        val before = inside(context) ?: return
        val key = placeKey(rule)
        saveInside(context, if (transition == "leave") before - key else before + key)
    }

    // --- Where the person was and is --------------------------------------------

    private fun placeKey(r: JSONObject) = r.optString("placeId").ifEmpty { r.optString("place") }

    private fun inside(c: Context): Set<String>? = prefs(c).getStringSet(KEY_INSIDE, null)?.toSet()

    private fun saveInside(c: Context, places: Set<String>) = prefs(c).edit().putStringSet(KEY_INSIDE, places).apply()

    private fun placesAt(rules: List<JSONObject>, loc: Location): Set<String> = rules.filter { r ->
        val out = FloatArray(1)
        Location.distanceBetween(loc.latitude, loc.longitude, r.getDouble("lat"), r.getDouble("lng"), out)
        out[0] <= PlaceTriggers.radiusOf(r)
    }.map { placeKey(it) }.toSet()

    /** Notes the current places from the position the phone already has; costs no battery. */
    @SuppressLint("MissingPermission")
    private fun remember(c: Context, rules: List<JSONObject>, done: () -> Unit) {
        LocationServices.getFusedLocationProviderClient(c).lastLocation.addOnCompleteListener { t ->
            val loc = if (t.isSuccessful) t.result else null
            if (loc != null && ageMs(loc) < STALE_MS && !prefs(c).getBoolean(KEY_CATCH_UP, false)) {
                saveInside(c, placesAt(rules, loc))
            }
            done()
        }
    }

    /**
     * Location is back: fires arrival reminders for places the person is at now but was not
     * at before it went off, so switching it off and on at home stays quiet. Without a good
     * position yet, the next check tries again.
     */
    @SuppressLint("MissingPermission")
    private fun catchUp(c: Context, done: () -> Unit) {
        if (locating) return done()
        locating = true
        val request = CurrentLocationRequest.Builder()
            .setPriority(Priority.PRIORITY_BALANCED_POWER_ACCURACY)
            .setDurationMillis(20_000)
            .setMaxUpdateAgeMillis(60_000)
            .build()
        LocationServices.getFusedLocationProviderClient(c).getCurrentLocation(request, null).addOnCompleteListener { t ->
            locating = false
            val loc = if (t.isSuccessful) t.result else null
            if (loc != null && loc.accuracy <= 200f && locationOn(c)) {
                // Read again: rules may have changed while waiting for the position.
                val rules = PlaceTriggers.enabledRules(c)
                val before = inside(c)
                val now = placesAt(rules, loc)
                prefs(c).edit().putBoolean(KEY_CATCH_UP, false).apply()
                saveInside(c, now)
                if (before != null) {
                    val reached = rules.filter { placeKey(it) in now && placeKey(it) !in before }
                    PlaceTriggers.handleTransition(c, reached.filter { it.optString("trigger") == "arrive" }.map { it.optString("id") }, "arrive")
                    PlaceTriggers.startStays(c, reached.filter { it.optString("trigger") == "stay" })
                    if (reached.isNotEmpty()) {
                        // Keep the process alive while the sound and voice play.
                        Handler(Looper.getMainLooper()).postDelayed({ done() }, 9_000)
                        return@addOnCompleteListener
                    }
                }
            }
            done()
        }
    }

    private fun ageMs(loc: Location) = (SystemClock.elapsedRealtimeNanos() - loc.elapsedRealtimeNanos) / 1_000_000

    // --- Noticing the switch ------------------------------------------------------

    /** Immediate while the app's process is alive; the alarm below covers the rest. */
    private fun listen(app: Context) {
        if (listening) return
        listening = true
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) = check(context)
        }
        ContextCompat.registerReceiver(app, receiver, IntentFilter(LocationManager.PROVIDERS_CHANGED_ACTION), ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    /** About every 15 minutes, and never waking a sleeping phone for it. */
    private fun scheduleChecks(app: Context) {
        val every = AlarmManager.INTERVAL_FIFTEEN_MINUTES
        alarms(app).setInexactRepeating(AlarmManager.ELAPSED_REALTIME, SystemClock.elapsedRealtime() + every, every, checkIntent(app))
    }

    private fun checkIntent(c: Context) = PendingIntent.getBroadcast(
        c, 7101, Intent(c, PlaceTriggerReceiver::class.java).setAction(ACTION_CHECK),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun alarms(c: Context) = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
    private fun notifications(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    // --- "Location is off" --------------------------------------------------------

    /** Says once a day, while location stays off, which places cannot remind. */
    private fun warn(c: Context, rules: List<JSONObject>) {
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        if (prefs(c).getString(KEY_WARNED_DAY, null) == today) return
        prefs(c).edit().putString(KEY_WARNED_DAY, today).apply()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Its own channel, so it can be muted in Android without muting the reminders.
            notifications(c).createNotificationChannel(
                NotificationChannel(CHANNEL, "Location is off", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = "Tells you when place reminders are paused because location is off"
                    setSound(null, null)
                }
            )
        }
        val names = rules.map { it.optString("place") }.filter { it.isNotEmpty() }.distinct()
        val listed = names.take(3).joinToString(", ") + if (names.size > 3) " and ${names.size - 3} more" else ""
        val text = "Reminders for $listed can’t go off until you turn location on."
        val open = PendingIntent.getActivity(
            c, NOTIFICATION_ID, Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        notifications(c).notify(
            NOTIFICATION_ID,
            NotificationCompat.Builder(c, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_notteodo)
                .setColor(0xFFD0485A.toInt())
                .setContentTitle("Location is off · place reminders paused")
                .setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                .setAutoCancel(true)
                .setContentIntent(open)
                .addAction(R.drawable.ic_stat_notteodo, "Turn on location", open)
                .build(),
        )
    }
}
