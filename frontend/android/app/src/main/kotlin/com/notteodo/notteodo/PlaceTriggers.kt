package com.notteodo.notteodo

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale

/**
 * Place-based reminders and automations that work with the app closed.
 *
 * Dart keeps the real rules (encrypted with the rest of the app's data) and hands this
 * object a plain copy of only what the phone needs to act on its own: each place's
 * position and radius, and what to show, play and say there. Android's geofencing wakes
 * [PlaceTriggerReceiver] on arrival, departure or a stay; it posts the notification, plays
 * the chosen sound, speaks the reminder aloud, and queues the arrival so the app can tick
 * the linked task, habit or shopping list next time it runs (at once if it is open).
 */
object PlaceTriggers {
    private const val PREFS = "notteodo_places"
    private const val KEY_RULES = "rules"
    private const val KEY_ARRIVALS = "arrivals"
    private const val KEY_LAST_FIRED = "last_fired"
    private const val KEY_VOICE = "voice"
    const val CHANNEL_PLACES = "notteodo_places"
    const val ACTION_GEOFENCE = "com.notteodo.notteodo.PLACE_TRIGGER"
    const val ACTION_MARK_DONE = "com.notteodo.notteodo.PLACE_MARK_DONE"
    private const val NOTIFICATION_BASE = 70000

    /** Android allows 100 geofences per app. */
    private const val MAX_FENCES = 100

    fun hasForegroundLocation(context: Context) =
        ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

    fun hasBackgroundLocation(context: Context) =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED

    // --- Rules ----------------------------------------------------------------

    /** Replaces the rule set and re-registers every geofence. Returns how many are watched. */
    fun sync(context: Context, rulesJson: String, voiceJson: String?): Int {
        val p = prefs(context).edit().putString(KEY_RULES, rulesJson)
        if (voiceJson != null) p.putString(KEY_VOICE, voiceJson)
        p.apply()
        val count = registerAll(context)
        LocationWatch.check(context)
        return count
    }

    private fun rules(context: Context): List<JSONObject> {
        val raw = prefs(context).getString(KEY_RULES, null) ?: return emptyList()
        val arr = runCatching { JSONArray(raw) }.getOrNull() ?: return emptyList()
        return (0 until arr.length()).mapNotNull { arr.optJSONObject(it) }
    }

    fun enabledRules(context: Context) = rules(context).filter { it.optBoolean("enabled", true) }

    fun radiusOf(r: JSONObject) = r.optDouble("radius", 150.0).toFloat().coerceAtLeast(80f)

    private fun rule(context: Context, id: String) = rules(context).firstOrNull { it.optString("id") == id }

    /** Registers a geofence per enabled rule. Called on sync, app start, after a reboot and when location returns. */
    fun registerAll(context: Context): Int {
        val client = LocationServices.getGeofencingClient(context)
        val pending = geofencePendingIntent(context)
        client.removeGeofences(pending)
        if (!hasForegroundLocation(context) || !hasBackgroundLocation(context)) return 0
        // Arriving is the trigger: being inside already when a rule is saved does not count.
        return addFences(context, enabledRules(context).take(MAX_FENCES), initialTrigger = 0)
    }

    /** Starts the clock now for "stay" rules at a place reached while location was off. */
    fun startStays(context: Context, stays: List<JSONObject>) {
        addFences(context, stays, GeofencingRequest.INITIAL_TRIGGER_DWELL)
    }

    /** Adds geofences; one with the same rule id is replaced. */
    @SuppressLint("MissingPermission")
    private fun addFences(context: Context, rules: List<JSONObject>, initialTrigger: Int): Int {
        if (rules.isEmpty()) return 0
        val request = GeofencingRequest.Builder().setInitialTrigger(initialTrigger).addGeofences(rules.map { fence(it) }).build()
        return try {
            LocationServices.getGeofencingClient(context).addGeofences(request, geofencePendingIntent(context))
                // Also happens for a moment right after location is switched on.
                .addOnFailureListener { LocationWatch.markDropped(context) }
            rules.size
        } catch (_: SecurityException) {
            0
        }
    }

