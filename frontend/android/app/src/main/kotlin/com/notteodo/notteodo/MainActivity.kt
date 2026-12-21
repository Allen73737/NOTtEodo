package com.notteodo.notteodo

import android.Manifest
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.CalendarContract
import android.provider.ContactsContract
import android.provider.Settings
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.print.PrintHelper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

class MainActivity : FlutterFragmentActivity() {
    companion object {
        var instance: MainActivity? = null
        const val FOCUS_NOTIFICATION_ID = 88888
    }

    private var speechRecognizer: SpeechRecognizer? = null
    private var pendingSpeechResult: MethodChannel.Result? = null
    private var focusActionChannel: MethodChannel? = null
    private var activeMediaRecorder: MediaRecorder? = null
    private var activeMediaPlayer: MediaPlayer? = null
    private var printFxTrack: AudioTrack? = null
    private var currentRecordingFile: java.io.File? = null
    private var latestSpeechTranscript: String = ""
    private val RECORD_AUDIO_REQ = 2001
    private val SPEECH_ACTIVITY_REQ = 2002
    private val POST_NOTIF_REQ = 2003
    private val PICK_CONTACT_REQ = 2004
    private var pendingContactResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        instance = this
        NotificationReceiver.createNotificationChannels(this)
        handleTileIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleTileIntent(intent)
    }

    private fun handleTileIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        val type = intent.type

        // 1. Android System Share Target (Text / URLs)
        if (Intent.ACTION_SEND == action && type != null) {
            if ("text/plain" == type) {
                val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT) ?: ""
                val sharedSubject = intent.getStringExtra(Intent.EXTRA_SUBJECT) ?: ""
                thread {
                    Thread.sleep(400)
                    runOnUiThread {
                        focusActionChannel?.invokeMethod("onSharedContent", mapOf(
                            "type" to "text",
                            "text" to sharedText,
                            "subject" to sharedSubject
                        ))
                    }
                }
                return
            } else if (type.startsWith("image/")) {
                val imageUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                }
                val uriStr = imageUri?.toString() ?: ""
                val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT) ?: ""
                thread {
                    Thread.sleep(400)
                    runOnUiThread {
                        focusActionChannel?.invokeMethod("onSharedContent", mapOf(
                            "type" to "image",
                            "uri" to uriStr,
                            "text" to sharedText
                        ))
                    }
                }
                return
            }
        } else if (Intent.ACTION_SEND_MULTIPLE == action && type != null && type.startsWith("image/")) {
            val imageUris = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            }
            val uriList = imageUris?.map { it.toString() } ?: emptyList<String>()
            val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT) ?: ""
            thread {
                Thread.sleep(400)
                runOnUiThread {
                    focusActionChannel?.invokeMethod("onSharedContent", mapOf(
                        "type" to "images",
                        "uris" to uriList,
                        "text" to sharedText
                    ))
                }
            }
            return
        }

        val actionExtra = intent.getStringExtra("action")
        val uri = intent.data
        val dataTarget = if (uri != null) {
            val h = uri.host ?: ""
            val p = uri.path ?: ""
            if (h.isNotEmpty() && p.isNotEmpty()) "$h$p"
            else if (p.isNotEmpty()) p.removePrefix("/")
            else h
        } else null

        val target = intent.getStringExtra("target_module")
            ?: intent.getStringExtra("route")
            ?: dataTarget

        if (actionExtra != null || (target != null && target.isNotBlank())) {
            thread {
                Thread.sleep(400)
                runOnUiThread {
                    if (actionExtra != null) {
                        focusActionChannel?.invokeMethod("onQuickTileAction", mapOf("action" to actionExtra))
                    }
                    if (target != null && target.isNotBlank()) {
                        focusActionChannel?.invokeMethod("onDeepLink", mapOf("target" to target))
                    }
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Focus Actions Channel for notifications
        focusActionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notteodo/focus_actions")

        // Place reminders: location, address search, voices, and arrivals from the background.
        PlacesChannel.register(this, flutterEngine.dartExecutor.binaryMessenger)

        // 1. Privacy Window Manager Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notteodo/privacy")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecure" -> {
                        if (call.arguments == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // 2. Native Speech Recognition Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notteodo/speech")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAvailable" -> {
                        val hasService = SpeechRecognizer.isRecognitionAvailable(this)
                        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                        val canHandleIntent = intent.resolveActivity(packageManager) != null
                        result.success(hasService || canHandleIntent)
                    }
                    "listen" -> {
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO)
                            != PackageManager.PERMISSION_GRANTED) {
                            pendingSpeechResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                RECORD_AUDIO_REQ
                            )
                        } else {
                            startSpeechListening(result)
                        }
                    }
                    "stop" -> {
                        try {
                            speechRecognizer?.stopListening()
                        } catch (_: Exception) {}
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // 2b. Native In-App Audio Voice Recorder & Player Channel (Zero Google UI Popup)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notteodo/voice_recorder")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startRecording" -> {
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO)
                            != PackageManager.PERMISSION_GRANTED) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                RECORD_AUDIO_REQ
                            )
                            result.error("PERMISSION_DENIED", "Microphone permission required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            latestSpeechTranscript = ""
                            val dir = java.io.File(cacheDir, "voice_memos")
                            if (!dir.exists()) dir.mkdirs()
                            val file = java.io.File(dir, "voice_${System.currentTimeMillis()}.m4a")
                            currentRecordingFile = file

                            val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                MediaRecorder(this)
                            } else {
                                @Suppress("DEPRECATION")
                                MediaRecorder()
                            }
                            recorder.setAudioSource(MediaRecorder.AudioSource.MIC)
                            recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                            recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                            recorder.setAudioSamplingRate(44100)
                            recorder.setAudioEncodingBitRate(128000)
                            recorder.setOutputFile(file.absolutePath)
                            recorder.prepare()
                            recorder.start()
                            activeMediaRecorder = recorder

                            // Start silent on-device speech recognition in background without popup
                            try {
                                if (SpeechRecognizer.isRecognitionAvailable(this)) {
                                    startSilentSpeechRecognition()
                                }
                            } catch (_: Exception) {}

                            result.success(file.absolutePath)
                        } catch (e: Exception) {
                            result.error("RECORDING_START_FAILED", e.message, null)
                        }
                    }
                    "stopRecording" -> {
                        try {
                            activeMediaRecorder?.stop()
                            activeMediaRecorder?.release()
                            activeMediaRecorder = null
                        } catch (_: Exception) {}
                        try {
                            speechRecognizer?.stopListening()
                        } catch (_: Exception) {}
                        val path = currentRecordingFile?.absolutePath ?: ""
                        result.success(mapOf("path" to path, "transcript" to latestSpeechTranscript))
                    }
                    "startPlayback" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("INVALID_PATH", "Audio path is empty", null)
                            return@setMethodCallHandler
                        }
                        try {
                            activeMediaPlayer?.stop()
                            activeMediaPlayer?.release()
                            activeMediaPlayer = null

                            val player = MediaPlayer().apply {
                                setAudioAttributes(
                                    AudioAttributes.Builder()
                                        .setUsage(AudioAttributes.USAGE_MEDIA)
                                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                        .build()
                                )
                                setDataSource(path)
                                // Backed-up voice notes stream from the cloud: prepare off the UI thread.
                                if (path.startsWith("http")) {
                                    setOnPreparedListener { it.start() }
                                    prepareAsync()
                                } else {
                                    prepare()
                                    start()
                                }
                                setOnCompletionListener { mp ->
                                    mp.release()
                                    activeMediaPlayer = null
                                    runOnUiThread {
                                        flutterEngine.dartExecutor.binaryMessenger.let {
                                            MethodChannel(it, "notteodo/voice_recorder")
                                                .invokeMethod("onPlaybackComplete", null)
                                        }
                                    }
                                }
                            }
                            activeMediaPlayer = player
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("PLAYBACK_ERROR", e.message, null)
                        }
                    }
                    "stopPlayback" -> {
                        try {
                            activeMediaPlayer?.stop()
                            activeMediaPlayer?.release()
                            activeMediaPlayer = null
                        } catch (_: Exception) {}
                        result.success(true)
                    }
                    "isPlaying" -> {
                        result.success(activeMediaPlayer?.isPlaying == true)
                    }
                    else -> result.notImplemented()
                }
            }

        // 3. Native Acoustic Audio Synthesizer Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notteodo/audio")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playSound" -> {
                        val soundId = call.argument<String>("soundId") ?: "velvet_obsidian"
                        val isAlarm = call.argument<Boolean>("isAlarm") ?: false
                        val customPath = call.argument<String>("customPath")
                        playAestheticTone(soundId, isAlarm, customPath)
                        result.success(true)
                    }
                    "startFocusLoop" -> {
                        val soundId = call.argument<String>("soundId") ?: "rain"
                        val customPath = call.argument<String>("customPath")
                        val multiTrack = call.argument<Map<String, Double>>("multiTrack")
                        startFocusLoop(soundId, customPath, multiTrack)
                        result.success(true)
                    }
                    "stopFocusLoop" -> {
                        stopFocusLoop()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // Initialize Notification Channels
        NotificationReceiver.createNotificationChannels(this)

        // 4. Native OS System Notifications & Exact Alarms Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notteodo/notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS)
                                != PackageManager.PERMISSION_GRANTED) {
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                    POST_NOTIF_REQ
                                )
                                result.success(false)
                            } else {
                                result.success(true)
                            }
                        } else {
                            result.success(true)
                        }
                    }
                    "showNotification" -> {
                        val id = call.argument<Int>("id") ?: (System.currentTimeMillis() % 100000).toInt()
                        val title = call.argument<String>("title") ?: "NOTtEodo"
                        val message = call.argument<String>("message") ?: ""
                        val channelId = call.argument<String>("channelId") ?: NotificationReceiver.CHANNEL_REMINDERS
                        showSystemNotification(id, title, message, channelId)
                        result.success(true)
                    }
                    "scheduleNotification" -> {
                        val id = call.argument<Int>("id") ?: (System.currentTimeMillis() % 100000).toInt()
                        val title = call.argument<String>("title") ?: "NOTtEodo Reminder"
                        val message = call.argument<String>("message") ?: ""
                        val triggerTimeMillis = call.argument<Long>("triggerTimeMillis") ?: (System.currentTimeMillis() + 60000)
                        val channelId = call.argument<String>("channelId") ?: NotificationReceiver.CHANNEL_REMINDERS
                        val repeatDaily = call.argument<Boolean>("repeatDaily") ?: false
                        val soundId = call.argument<String>("soundId")
                        val target = call.argument<String>("target")
                        val tag = call.argument<String>("tag")
                        scheduleSystemNotification(id, title, message, triggerTimeMillis, channelId, repeatDaily, soundId, target, tag)
                        result.success(true)
                    }
                    "cancelNotification" -> {
                        val id = call.argument<Int>("id") ?: 0
                        cancelSystemNotification(id)
                        result.success(true)
                    }
                    "cancelAllNotifications" -> {
                        cancelAllSystemNotifications()
                        result.success(true)
                    }
                    "startCadenceTimer" -> {
                        val durationSeconds = call.argument<Int>("durationSeconds") ?: 10800
                        val title = call.argument<String>("title")
                        val soundId = call.argument<String>("soundId")
                        CadenceTimerManager.startTimer(this, durationSeconds, title, soundId)
                        result.success(true)
                    }
                    "extendCadenceTimer" -> {
                        val additionalSeconds = call.argument<Int>("additionalSeconds") ?: 900
                        CadenceTimerManager.extendTimer(this, additionalSeconds)
                        result.success(true)
                    }
                    "resetCadenceTimer" -> {
                        CadenceTimerManager.resetTimer(this)
                        result.success(true)
                    }
                    "cancelCadenceTimer" -> {
                        CadenceTimerManager.cancelTimer(this)
                        result.success(true)
                    }
                    "getCadenceTimerStatus" -> {
                        val status = CadenceTimerManager.getStatus(this)
                        result.success(status)
                    }
                    "syncNotificationPreferences" -> {
                        val alarmSound = call.argument<String>("alarmSound")
                        val notificationSound = call.argument<String>("notificationSound")
                        val customAlarmSoundPath = call.argument<String>("customAlarmSoundPath")
                        val customNotificationSoundPath = call.argument<String>("customNotificationSoundPath")
                        val displayName = call.argument<String>("displayName")
                        val activeStreak = call.argument<Int>("activeStreak")

                        val prefs = getSharedPreferences("notteodo_prefs", Context.MODE_PRIVATE)
                        val editor = prefs.edit()
                        if (alarmSound != null) editor.putString("alarmSound", alarmSound)
                        if (notificationSound != null) editor.putString("notificationSound", notificationSound)
                        if (customAlarmSoundPath != null) editor.putString("customAlarmSoundPath", customAlarmSoundPath)
                        if (customNotificationSoundPath != null) editor.putString("customNotificationSoundPath", customNotificationSoundPath)
                        if (displayName != null) editor.putString("displayName", displayName)
                        if (activeStreak != null) editor.putInt("activeStreak", activeStreak)
                        editor.apply()
                        result.success(true)
                    }
                    "updateFocusNotification" -> {
                        val soundTitle = call.argument<String>("soundTitle") ?: "Sanctuary Focus"
                        val remainingFormatted = call.argument<String>("remainingFormatted") ?: "25:00"
                        val isRunning = call.argument<Boolean>("isRunning") ?: true
                        val totalSeconds = call.argument<Int>("totalSeconds") ?: 1500
                        val remainingSeconds = call.argument<Int>("remainingSeconds") ?: 1500
                        updateFocusNotification(soundTitle, remainingFormatted, isRunning, totalSeconds, remainingSeconds)
                        result.success(true)
                    }
                    "cancelFocusNotification" -> {
                        cancelFocusNotification()
                        result.success(true)
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        val isIgnoring = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && pm != null) {
                            pm.isIgnoringBatteryOptimizations(packageName)
                        } else {
                            true
                        }
                        result.success(isIgnoring)
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                // Open system battery optimization list without requesting the restricted
                                // REQUEST_IGNORE_BATTERY_OPTIMIZATIONS permission (Play Store policy safe).
                                val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            try {
                                val intent = Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.fromParts("package", packageName, null)
                                )
                                startActivity(intent)
                                result.success(true)
                            } catch (e2: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // 5. Native Google Calendar Intent / Web Bridge Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notteodo/calendar")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "addToCalendar" -> {
                        val title = call.argument<String>("title") ?: "Event"
                        val description = call.argument<String>("description")
                        val location = call.argument<String>("location")
                        val beginTimeMillis = call.argument<Number>("beginTimeMillis")?.toLong()
                        val endTimeMillis = call.argument<Number>("endTimeMillis")?.toLong()
                        val success = openCalendarEvent(title, description, location, beginTimeMillis, endTimeMillis)
                        result.success(success)
                    }
                    else -> result.notImplemented()
                }
            }

        // 6. On-Device Receipt OCR Scanner Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notteodo/scanner")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scanText" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.success("")
                            return@setMethodCallHandler
                        }
                        scanReceiptImageText(path, result)
                    }
                    else -> result.notImplemented()
                }
            }

        // 7. Native Android Paper Receipt Print / Save-as-PDF Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notteodo/printer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "printImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val jobName = call.argument<String>("jobName") ?: "NOTtEodo_Bill"
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                            if (bitmap == null) {
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            val printer = PrintHelper(this)
                            printer.scaleMode = PrintHelper.SCALE_MODE_FIT
                            printer.colorMode = PrintHelper.COLOR_MODE_MONOCHROME
                            printer.printBitmap(jobName, bitmap)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("PRINT_FAILED", e.message, null)
                        }
                    }
                    "playPrintSound" -> {
                        val durationMs = call.argument<Int>("durationMs") ?: 1850
                        playThermalPrintSound(durationMs)
                        result.success(true)
                    }
                    "stopPrintSound" -> {
                        stopThermalPrintSound()
                        result.success(true)
                    }
                    "playSendSound" -> {
                        playDispatchSendSound()
                        result.success(true)
                    }
                    "playScanSound" -> {
                        playLaserScanSound()
                        result.success(true)
                    }
                    "playCoinSound" -> {
                        playVaultCoinSound()
                        result.success(true)
                    }
                    "playStampSound" -> {
                        playPassportStampSound()
                        result.success(true)
                    }
                    "playSealSound" -> {
                        playWaxSealSound()
                        result.success(true)
                    }
                    "playCraftSound" -> {
                        playCraftSound(call.argument<String>("id") ?: "")
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // 8. Privacy-First Native Contact Picker Channel (uses ACTION_PICK, no READ_CONTACTS needed)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notteodo/contacts")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickContact" -> {
                        if (pendingContactResult != null) {
                            pendingContactResult?.success(null)
                            pendingContactResult = null
                        }
                        pendingContactResult = result
                        try {
                            val phoneIntent = Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI)
                            startActivityForResult(phoneIntent, PICK_CONTACT_REQ)
                        } catch (_: Exception) {
                            try {
                                val fallbackIntent = Intent(Intent.ACTION_PICK, ContactsContract.Contacts.CONTENT_URI)
                                startActivityForResult(fallbackIntent, PICK_CONTACT_REQ)
                            } catch (e: Exception) {
                                pendingContactResult = null
                                result.error("CONTACT_PICKER_UNAVAILABLE", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun scanReceiptImageText(path: String, result: MethodChannel.Result) {
        try {
            val file = java.io.File(path)
            if (!file.exists()) {
                result.success("")
                return
            }
            val image = InputImage.fromFilePath(this, Uri.fromFile(file))
            val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            recognizer.process(image)
                .addOnSuccessListener { visionText ->
                    // Reconstruct receipt rows by grouping lines whose vertical center sits on the same band.
                    val lines = visionText.textBlocks.flatMap { it.lines }
                    if (lines.isEmpty()) {
                        recognizer.close()
                        result.success(visionText.text)
                        return@addOnSuccessListener
                    }
                    data class RowLine(val top: Int, val bottom: Int, val left: Int, val text: String)
                    val sorted = lines.mapNotNull { line ->
                        val box = line.boundingBox ?: return@mapNotNull null
                        RowLine(box.top, box.bottom, box.left, line.text)
                    }.sortedWith(compareBy<RowLine> { it.top }.thenBy { it.left })

                    val groupedRows = mutableListOf<MutableList<RowLine>>()
                    for (item in sorted) {
                        val cy = (item.top + item.bottom) / 2.0
                        val targetRow = groupedRows.lastOrNull()?.let { prevRow ->
                            val avgCy = prevRow.map { (it.top + it.bottom) / 2.0 }.average()
                            val avgH = prevRow.map { (it.bottom - it.top).coerceAtLeast(12) }.average()
                            if (kotlin.math.abs(cy - avgCy) <= avgH * 0.65) prevRow else null
                        }
                        if (targetRow != null) {
                            targetRow.add(item)
                        } else {
                            groupedRows.add(mutableListOf(item))
                        }
                    }

                    val assembled = groupedRows.joinToString("\n") { row ->
                        row.sortedBy { it.left }.joinToString("   ") { it.text }
                    }
                    recognizer.close()
                    result.success(assembled)
                }
                .addOnFailureListener {
                    recognizer.close()
                    result.success("")
                }
        } catch (_: Exception) {
            result.success("")
        }
    }

    private fun showSystemNotification(id: Int, title: String, message: String, channelId: String) {
        NotificationReceiver.notify(this, id, title, message, channelId)
    }

    private fun scheduleSystemNotification(
        id: Int,
        title: String,
        message: String,
        triggerTimeMillis: Long,
        channelId: String,
        repeatDaily: Boolean,
        soundId: String? = null,
        target: String? = null,
        tag: String? = null
    ) {
        NotificationReceiver.createNotificationChannels(this)
        ReminderScheduler.schedule(this, id, title, message, triggerTimeMillis, channelId, repeatDaily, soundId, target, tag)
    }

    private fun cancelSystemNotification(id: Int) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(id)
        ReminderScheduler.cancel(this, id)
    }

    private fun cancelAllSystemNotifications() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancelAll()
        ReminderScheduler.cancelAll(this)
    }

    private fun openCalendarEvent(title: String, description: String?, location: String?, beginTimeMillis: Long?, endTimeMillis: Long?): Boolean {
        // 1. Try launching Google Calendar app directly with prefilled event details
        try {
            val gcalIntent = Intent(Intent.ACTION_INSERT).apply {
                `package` = "com.google.android.calendar"
                data = CalendarContract.Events.CONTENT_URI
                putExtra(CalendarContract.Events.TITLE, title)
                if (!description.isNullOrBlank()) putExtra(CalendarContract.Events.DESCRIPTION, description)
                if (!location.isNullOrBlank()) putExtra(CalendarContract.Events.EVENT_LOCATION, location)
                if (beginTimeMillis != null && beginTimeMillis > 0) {
                    putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, beginTimeMillis)
                }
                if (endTimeMillis != null && endTimeMillis > 0) {
                    putExtra(CalendarContract.EXTRA_EVENT_END_TIME, endTimeMillis)
                }
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            startActivity(gcalIntent)
            return true
        } catch (_: Exception) {}

        // 2. Try generic calendar provider insert intent
        try {
            val intent = Intent(Intent.ACTION_INSERT).apply {
                data = CalendarContract.Events.CONTENT_URI
                putExtra(CalendarContract.Events.TITLE, title)
                if (!description.isNullOrBlank()) putExtra(CalendarContract.Events.DESCRIPTION, description)
                if (!location.isNullOrBlank()) putExtra(CalendarContract.Events.EVENT_LOCATION, location)
                if (beginTimeMillis != null && beginTimeMillis > 0) {
                    putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, beginTimeMillis)
                }
                if (endTimeMillis != null && endTimeMillis > 0) {
                    putExtra(CalendarContract.EXTRA_EVENT_END_TIME, endTimeMillis)
                }
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            startActivity(intent)
            return true
        } catch (_: Exception) {}

        // 3. Try standard MIME type calendar intent
        try {
            val mimeIntent = Intent(Intent.ACTION_INSERT).apply {
                type = "vnd.android.cursor.item/event"
                putExtra(CalendarContract.Events.TITLE, title)
                if (!description.isNullOrBlank()) putExtra(CalendarContract.Events.DESCRIPTION, description)
                if (!location.isNullOrBlank()) putExtra(CalendarContract.Events.EVENT_LOCATION, location)
                if (beginTimeMillis != null && beginTimeMillis > 0) {
                    putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, beginTimeMillis)
                }
                if (endTimeMillis != null && endTimeMillis > 0) {
                    putExtra(CalendarContract.EXTRA_EVENT_END_TIME, endTimeMillis)
                }
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            startActivity(mimeIntent)
            return true
        } catch (_: Exception) {}

        // 4. Try ACTION_EDIT with MIME type
        try {
            val editIntent = Intent(Intent.ACTION_EDIT).apply {
                type = "vnd.android.cursor.item/event"
                putExtra(CalendarContract.Events.TITLE, title)
                if (!description.isNullOrBlank()) putExtra(CalendarContract.Events.DESCRIPTION, description)
                if (!location.isNullOrBlank()) putExtra(CalendarContract.Events.EVENT_LOCATION, location)
                if (beginTimeMillis != null && beginTimeMillis > 0) {
                    putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, beginTimeMillis)
                }
                if (endTimeMillis != null && endTimeMillis > 0) {
                    putExtra(CalendarContract.EXTRA_EVENT_END_TIME, endTimeMillis)
                }
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            startActivity(editIntent)
            return true
        } catch (_: Exception) {}

        // 5. Fallback: Modern Google Calendar web event creation URL (/calendar/u/0/r/eventedit)
        return try {
            val gcalUrl = buildGCalUrl(title, description, location, beginTimeMillis, endTimeMillis)
            val webIntent = Intent(Intent.ACTION_VIEW, Uri.parse(gcalUrl)).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            startActivity(webIntent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun buildGCalUrl(title: String, description: String?, location: String?, beginMillis: Long?, endMillis: Long?): String {
        val sdf = SimpleDateFormat("yyyyMMdd'T'HHmmss'Z'", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
        val start = if (beginMillis != null && beginMillis > 0) sdf.format(Date(beginMillis)) else sdf.format(Date())
        val end = if (endMillis != null && endMillis > 0) sdf.format(Date(endMillis)) else sdf.format(Date(System.currentTimeMillis() + 3600000))
        val encTitle = URLEncoder.encode(title, "UTF-8")
        val encDesc = if (!description.isNullOrBlank()) URLEncoder.encode(description, "UTF-8") else ""
        val encLoc = if (!location.isNullOrBlank()) URLEncoder.encode(location, "UTF-8") else ""
        return "https://calendar.google.com/calendar/u/0/r/eventedit?text=$encTitle&dates=$start/$end&details=$encDesc&location=$encLoc"
    }

    private fun startSpeechListening(result: MethodChannel.Result) {
        pendingSpeechResult = result
        // First try background on-device speech recognition.
        // If unsupported or fails, seamlessly fall back to system speech input activity.
        startBackgroundSpeechRecognizer(result)
    }

    private fun startSilentSpeechRecognition() {
        runOnUiThread {
            try {
                if (!SpeechRecognizer.isRecognitionAvailable(this)) return@runOnUiThread

                speechRecognizer?.destroy()
                speechRecognizer = SpeechRecognizer.createSpeechRecognizer(this)

                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault().toLanguageTag())
                    putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                }

                speechRecognizer?.setRecognitionListener(object : RecognitionListener {
                    override fun onReadyForSpeech(params: Bundle?) {}
                    override fun onBeginningOfSpeech() {}
                    override fun onRmsChanged(rmsdB: Float) {}
                    override fun onBufferReceived(buffer: ByteArray?) {}
                    override fun onEndOfSpeech() {}
                    override fun onError(error: Int) {}
                    override fun onResults(results: Bundle?) {
                        val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = matches?.firstOrNull()
                        if (!text.isNullOrEmpty()) {
                            latestSpeechTranscript = text
                            runOnUiThread {
                                flutterEngine?.dartExecutor?.binaryMessenger?.let {
                                    MethodChannel(it, "notteodo/voice_recorder")
                                        .invokeMethod("onPartialTranscript", mapOf("text" to text))
                                }
                            }
                        }
                    }
                    override fun onPartialResults(partialResults: Bundle?) {
                        val matches = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = matches?.firstOrNull()
                        if (!text.isNullOrEmpty()) {
                            latestSpeechTranscript = text
                            runOnUiThread {
                                flutterEngine?.dartExecutor?.binaryMessenger?.let {
                                    MethodChannel(it, "notteodo/voice_recorder")
                                        .invokeMethod("onPartialTranscript", mapOf("text" to text))
                                }
                            }
                        }
                    }
                    override fun onEvent(eventType: Int, params: Bundle?) {}
                })

                speechRecognizer?.startListening(intent)
            } catch (_: Exception) {}
        }
    }

    private fun startBackgroundSpeechRecognizer(result: MethodChannel.Result) {
        runOnUiThread {
            try {
                if (!SpeechRecognizer.isRecognitionAvailable(this)) {
                    fallbackToSpeechActivity(result)
                    return@runOnUiThread
                }

                speechRecognizer?.destroy()
                speechRecognizer = SpeechRecognizer.createSpeechRecognizer(this)

                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault().toLanguageTag())
                    putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
                    putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                }

                speechRecognizer?.setRecognitionListener(object : RecognitionListener {
                    override fun onReadyForSpeech(params: Bundle?) {}
                    override fun onBeginningOfSpeech() {}
                    override fun onRmsChanged(rmsdB: Float) {}
                    override fun onBufferReceived(buffer: ByteArray?) {}
                    override fun onEndOfSpeech() {}
                    override fun onError(error: Int) {
                        // Background recognizer failed (audio error, busy, offline, OEM restriction).
                        // Seamlessly fall back to native system speech input!
                        runOnUiThread {
                            fallbackToSpeechActivity(result)
                        }
                    }
                    override fun onResults(results: Bundle?) {
                        val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = matches?.firstOrNull()
                        try {
                            if (!text.isNullOrBlank()) {
                                latestSpeechTranscript = text
                                result.success(text)
                            } else {
                                fallbackToSpeechActivity(result)
                            }
                        } catch (_: Exception) {}
                    }
                    override fun onPartialResults(partialResults: Bundle?) {}
                    override fun onEvent(eventType: Int, params: Bundle?) {}
                })

                speechRecognizer?.startListening(intent)
            } catch (e: Exception) {
                fallbackToSpeechActivity(result)
            }
        }
    }

    private fun fallbackToSpeechActivity(result: MethodChannel.Result) {
        runOnUiThread {
            try {
                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault().toLanguageTag())
                    putExtra(RecognizerIntent.EXTRA_PROMPT, "Speak into NOTtEodo...")
                    putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                }
                pendingSpeechResult = result
                startActivityForResult(intent, SPEECH_ACTIVITY_REQ)
            } catch (e: Exception) {
                try {
                    result.success(null)
                } catch (_: Exception) {}
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        PlacesChannel.onActivityResult(this, requestCode)
        if (requestCode == SPEECH_ACTIVITY_REQ) {
            val res = pendingSpeechResult
            pendingSpeechResult = null
            if (resultCode == RESULT_OK && data != null) {
                val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                val text = matches?.firstOrNull()
                if (!text.isNullOrEmpty()) {
                    latestSpeechTranscript = text
                    runOnUiThread {
                        flutterEngine?.dartExecutor?.binaryMessenger?.let {
                            MethodChannel(it, "notteodo/voice_recorder")
                                .invokeMethod("onPartialTranscript", mapOf("text" to text))
                        }
                    }
                }
                res?.success(text)
            } else {
                res?.success(null)
            }
        } else if (requestCode == PICK_CONTACT_REQ) {
            val res = pendingContactResult
            pendingContactResult = null
            val uri = data?.data
            if (resultCode == RESULT_OK && uri != null) {
                try {
                    var name = ""
                    var phone = ""
                    contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val nameIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                            if (nameIdx >= 0) name = cursor.getString(nameIdx)?.trim() ?: ""
                            if (name.isEmpty()) {
                                val altIdx = cursor.getColumnIndex(ContactsContract.Contacts.DISPLAY_NAME)
                                if (altIdx >= 0) name = cursor.getString(altIdx)?.trim() ?: ""
                            }
                            val phoneIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                            if (phoneIdx >= 0) phone = cursor.getString(phoneIdx)?.trim() ?: ""
                        }
                    }
                    if (name.isNotEmpty() || phone.isNotEmpty()) {
                        res?.success(mapOf("name" to (if (name.isNotEmpty()) name else phone), "phone" to phone))
                    } else {
                        res?.success(null)
                    }
                } catch (_: Exception) {
                    res?.success(null)
                }
            } else {
                res?.success(null)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        PlacesChannel.onPermissionResult(this, requestCode)
        if (requestCode == RECORD_AUDIO_REQ) {
            val res = pendingSpeechResult
            pendingSpeechResult = null
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                if (res != null) startSpeechListening(res)
            } else {
                res?.success(null)
            }
        }
    }

    private fun playAestheticTone(soundId: String, isAlarm: Boolean, customPath: String? = null) {
        AestheticAudioSynthesizer.playAestheticTone(this, soundId, isAlarm, customPath)
    }

    private var focusLoopTrack: AudioTrack? = null
    private var focusLoopPlayer: android.media.MediaPlayer? = null

    private fun stopFocusLoop() {
        try {
            focusLoopTrack?.let {
                if (it.playState == AudioTrack.PLAYSTATE_PLAYING) it.stop()
                it.release()
            }
        } catch (_: Exception) {}
        focusLoopTrack = null

        try {
            focusLoopPlayer?.let {
                if (it.isPlaying) it.stop()
                it.release()
            }
        } catch (_: Exception) {}
        focusLoopPlayer = null
    }

    private fun startFocusLoop(soundId: String, customPath: String? = null, multiTrack: Map<String, Double>? = null) {
        stopFocusLoop()
        if (soundId == "none" || soundId == "mute") return

        thread(start = true, isDaemon = true) {
            try {
                if (!customPath.isNullOrEmpty()) {
                    val file = java.io.File(customPath)
                    if (file.exists()) {
                        focusLoopPlayer = android.media.MediaPlayer().apply {
                            setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_MEDIA)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                                    .build()
                            )
                            setDataSource(customPath)
                            isLooping = true
                            prepare()
                            start()
                        }
                        return@thread
                    }
                }

                // Native looping sound synthesis (seamless 3-second loop buffer with AudioTrack loop points)
                val sampleRate = 22050
                val durationSec = 3.0
                val numSamples = (sampleRate * durationSec).toInt()
                val samples = ShortArray(numSamples)

                val rainVol = multiTrack?.get("rain") ?: (if (soundId == "rain") 1.0 else 0.0)
                val zenVol = multiTrack?.get("zen_drone") ?: (if (soundId == "zen_drone") 1.0 else 0.0)
                val windVol = multiTrack?.get("forest_wind") ?: (if (soundId == "forest_wind") 1.0 else 0.0)
                val bowlVol = multiTrack?.get("singing_bowl") ?: (if (soundId == "singing_bowl") 1.0 else 0.0)
                val fireVol = multiTrack?.get("campfire") ?: (if (soundId == "campfire") 1.0 else 0.0)

                val random = java.util.Random(42)
                for (i in 0 until numSamples) {
                    val t = i.toDouble() / sampleRate

                    val rainNoise = (random.nextDouble() * 2.0 - 1.0) * 0.22
                    val rainDrop = if (random.nextDouble() < 0.003) sin(2.0 * PI * (800.0 + random.nextDouble() * 400.0) * t) * 0.15 else 0.0
                    val rainWave = (rainNoise + rainDrop) * rainVol

                    val zenWave = (0.45 * sin(2.0 * PI * 108.0 * t) +
                                   0.25 * sin(2.0 * PI * 216.0 * t) +
                                   0.12 * sin(2.0 * PI * 432.0 * t) +
                                   0.08 * sin(2.0 * PI * 54.0 * t)) * zenVol

                    val slowLfo = 0.5 + 0.5 * sin(2.0 * PI * 0.33 * t)
                    val breeze = (random.nextDouble() * 2.0 - 1.0) * 0.12 * slowLfo
                    val tone = sin(2.0 * PI * (196.0 + 20.0 * sin(2.0 * PI * 0.2 * t)) * t) * 0.18 * slowLfo
                    val windWave = (breeze + tone) * windVol

                    val beat = 0.7 + 0.3 * sin(2.0 * PI * 1.5 * t)
                    val bowlWave = ((0.55 * sin(2.0 * PI * 432.0 * t) + 0.25 * sin(2.0 * PI * 864.0 * t)) * beat) * bowlVol

                    val rumble = sin(2.0 * PI * 75.0 * t) * 0.15 + (random.nextDouble() * 2.0 - 1.0) * 0.08
                    val crackle = if (random.nextDouble() < 0.006) (random.nextDouble() * 2.0 - 1.0) * 0.55 else 0.0
                    val fireWave = (rumble + crackle) * fireVol

                    val rawWave = rainWave + zenWave + windWave + bowlWave + fireWave

                    val edgeSamples = (sampleRate * 0.05).toInt()
                    val window = if (i < edgeSamples) {
                        i.toDouble() / edgeSamples
                    } else if (i > numSamples - edgeSamples) {
                        (numSamples - i).toDouble() / edgeSamples
                    } else 1.0

                    val clamped = (rawWave * window).coerceIn(-1.0, 1.0)
                    samples[i] = (clamped * 24000.0).toInt().toShort()
                }

                val track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(samples.size * 2)
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()

                track.write(samples, 0, samples.size)
                track.setLoopPoints(0, numSamples, -1)
                track.play()
                focusLoopTrack = track
            } catch (_: Exception) {}
        }
    }

    private fun pauseFocusLoop() {
        try {
            focusLoopPlayer?.pause()
        } catch (_: Exception) {}
        try {
            if (focusLoopTrack?.playState == AudioTrack.PLAYSTATE_PLAYING) {
                focusLoopTrack?.pause()
            }
        } catch (_: Exception) {}
    }

    private fun resumeFocusLoop() {
        try {
            focusLoopPlayer?.start()
        } catch (_: Exception) {}
        try {
            if (focusLoopTrack?.playState == AudioTrack.PLAYSTATE_PAUSED) {
                focusLoopTrack?.play()
            }
        } catch (_: Exception) {}
    }

    fun onFocusActionReceived(action: String) {
        runOnUiThread {
            when (action) {
                "pause" -> pauseFocusLoop()
                "resume" -> resumeFocusLoop()
                "stop" -> {
                    stopFocusLoop()
                    cancelFocusNotification()
                }
            }
            focusActionChannel?.invokeMethod("onFocusAction", mapOf("action" to action))
        }
    }

    private fun updateFocusNotification(
        soundTitle: String,
        remainingFormatted: String,
        isRunning: Boolean,
        totalSeconds: Int,
        remainingSeconds: Int
    ) {
        try {
            val openIntent = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val contentPendingIntent = PendingIntent.getActivity(
                this,
                FOCUS_NOTIFICATION_ID,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val pauseIntent = Intent(this, NotificationReceiver::class.java).apply {
                action = NotificationReceiver.ACTION_FOCUS_PAUSE
            }
            val pausePending = PendingIntent.getBroadcast(
                this,
                8801,
                pauseIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val resumeIntent = Intent(this, NotificationReceiver::class.java).apply {
                action = NotificationReceiver.ACTION_FOCUS_RESUME
            }
            val resumePending = PendingIntent.getBroadcast(
                this,
                8802,
                resumeIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val stopIntent = Intent(this, NotificationReceiver::class.java).apply {
                action = NotificationReceiver.ACTION_FOCUS_STOP
            }
            val stopPending = PendingIntent.getBroadcast(
                this,
                8803,
                stopIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val extendIntent = Intent(this, NotificationReceiver::class.java).apply {
                action = NotificationReceiver.ACTION_FOCUS_EXTEND
            }
            val extendPending = PendingIntent.getBroadcast(
                this,
                8804,
                extendIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val soundLabel = if (soundTitle.isNotEmpty() && soundTitle != "none" && soundTitle != "Silent Focus") {
                "🎧 $soundTitle"
            } else {
                "🕯️ Silent sanctuary focus"
            }

            val builder = NotificationCompat.Builder(this, NotificationReceiver.CHANNEL_FOCUS)
                .setSmallIcon(R.drawable.ic_stat_notteodo)
                .setColor(0xFFD0485A.toInt())
                .setLargeIcon(NotificationReceiver.createAppLogoLargeIcon(this, "⚡"))
                .setContentTitle(if (isRunning) "Focus Session · $remainingFormatted remaining" else "Focus Paused · $remainingFormatted")
                .setContentText(soundLabel)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setOngoing(isRunning)
                .setOnlyAlertOnce(true)
                .setProgress(totalSeconds, totalSeconds - remainingSeconds, false)
                .setContentIntent(contentPendingIntent)

            if (isRunning) {
                builder.addAction(android.R.drawable.ic_media_pause, "Pause", pausePending)
            } else {
                builder.addAction(android.R.drawable.ic_media_play, "Resume", resumePending)
            }
            builder.addAction(android.R.drawable.ic_input_add, "+5m", extendPending)
            builder.addAction(android.R.drawable.ic_menu_close_clear_cancel, "Stop", stopPending)

            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.notify(FOCUS_NOTIFICATION_ID, builder.build())
        } catch (_: Exception) {}
    }

    private fun cancelFocusNotification() {
        try {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(FOCUS_NOTIFICATION_ID)
        } catch (_: Exception) {}
    }

    private fun stopThermalPrintSound() {
        try {
            printFxTrack?.let {
                if (it.playState == AudioTrack.PLAYSTATE_PLAYING) it.stop()
                it.release()
            }
        } catch (_: Exception) {}
        printFxTrack = null
    }

    /// Synthesizes a multi-layered POS thermal printer soundtrack:
    /// line-by-line stepper motor buzz + thermal dot-head crackle + final guillotine paper tear.
    private fun playThermalPrintSound(durationMs: Int) {
        stopThermalPrintSound()
        thread {
            try {
                val sampleRate = 44100
                val clampedMs = durationMs.coerceIn(700, 3500)
                val totalSamples = (sampleRate * clampedMs) / 1000
                val samples = ShortArray(totalSamples)
                val printPhaseEnd = (totalSamples * 0.84).toInt()
                val tearStart = (totalSamples * 0.865).toInt()
                val tearEnd = (totalSamples * 0.965).toInt()
                val clackStart = (totalSamples * 0.962).toInt()

                var rng = 0x5A179B31L
                var lpNoise = 0.0
                var prevRawNoise = 0.0
                val stepPeriodSamples = (sampleRate * 0.108).toInt().coerceAtLeast(1800)

                for (i in 0 until totalSamples) {
                    val t = i.toDouble() / sampleRate
                    rng = (rng * 1664525L + 1013904223L) and 0xFFFFFFFFL
                    val rawNoise = ((rng shr 16).toInt() / 32768.0) - 1.0
                    val hpNoise = rawNoise - prevRawNoise
                    prevRawNoise = rawNoise
                    lpNoise = lpNoise * 0.65 + hpNoise * 0.35

                    var v = 0.0
                    if (i < printPhaseEnd) {
                        val stepIndex = i / stepPeriodSamples
                        val posInStep = i % stepPeriodSamples
                        val stepNorm = posInStep.toDouble() / stepPeriodSamples

                        // 68% active print line burst + 32% micro stepper pause per line
                        if (stepNorm < 0.68) {
                            val localEnv = sin((stepNorm / 0.68) * PI)
                            // Slight mechanical jitter per line so each line sounds distinct
                            val stepperHz = 278.0 + ((stepIndex * 37) % 44)
                            val dotHz = 1120.0 + ((stepIndex * 193) % 480)
                            val carriageSub = 0.5 + 0.5 * sin(2.0 * PI * 48.0 * t)

                            val stepperWave = (
                                sin(2.0 * PI * stepperHz * t) * 0.55 +
                                    sin(2.0 * PI * (stepperHz * 2.0) * t) * 0.28 +
                                    sin(2.0 * PI * (stepperHz * 3.0) * t) * 0.17
                                ).coerceIn(-0.85, 0.85)
                            val thermalTick = sin(2.0 * PI * dotHz * t) * 0.22 + lpNoise * 0.62
                            v = (stepperWave * 0.48 + thermalTick * 0.52) * localEnv * (0.65 + 0.35 * carriageSub)
                        } else {
                            // Quiet roller coast click
                            v = lpNoise * 0.04
                        }

                        // Gentle overall fade in
                        val startFade = (i / (sampleRate * 0.035)).coerceAtMost(1.0)
                        v *= startFade
                    } else if (i in tearStart until tearEnd) {
                        // Crisp serrated paper tear rip
                        val p = (i - tearStart).toDouble() / (tearEnd - tearStart).coerceAtLeast(1)
                        val zipFreq = 480.0 + p * 3400.0
                        val env = sin(p * PI)
                        val serration = 0.55 + 0.45 * sin(2.0 * PI * 72.0 * p)
                        v = (hpNoise * 0.72 + sin(2.0 * PI * zipFreq * t) * 0.28) * env * serration * 1.1
                    } else if (i >= clackStart) {
                        // Guillotine cutter latch clack
                        val dt = (i - clackStart).toDouble() / sampleRate
                        val env = exp(-dt * 75.0)
                        val body = sin(2.0 * PI * 190.0 * dt) * 0.65 + sin(2.0 * PI * 540.0 * dt) * 0.35 + hpNoise * 0.45
                        v = body * env * 1.15
                    }

                    val s = (v.coerceIn(-1.0, 1.0) * 18500.0).toInt().coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                    samples[i] = s.toShort()
                }

                val track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(samples.size * 2)
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()

                track.write(samples, 0, samples.size)
                printFxTrack = track
                track.play()
            } catch (_: Exception) {}
        }
    }

    /// Synthesizes an airy upward whoosh + crisp two-note glassy dispatch chime when sending/sharing.
    private fun playDispatchSendSound() {
        thread {
            try {
                val sampleRate = 44100
                val totalSamples = (sampleRate * 0.36).toInt()
                val samples = ShortArray(totalSamples)
                var rng = 0x2F418C19L
                var prev = 0.0

                for (i in 0 until totalSamples) {
                    val t = i.toDouble() / sampleRate
                    rng = (rng * 1664525L + 1013904223L) and 0xFFFFFFFFL
                    val noise = (((rng shr 16).toInt() / 32768.0) - 1.0)
                    val hp = noise - prev
                    prev = noise

                    // Soft airy launch whoosh (0..180ms)
                    val whooshEnv = if (t < 0.18) sin((t / 0.18) * PI) * 0.24 else 0.0
                    // Two ascending crisp confirmation bells
                    val note1 = sin(2.0 * PI * 587.33 * t) * exp(-t * 14.0) * 0.42
                    val note2 = if (t >= 0.085) {
                        val dt = t - 0.085
                        sin(2.0 * PI * 880.0 * dt) * exp(-dt * 12.0) * 0.48
                    } else 0.0

                    val v = (hp * whooshEnv + note1 + note2).coerceIn(-1.0, 1.0)
                    samples[i] = (v * 16000.0).toInt().coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()).toShort()
                }

                val track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(samples.size * 2)
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()

                track.write(samples, 0, samples.size)
                track.play()
                Thread.sleep(420)
                try {
                    track.stop()
                    track.release()
                } catch (_: Exception) {}
            } catch (_: Exception) {}
        }
    }

    private fun playSynthesizedPcm(durationMs: Int, generator: (sampleIndex: Int, t: Double, sampleRate: Int) -> Double) {
        thread {
            try {
                val sampleRate = 44100
                val totalSamples = (sampleRate * durationMs) / 1000
                val samples = ShortArray(totalSamples)
                for (i in 0 until totalSamples) {
                    val v = generator(i, i.toDouble() / sampleRate, sampleRate).coerceIn(-1.0, 1.0)
                    samples[i] = (v * 16500.0).toInt().coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()).toShort()
                }
                val track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(samples.size * 2)
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()
                track.write(samples, 0, samples.size)
                track.play()
                Thread.sleep((durationMs + 60).toLong())
                try {
                    track.stop()
                    track.release()
                } catch (_: Exception) {}
            } catch (_: Exception) {}
        }
    }

    /// Optical scanner laser sweep + crisp dual confirmation pip.
    private fun playLaserScanSound() {
        playSynthesizedPcm(380) { _, t, _ ->
            val sweepFreq = 680.0 + (t / 0.22).coerceAtMost(1.0) * 860.0
            val beam = if (t < 0.22) sin(2.0 * PI * sweepFreq * t) * sin((t / 0.22) * PI) * 0.35 else 0.0
            val pip = if (t >= 0.22) sin(2.0 * PI * 1567.98 * (t - 0.22)) * exp(-(t - 0.22) * 28.0) * 0.55 else 0.0
            beam + pip
        }
    }

    /// Crisp metallic coin drop clink + solid ledger settle.
    private fun playVaultCoinSound() {
        playSynthesizedPcm(460) { _, t, _ ->
            val ring1 = sin(2.0 * PI * 2093.0 * t) * exp(-t * 16.0) * 0.42
            val ring2 = if (t >= 0.065) {
                val dt = t - 0.065
                (sin(2.0 * PI * 2793.8 * dt) * 0.48 + sin(2.0 * PI * 4186.0 * dt) * 0.22) * exp(-dt * 12.0)
            } else 0.0
            val thud = sin(2.0 * PI * 130.0 * t) * exp(-t * 32.0) * 0.3
            ring1 + ring2 + thud
        }
    }

    /// Customs ink stamp thud + tactile pad bounce.
    private fun playPassportStampSound() {
        var rng = 0x7A21C09BL
        playSynthesizedPcm(260) { _, t, _ ->
            rng = (rng * 1664525L + 1013904223L) and 0xFFFFFFFFL
            val noise = ((rng shr 16).toInt() / 32768.0) - 1.0
            val slam = sin(2.0 * PI * (128.0 - t * 220.0).coerceAtLeast(45.0) * t) * exp(-t * 34.0) * 0.85
            val crisp = noise * exp(-t * 58.0) * 0.35
            val bounce = if (t >= 0.09) sin(2.0 * PI * 320.0 * (t - 0.09)) * exp(-(t - 0.09) * 45.0) * 0.32 else 0.0
            slam + crisp + bounce
        }
    }

    /// Warm brass signet press chime + subtle mechanical vault latch.
    private fun playWaxSealSound() {
        playSynthesizedPcm(440) { _, t, _ ->
            val bell1 = sin(2.0 * PI * 440.0 * t) * exp(-t * 11.0) * 0.42
            val bell2 = if (t >= 0.07) {
                val dt = t - 0.07
                sin(2.0 * PI * 659.25 * dt) * exp(-dt * 10.0) * 0.45
            } else 0.0
            val latch = sin(2.0 * PI * 180.0 * t) * exp(-t * 48.0) * 0.28
            bell1 + bell2 + latch
        }
    }

    /// Short synthesized foley for the craft flourishes (ink, paper, wood, brass).
    private fun playCraftSound(id: String) {
        var rng = (id.hashCode().toLong() and 0xFFFFFFFFL) or 1L
        fun noise(): Double {
            rng = (rng * 1664525L + 1013904223L) and 0xFFFFFFFFL
            return ((rng shr 16).toInt() / 32768.0) - 1.0
        }
        fun tone(f: Double, t: Double, decay: Double) = sin(2.0 * PI * f * t) * exp(-t * decay)
        fun after(t: Double, at: Double, body: (Double) -> Double) = if (t >= at) body(t - at) else 0.0

        when (id) {
            // Nib scratch then a soft lift.
            "tick" -> playSynthesizedPcm(200) { _, t, _ ->
                val scratch = noise() * (if (t < 0.12) sin(t / 0.12 * PI) else 0.0) * 0.22
                scratch + after(t, 0.11) { tone(1320.0, it, 40.0) * 0.18 }
            }
            // Rubber stamp: low slam, crisp pad, little bounce.
            "stamp" -> playSynthesizedPcm(280) { _, t, _ ->
                tone((120.0 - t * 200.0).coerceAtLeast(45.0), t, 30.0) * 0.85 + noise() * exp(-t * 60.0) * 0.32 +
                    after(t, 0.1) { tone(300.0, it, 45.0) * 0.28 }
            }
            // Adhesive peel: rising crackle then a flutter.
            "peel" -> playSynthesizedPcm(380) { _, t, _ ->
                val crackle = if (t < 0.22) noise() * (t / 0.22) * 0.3 * (if (noise() > 0.6) 1.0 else 0.35) else 0.0
                crackle + after(t, 0.22) { noise() * exp(-it * 18.0) * 0.12 * (0.5 + 0.5 * sin(2.0 * PI * 26.0 * it)) }
            }
            // Paper tear along perforations.
            "tear" -> playSynthesizedPcm(360) { _, t, _ ->
                val env = if (t < 0.28) sin(t / 0.28 * PI) else 0.0
                noise() * env * 0.36 * (0.6 + 0.4 * sin(2.0 * PI * 90.0 * t))
            }
            // Paper card landing.
            "thud" -> playSynthesizedPcm(260) { _, t, _ ->
                val whoosh = if (t < 0.16) noise() * sin(t / 0.16 * PI) * 0.14 else 0.0
                whoosh + after(t, 0.16) { tone(95.0, it, 28.0) * 0.6 + noise() * exp(-it * 70.0) * 0.18 }
            }
            // Four typewriter key strikes and the carriage bell.
            "typewriter" -> playSynthesizedPcm(900) { _, t, _ ->
                var v = 0.0
                for (k in 0 until 4) v += after(t, k * 0.11) { noise() * exp(-it * 90.0) * 0.4 + tone(180.0, it, 60.0) * 0.3 }
                v + after(t, 0.56) { tone(2093.0, it, 7.0) * 0.32 + tone(4186.0, it, 11.0) * 0.12 }
            }
            // Manila folder slide.
            "folder" -> playSynthesizedPcm(320) { _, t, _ ->
                val slide = if (t < 0.24) noise() * sin(t / 0.24 * PI) * 0.18 else 0.0
                slide + after(t, 0.24) { tone(140.0, it, 40.0) * 0.4 }
            }
            // Push-pin into cork.
            "pin" -> playSynthesizedPcm(220) { _, t, _ ->
                tone(900.0, t, 70.0) * 0.25 + after(t, 0.03) { tone(160.0, it, 35.0) * 0.5 + noise() * exp(-it * 80.0) * 0.2 }
            }
            // Soft rising chime for growth; brighter for a bloom.
            "sprout", "bloom" -> {
                val notes = if (id == "bloom") doubleArrayOf(523.25, 659.25, 783.99, 1046.5) else doubleArrayOf(587.33, 880.0)
                playSynthesizedPcm(if (id == "bloom") 820 else 460) { _, t, _ ->
                    var v = 0.0
                    for ((i, f) in notes.withIndex()) v += after(t, i * 0.09) { tone(f, it, 6.5) * 0.24 }
                    v
                }
            }
            // Hole punch: spring clunk and the chad falling.
            "punch" -> playSynthesizedPcm(300) { _, t, _ ->
                tone(210.0, t, 38.0) * 0.55 + noise() * exp(-t * 90.0) * 0.3 + after(t, 0.2) { tone(2400.0, it, 60.0) * 0.08 }
            }
            // Wooden abacus bead click.
            "bead" -> playSynthesizedPcm(180) { _, t, _ ->
                tone(1150.0, t, 55.0) * 0.4 + tone(1720.0, t, 70.0) * 0.2 + noise() * exp(-t * 140.0) * 0.15
            }
            // Instant camera shutter and the print feeding out.
            "shutter" -> playSynthesizedPcm(620) { _, t, _ ->
                val click = noise() * exp(-t * 120.0) * 0.45 + after(t, 0.05) { noise() * exp(-it * 120.0) * 0.3 }
                val motor = if (t in 0.12..0.5) sin(2.0 * PI * 140.0 * t) * 0.12 * (0.6 + 0.4 * noise()) else 0.0
                click + motor
            }
            // Washi tape pulled off the roll.
            "tape" -> playSynthesizedPcm(340) { _, t, _ ->
                val env = if (t < 0.3) sin(t / 0.3 * PI) else 0.0
                noise() * env * 0.24 * (0.5 + 0.5 * sin(2.0 * PI * 140.0 * t))
            }
            // Book closing on a pressed leaf.
            "page" -> playSynthesizedPcm(420) { _, t, _ ->
                val riffle = if (t < 0.24) noise() * sin(t / 0.24 * PI) * 0.16 else 0.0
                riffle + after(t, 0.24) { tone(82.0, it, 22.0) * 0.55 + noise() * exp(-it * 60.0) * 0.12 }
            }
            // Watercolour bloom: a soft airy swell.
            "blot" -> playSynthesizedPcm(520) { _, t, _ ->
                noise() * sin(t / 0.52 * PI) * 0.08 + tone(392.0, t, 5.0) * 0.12 + tone(587.33, t, 6.0) * 0.08
            }
            // Coins into a glass jar.
            "jar" -> playSynthesizedPcm(620) { _, t, _ ->
                var v = 0.0
                for ((i, f) in doubleArrayOf(2637.0, 3135.96, 2349.3).withIndex()) {
                    v += after(t, 0.07 + i * 0.12) { tone(f, it, 14.0) * 0.3 + tone(f * 1.5, it, 20.0) * 0.12 }
                }
                v + tone(1760.0, t, 9.0) * 0.06
            }
            // Gauge needle swing and a warning tick.
            "gauge" -> playSynthesizedPcm(520) { _, t, _ ->
                val sweep = if (t < 0.3) sin(2.0 * PI * (220.0 + t * 500.0) * t) * 0.12 else 0.0
                sweep + after(t, 0.3) { tone(880.0, it, 30.0) * 0.32 } + after(t, 0.42) { tone(880.0, it, 30.0) * 0.26 }
            }
            // Paper shredder motor grind.
            "shred" -> playSynthesizedPcm(760) { _, t, _ ->
                val env = if (t < 0.7) minOf(1.0, t / 0.05) * minOf(1.0, (0.7 - t) / 0.1) else 0.0
                (sin(2.0 * PI * 110.0 * t) * 0.2 + noise() * 0.26 * (0.5 + 0.5 * sin(2.0 * PI * 38.0 * t))) * env
            }
            // Canvas tote rustle and settle.
            "rustle" -> playSynthesizedPcm(340) { _, t, _ ->
                val env = if (t < 0.22) sin(t / 0.22 * PI) else 0.0
                noise() * env * 0.18 + after(t, 0.2) { tone(120.0, it, 35.0) * 0.3 }
            }
            // Hanger on a rail: metal clink with a faint wobble.
            "hanger" -> playSynthesizedPcm(520) { _, t, _ ->
                tone(1480.0, t, 9.0) * 0.22 * (0.8 + 0.2 * sin(2.0 * PI * 7.0 * t)) + tone(2217.0, t, 14.0) * 0.1 + noise() * exp(-t * 110.0) * 0.2
            }
            // Paper crumple and the toss into the basket.
            "crumple" -> playSynthesizedPcm(640) { _, t, _ ->
                val crinkle = if (t < 0.3) noise() * 0.3 * (if (noise() > 0.3) 1.0 else 0.25) * sin(t / 0.3 * PI) else 0.0
                crinkle + after(t, 0.52) { tone(150.0, it, 30.0) * 0.35 + noise() * exp(-it * 70.0) * 0.12 }
            }
            // Smoothing paper back out.
            "uncrumple" -> playSynthesizedPcm(420) { _, t, _ ->
                val env = if (t < 0.3) sin(t / 0.3 * PI) else 0.0
                noise() * env * 0.16 + after(t, 0.28) { tone(1046.5, it, 14.0) * 0.16 }
            }
            // Envelope in the postbox and the flag flipping up.
            "mail" -> playSynthesizedPcm(560) { _, t, _ ->
                val slide = if (t < 0.2) noise() * sin(t / 0.2 * PI) * 0.16 else 0.0
                slide + after(t, 0.2) { tone(170.0, it, 30.0) * 0.4 } + after(t, 0.38) { tone(1318.5, it, 22.0) * 0.26 }
            }
            // Brass padlock shackle springing open.
            "unlock" -> playSynthesizedPcm(320) { _, t, _ ->
                tone(1900.0, t, 50.0) * 0.3 + noise() * exp(-t * 130.0) * 0.3 + after(t, 0.08) { tone(620.0, it, 26.0) * 0.32 }
            }
            // Safe dial ratchet then the bolt.
            "dial" -> playSynthesizedPcm(700) { _, t, _ ->
                var v = 0.0
                for (k in 0 until 8) v += after(t, k * 0.05) { tone(2600.0, it, 160.0) * 0.18 + noise() * exp(-it * 200.0) * 0.12 }
                v + after(t, 0.48) { tone(110.0, it, 18.0) * 0.55 + tone(440.0, it, 30.0) * 0.18 }
            }
            // Library date stamp with a felt pad.
            "card" -> playSynthesizedPcm(320) { _, t, _ ->
                tone(160.0, t, 34.0) * 0.6 + noise() * exp(-t * 70.0) * 0.25 + after(t, 0.14) { tone(784.0, it, 20.0) * 0.18 }
            }
            // Flip-book riffle.
            "flip" -> playSynthesizedPcm(520) { _, t, _ ->
                noise() * 0.2 * (0.5 + 0.5 * sin(2.0 * PI * 24.0 * t)).let { it * it } * sin(t / 0.52 * PI)
            }
            else -> {}
        }
    }

    override fun onDestroy() {
        if (instance == this) instance = null
        stopThermalPrintSound()
        stopFocusLoop()
        cancelFocusNotification()
        speechRecognizer?.destroy()
        speechRecognizer = null
        super.onDestroy()
    }
}
