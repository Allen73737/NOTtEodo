package com.notteodo.notteodo

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.content.pm.PackageManager
import android.location.Geocoder
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.util.Locale
import kotlin.concurrent.thread

/** `notteodo/places`: everything the Places screen needs from Android. */
object PlacesChannel {
    private var channel: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())
    private const val REQ_FINE = 2101
    private const val REQ_BACKGROUND = 2102
    private const val REQ_TURN_ON = 2103
    private const val PREFS = "notteodo_places_perm"

    /** The Dart call waiting for the person to answer a permission or "turn on location" prompt. */
    private var pending: MethodChannel.Result? = null

    private fun state(activity: Activity) = mapOf(
        "location" to PlaceTriggers.hasForegroundLocation(activity),
        "approximate" to (!PlaceTriggers.hasForegroundLocation(activity) && has(activity, Manifest.permission.ACCESS_COARSE_LOCATION)),
        "background" to PlaceTriggers.hasBackgroundLocation(activity),
        "locationOn" to locationOn(activity),
    )

    private fun has(c: Context, p: String) = ContextCompat.checkSelfPermission(c, p) == PackageManager.PERMISSION_GRANTED

    private fun locationOn(c: Context): Boolean {
        val lm = c.getSystemService(Context.LOCATION_SERVICE) as? android.location.LocationManager ?: return true
        return LocationManagerCompat.isLocationEnabled(lm)
    }

    /**
     * Android stops showing a permission prompt once it has been refused twice, and the
     * request then returns silently. Spot that (asked before, and no rationale offered) so
     * the person is taken to the app's settings instead of tapping a button that does nothing.
     */
    private fun blocked(activity: Activity, permission: String, key: String): Boolean {
        val asked = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(key, false)
        return asked && !ActivityCompat.shouldShowRequestPermissionRationale(activity, permission)
    }

    private fun markAsked(activity: Activity, key: String) =
        activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(key, true).apply()

    private fun openSettings(activity: Activity) {
        activity.startActivity(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
    }

    private fun finish(activity: Activity, how: String) {
        val r = pending ?: return
        pending = null
        r.success(state(activity) + ("how" to how))
    }

    /** From MainActivity: the person answered a permission prompt. */
    fun onPermissionResult(activity: Activity, requestCode: Int) {
        if (requestCode == REQ_FINE || requestCode == REQ_BACKGROUND) finish(activity, "asked")
    }

    /** From MainActivity: the person answered the "turn on location" prompt. */
    fun onActivityResult(activity: Activity, requestCode: Int) {
        if (requestCode == REQ_TURN_ON) finish(activity, "asked")
    }

    /** Tells a running app that an arrival was queued, so it can apply it at once. */
    fun notifyArrival() {
        main.post { runCatching { channel?.invokeMethod("arrival", null) } }
    }

    fun register(activity: Activity, messenger: BinaryMessenger) {
        val ch = MethodChannel(messenger, "notteodo/places")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "permissions" -> result.success(state(activity))
                // Each request answers once the person has responded, with the new state and
                // "how": granted (nothing to ask), asked (a prompt was shown) or settings.
                "requestLocation" -> {
                    pending?.let { finish(activity, "asked") }
                    when {
                        PlaceTriggers.hasForegroundLocation(activity) -> result.success(state(activity) + ("how" to "granted"))
                        // Refused twice, or only "Approximate" allowed and the upgrade refused:
                        // geofences need precise location, so send the person to settings.
                        blocked(activity, Manifest.permission.ACCESS_FINE_LOCATION, "fine") -> {
                            openSettings(activity)
                            result.success(state(activity) + ("how" to "settings"))
                        }
                        else -> {
                            markAsked(activity, "fine")
                            pending = result
                            ActivityCompat.requestPermissions(
                                activity,
                                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
                                REQ_FINE,
                            )
                        }
                    }
                }
                "requestBackground" -> {
                    pending?.let { finish(activity, "asked") }
                    when {
                        PlaceTriggers.hasBackgroundLocation(activity) -> result.success(state(activity) + ("how" to "granted"))
                        !PlaceTriggers.hasForegroundLocation(activity) -> result.success(state(activity) + ("how" to "needsLocation"))
                        blocked(activity, Manifest.permission.ACCESS_BACKGROUND_LOCATION, "background") -> {
                            openSettings(activity)
                            result.success(state(activity) + ("how" to "settings"))
                        }
                        else -> {
                            // Android 11+ answers by opening the app's location page, where the
                            // person picks "Allow all the time"; Android 10 shows a dialog.
                            markAsked(activity, "background")
                            pending = result
                            ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION), REQ_BACKGROUND)
                        }
                    }
                }
                "turnOnLocation" -> turnOnLocation(activity, result)
                "openAppSettings" -> {
                    openSettings(activity)
                    result.success(null)
                }
                "currentLocation" -> currentLocation(activity, result)
                "search" -> {
                    val query = call.argument<String>("query").orEmpty()
                    thread {
                        val list = runCatching {
                            @Suppress("DEPRECATION")
                            Geocoder(activity, Locale.getDefault()).getFromLocationName(query, 6).orEmpty().map { a ->
                                mapOf(
                                    "label" to (0..a.maxAddressLineIndex).joinToString(", ") { a.getAddressLine(it) },
                                    "name" to (a.featureName ?: a.locality ?: query),
                                    "lat" to a.latitude,
                                    "lng" to a.longitude,
                                )
                            }
                        }.getOrDefault(emptyList())
                        main.post { result.success(list) }
                    }
                }
                "reverse" -> {
                    val lat = call.argument<Double>("lat") ?: 0.0
                    val lng = call.argument<Double>("lng") ?: 0.0
                    thread {
                        val label = runCatching {
                            @Suppress("DEPRECATION")
                            Geocoder(activity, Locale.getDefault()).getFromLocation(lat, lng, 1)?.firstOrNull()?.getAddressLine(0)
                        }.getOrNull()
                        main.post { result.success(label) }
                    }
                }
                "sync" -> {
                    val count = PlaceTriggers.sync(activity, call.argument<String>("rules") ?: "[]", call.argument<String>("voice"))
                    result.success(count)
                }
                "drainArrivals" -> result.success(PlaceTriggers.drainArrivals(activity))
                "test" -> {
                    PlaceTriggers.test(activity, call.argument<String>("rule") ?: "{}")
                    result.success(null)
                }
                "speak" -> {
                    val settings = JSONObject()
                        .put("name", call.argument<String>("voice") ?: "")
                        .put("rate", call.argument<Double>("rate") ?: 1.0)
                        .put("pitch", call.argument<Double>("pitch") ?: 1.0)
                    Speaker.say(activity, call.argument<String>("text").orEmpty(), settings)
                    result.success(null)
                }
                "voices" -> Speaker.listVoices(activity) { result.success(it) }
                "installVoices" -> {
                    runCatching {
                        activity.startActivity(Intent("android.speech.tts.engine.INSTALL_TTS_DATA").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                    result.success(null)
                }
                "importSound" -> {
                    // Picked files can live in a cache that is cleared; keep a private copy.
                    val src = File(call.argument<String>("path").orEmpty())
                    val dir = File(activity.filesDir, "place_sounds").apply { mkdirs() }
                    val dest = File(dir, "${System.currentTimeMillis()}_${src.name}")
                    result.success(runCatching { src.copyTo(dest, overwrite = true).absolutePath }.getOrNull())
                }
                else -> result.notImplemented()
            }
        }
        // Re-arm on every start: geofences are dropped when location is switched off and on.
        PlaceTriggers.registerAll(activity)
    }

    /**
     * Location switched off for the whole phone: Google Play services shows its one-tap
     * "Turn on location" dialog right in the app. Without Play services, open the system page.
     */
    private fun turnOnLocation(activity: Activity, result: MethodChannel.Result) {
        if (locationOn(activity)) {
            result.success(state(activity) + ("how" to "granted"))
            return
        }
        pending?.let { finish(activity, "asked") }
        val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 10_000L).build()
        val settings = LocationSettingsRequest.Builder().addLocationRequest(request).setAlwaysShow(true).build()
        LocationServices.getSettingsClient(activity).checkLocationSettings(settings)
            .addOnSuccessListener { result.success(state(activity) + ("how" to "granted")) }
            .addOnFailureListener { e ->
                if (e is ResolvableApiException) {
                    try {
                        pending = result
                        e.startResolutionForResult(activity, REQ_TURN_ON)
                        return@addOnFailureListener
                    } catch (_: IntentSender.SendIntentException) {
                        pending = null
                    }
                }
                runCatching {
                    activity.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                }
                result.success(state(activity) + ("how" to "settings"))
            }
    }

    @SuppressLint("MissingPermission")
    private fun currentLocation(activity: Activity, result: MethodChannel.Result) {
        if (!PlaceTriggers.hasForegroundLocation(activity)) {
            result.success(null)
            return
        }
        val client = LocationServices.getFusedLocationProviderClient(activity)
        var answered = false
        fun answer(value: Any?) {
            if (answered) return
            answered = true
            result.success(value)
        }
        client.getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, CancellationTokenSource().token)
            .addOnSuccessListener { loc ->
                if (loc != null) {
                    answer(mapOf("lat" to loc.latitude, "lng" to loc.longitude, "accuracy" to loc.accuracy.toDouble()))
                } else {
                    client.lastLocation.addOnSuccessListener { last ->
                        answer(last?.let { mapOf("lat" to it.latitude, "lng" to it.longitude, "accuracy" to it.accuracy.toDouble()) })
                    }.addOnFailureListener { answer(null) }
                }
            }
            .addOnFailureListener { answer(null) }
    }
}