    private fun fence(r: JSONObject): Geofence {
        val transition = when (r.optString("trigger")) {
            "leave" -> Geofence.GEOFENCE_TRANSITION_EXIT
            "stay" -> Geofence.GEOFENCE_TRANSITION_DWELL
            else -> Geofence.GEOFENCE_TRANSITION_ENTER
        }
        val b = Geofence.Builder()
            .setRequestId(r.getString("id"))
            .setCircularRegion(r.getDouble("lat"), r.getDouble("lng"), radiusOf(r))
            .setExpirationDuration(Geofence.NEVER_EXPIRE)
            .setTransitionTypes(transition)
            .setNotificationResponsiveness(60_000)
        if (transition == Geofence.GEOFENCE_TRANSITION_DWELL) {
            b.setLoiteringDelay(r.optInt("dwellMinutes", 5).coerceIn(1, 120) * 60_000)
        }
        return b.build()
    }

    private fun geofencePendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, PlaceTriggerReceiver::class.java).setAction(ACTION_GEOFENCE)
        // Geofencing fills the intent in, so it has to stay mutable on Android 12+.
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
        return PendingIntent.getBroadcast(context, 7100, intent, flags)
    }

    // --- Firing ---------------------------------------------------------------

    /** Whether [r] may fire now: its days, hours and cool-down. */
    private fun allowedNow(context: Context, r: JSONObject): Boolean {
        val cal = Calendar.getInstance()
        // A habit already done today stays quiet until tomorrow.
        val skipOn = r.optString("skipOn")
        if (skipOn.isNotEmpty() && skipOn == java.text.SimpleDateFormat("yyyy-MM-dd", Locale.US).format(cal.time)) return false
        val days = r.optJSONArray("days")
        if (days != null && days.length() > 0) {
            // Dart weekdays: Monday = 1 … Sunday = 7.
            val today = ((cal.get(Calendar.DAY_OF_WEEK) + 5) % 7) + 1
            if ((0 until days.length()).none { days.optInt(it) == today }) return false
        }
        val start = r.optInt("startMinute", -1)
        val end = r.optInt("endMinute", -1)
        if (start >= 0 && end >= 0) {
            val now = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
            val inside = if (start <= end) now in start..end else now >= start || now <= end
            if (!inside) return false
        }
        val cooldown = r.optInt("cooldownMinutes", 120).coerceAtLeast(1) * 60_000L
        val last = prefs(context).getLong("$KEY_LAST_FIRED:${r.optString("id")}", 0L)
        return System.currentTimeMillis() - last >= cooldown
    }

    fun handleTransition(context: Context, ids: List<String>, transition: String) {
        for (id in ids) {
            val r = rule(context, id) ?: continue
            LocationWatch.onTransition(context, r, transition)
            if (!allowedNow(context, r)) continue
            prefs(context).edit().putLong("$KEY_LAST_FIRED:$id", System.currentTimeMillis()).apply()
            fire(context, r, transition)
        }
    }

    /** Shows, plays and says rule [r]; also used by "Test" in the app. */
    fun fire(context: Context, r: JSONObject, transition: String, test: Boolean = false) {
        val id = r.optString("id")
        val title = r.optString("title").ifEmpty { "You're at ${r.optString("place")}" }
        val message = r.optString("message")
        if (!test) queueArrival(context, id, transition, "arrived")
        postNotification(context, r, title, message)

        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        // A silent or vibrating phone stays quiet (church, meetings) unless the rule insists.
        val loudOk = audio.ringerMode == AudioManager.RINGER_MODE_NORMAL || r.optBoolean("ignoreSilent")
        if (!loudOk) return
        val sound = r.optString("sound").ifEmpty { AestheticAudioSynthesizer.getSavedNotificationSound(context).first }
        val customPath = r.optString("soundPath").ifEmpty { null }
        if (sound != "none") AestheticAudioSynthesizer.playAestheticTone(context, sound, isAlarm = false, customPath = customPath)
        val speech = r.optString("speech")
        if (r.optBoolean("speak") && speech.isNotBlank()) {
            // Let the tone finish before the voice starts.
            Handler(Looper.getMainLooper()).postDelayed({ Speaker.say(context, speech, voiceSettings(context, r)) }, if (sound == "none") 0L else 1400L)
        }
    }

    private fun postNotification(context: Context, r: JSONObject, title: String, message: String) {
        createChannel(context)
        val id = r.optString("id")
        val notifId = NOTIFICATION_BASE + (id.hashCode() and 0x7fff)
        val open = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("target_module", r.optString("target").ifEmpty { "tasks" })
        }
        val builder = NotificationCompat.Builder(context, CHANNEL_PLACES)
            .setSmallIcon(R.drawable.ic_stat_notteodo)
            .setColor(0xFFD0485A.toInt())
            .setContentTitle(title)
            .setContentText(message)
            .setStyle(NotificationCompat.BigTextStyle().bigText(message))
            .setLargeIcon(NotificationReceiver.createAppLogoLargeIcon(context, "📍"))
            .setSubText(r.optString("place"))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVibrate(longArrayOf(0, 160, 90, 220))
            .setAutoCancel(true)
            .setContentIntent(PendingIntent.getActivity(context, notifId, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        val kind = r.optString("linkKind")
        if (!r.optBoolean("autoComplete") && (kind == "task" || kind == "habit")) {
            val done = Intent(context, PlaceTriggerReceiver::class.java).apply {
                action = ACTION_MARK_DONE
                putExtra("ruleId", id)
                putExtra("notifId", notifId)
            }
            builder.addAction(
                R.drawable.ic_stat_notteodo,
                "Mark done",
                PendingIntent.getBroadcast(context, notifId + 1, done, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
            )
        }
        builder.addAction(R.drawable.ic_stat_notteodo, "Open", PendingIntent.getActivity(context, notifId + 2, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(notifId, builder.build())
    }

    fun createChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_PLACES) != null) return
        val channel = NotificationChannel(CHANNEL_PLACES, "Place reminders", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Reminders when you arrive at, leave or stay at a saved place"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 160, 90, 220)
            // The app plays the chosen sound and voice itself.
            setSound(null, null)
            setShowBadge(true)
        }
        manager.createNotificationChannel(channel)
    }

    // --- Arrivals queue (read by Dart) ----------------------------------------

    fun queueArrival(context: Context, ruleId: String, transition: String, kind: String) {
        val p = prefs(context)
        val arr = runCatching { JSONArray(p.getString(KEY_ARRIVALS, "[]")) }.getOrDefault(JSONArray())
        arr.put(JSONObject().put("ruleId", ruleId).put("transition", transition).put("kind", kind).put("at", System.currentTimeMillis()))
        // Keep the newest 200 so a long time without opening the app cannot grow it forever.
        val trimmed = JSONArray()
        for (i in maxOf(0, arr.length() - 200) until arr.length()) trimmed.put(arr.get(i))
        p.edit().putString(KEY_ARRIVALS, trimmed.toString()).apply()
        PlacesChannel.notifyArrival()
    }

    fun drainArrivals(context: Context): String {
        val p = prefs(context)
        val raw = p.getString(KEY_ARRIVALS, "[]") ?: "[]"
        p.edit().putString(KEY_ARRIVALS, "[]").apply()
        return raw
    }

    fun markDone(context: Context, ruleId: String, notifId: Int) {
        queueArrival(context, ruleId, "action", "markDone")
        (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(notifId)
    }

    fun test(context: Context, ruleJson: String) {
        runCatching { JSONObject(ruleJson) }.getOrNull()?.let { fire(context, it, "test", test = true) }
    }

    // --- Voice ----------------------------------------------------------------

    private fun voiceSettings(context: Context, r: JSONObject): JSONObject {
        val base = runCatching { JSONObject(prefs(context).getString(KEY_VOICE, "{}") ?: "{}") }.getOrDefault(JSONObject())
        r.optString("voiceName").takeIf { it.isNotEmpty() }?.let { base.put("name", it) }
        return base
    }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}

/** Speaks reminders aloud with the phone's text-to-speech, even from a background receiver. */
object Speaker {
    fun say(context: Context, text: String, settings: JSONObject, onDone: (() -> Unit)? = null) {
        val app = context.applicationContext
        var tts: TextToSpeech? = null
        val main = Handler(Looper.getMainLooper())
        var finished = false
        val finish = {
            if (!finished) {
                finished = true
                main.post {
                    runCatching { tts?.shutdown() }
                    onDone?.invoke()
                }
            }
        }
        // Never hold on to the engine for more than half a minute.
        main.postDelayed({ finish() }, 30_000)
        tts = TextToSpeech(app) { status ->
            val engine = tts
            if (status != TextToSpeech.SUCCESS || engine == null) {
                finish()
            } else {
                speakWith(engine, text, settings, finish)
            }
        }
    }

    private fun speakWith(engine: TextToSpeech, text: String, settings: JSONObject, finish: () -> Unit) {
        run {
            val name = settings.optString("name")
            val voice = if (name.isNotEmpty()) runCatching { engine.voices?.firstOrNull { it.name == name } }.getOrNull() else null
            if (voice != null) engine.voice = voice else engine.language = Locale.getDefault()
            engine.setSpeechRate(settings.optDouble("rate", 1.0).toFloat().coerceIn(0.5f, 2f))
            engine.setPitch(settings.optDouble("pitch", 1.0).toFloat().coerceIn(0.5f, 2f))
            engine.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {}
                override fun onDone(utteranceId: String?) { finish() }
                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) { finish() }
            })
            engine.speak(text, TextToSpeech.QUEUE_FLUSH, Bundle(), "notteodo-place")
        }
    }

    /** The phone's installed voices, for the picker in the app. */
    fun listVoices(context: Context, callback: (List<Map<String, Any>>) -> Unit) {
        var tts: TextToSpeech? = null
        tts = TextToSpeech(context.applicationContext) { status ->
            val list = if (status == TextToSpeech.SUCCESS) {
                runCatching {
                    tts?.voices.orEmpty()
                        .filter { !it.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) }
                        .sortedWith(compareBy({ it.locale.toLanguageTag() }, { -it.quality }))
                        .map {
                            mapOf<String, Any>(
                                "name" to it.name,
                                "locale" to it.locale.toLanguageTag(),
                                "language" to it.locale.displayName,
                                "quality" to it.quality,
                                "network" to it.isNetworkConnectionRequired,
                            )
                        }
                }.getOrDefault(emptyList())
            } else emptyList()
            Handler(Looper.getMainLooper()).post {
                callback(list)
                runCatching { tts?.shutdown() }
            }
        }
    }
}

