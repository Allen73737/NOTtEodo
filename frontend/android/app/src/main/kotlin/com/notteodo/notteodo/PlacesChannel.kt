package com.notteodo.notteodo

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.location.Geocoder
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.ActivityCompat
import com.google.android.gms.location.LocationServices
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

    /** Tells a running app that an arrival was queued, so it can apply it at once. */
    fun notifyArrival() {
        main.post { runCatching { channel?.invokeMethod("arrival", null) } }
    }

    fun register(activity: Activity, messenger: BinaryMessenger) {
        val ch = MethodChannel(messenger, "notteodo/places")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "permissions" -> result.success(
                    mapOf(
                        "location" to PlaceTriggers.hasForegroundLocation(activity),
                        "background" to PlaceTriggers.hasBackgroundLocation(activity),
                        "needsSeparateBackground" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q),
                    )
                )
                "requestLocation" -> {
                    ActivityCompat.requestPermissions(
                        activity,
                        arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
                        REQ_FINE,
                    )
                    result.success(null)
                }
                "requestBackground" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        // Android 11+ answers this by opening the app's location settings,
                        // where the person picks "Allow all the time".
                        ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION), REQ_BACKGROUND)
                    }
                    result.success(null)
                }
                "openAppSettings" -> {
                    activity.startActivity(
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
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