/** Woken by geofencing and by the "Mark done" button; not exported. */
class PlaceTriggerReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            PlaceTriggers.ACTION_MARK_DONE -> {
                PlaceTriggers.markDone(context, intent.getStringExtra("ruleId") ?: return, intent.getIntExtra("notifId", 0))
            }
            LocationWatch.ACTION_CHECK -> checkLocation(context)
            PlaceTriggers.ACTION_GEOFENCE -> {
                val event = GeofencingEvent.fromIntent(intent) ?: return
                if (event.hasError()) {
                    // Usually location was switched off, which drops every geofence.
                    LocationWatch.markDropped(context)
                    checkLocation(context)
                    return
                }
                val transition = when (event.geofenceTransition) {
                    Geofence.GEOFENCE_TRANSITION_EXIT -> "leave"
                    Geofence.GEOFENCE_TRANSITION_DWELL -> "stay"
                    else -> "arrive"
                }
                val ids = event.triggeringGeofences?.map { it.requestId }.orEmpty()
                // Keep the process alive while the sound and voice play.
                val pending = goAsync()
                PlaceTriggers.handleTransition(context, ids, transition)
                Handler(Looper.getMainLooper()).postDelayed({ pending.finish() }, 9_000)
            }
        }
    }

    /** Keeps the process alive until the check, which may wait for a position, is over. */
    private fun checkLocation(context: Context) {
        val pending = goAsync()
        LocationWatch.check(context) { pending.finish() }
    }
}
