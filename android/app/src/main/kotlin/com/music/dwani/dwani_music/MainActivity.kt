package com.music.dwani.dwani_music

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.audiofx.AudioEffect
import android.media.audiofx.Virtualizer
import android.media.audiofx.Visualizer
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.webkit.CookieManager
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sqrt

class MainActivity : AudioServiceActivity(), SensorEventListener {
    companion object {
        private const val COOKIE_CHANNEL = "com.music.dwani.dwani_music/ytm_cookies"
        private const val SYSTEM_EQ_CHANNEL = "com.music.dwani.dwani_music/system_eq"
        private const val SPATIAL_AUDIO_CHANNEL =
            "com.music.dwani.dwani_music/spatial_audio"
        private const val LIQUID_GLASS_CHANNEL = "com.music.dwani.dwani_music/liquid_glass"
        private const val BACKGROUND_AUDIO_CHANNEL = "com.music.dwani.dwani_music/background_audio"
        private const val SHAKE_CHANNEL = "com.music.dwani.dwani_music/shake_detector"
        private const val VISUALIZER_CHANNEL = "com.music.dwani.dwani_music/visualizer"
        private const val APP_UPDATER_CHANNEL = "com.music.dwani.dwani_music/app_updater"
        private const val WAKE_ALARM_CHANNEL = "com.music.dwani.dwani_music/wake_alarm"
        private const val UPDATE_NOTIFICATION_CHANNEL_ID = "dwani_app_updates"
        private const val UPDATE_PROGRESS_CHANNEL_ID = "dwani_app_updates_progress"
        private const val UPDATE_NOTIFICATION_ID = 4901
        private const val EXTRA_OPEN_UPDATE_SHEET =
            "com.music.dwani.dwani_music.OPEN_UPDATE_SHEET"
        private const val EQ_PANEL_REQUEST = 4202
        private const val NOTIFICATION_PERMISSION_REQUEST = 4203
        private const val RECORD_AUDIO_PERMISSION_REQUEST = 4204
    }

    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private var pendingRecordAudioPermissionResult: MethodChannel.Result? = null

    private var visualizerChannel: MethodChannel? = null
    private var audioVisualizer: Visualizer? = null
    private var visualizerSessionId: Int = 0
    private var visualizerRequested: Boolean = false
    private var visualizerBassAvg: Double = 0.08
    private var visualizerBeatEnv: Double = 0.0

    // Spatial / 3D audio: one native Virtualizer per player audio
    // session (main player + crossfade incoming player each have
    // their own session), keyed by session id.
    private val virtualizers = mutableMapOf<Int, Virtualizer>()

    private var shakeChannel: MethodChannel? = null
    private var widgetChannel: MethodChannel? = null
    private var updaterChannel: MethodChannel? = null
    private var wakeAlarmChannel: MethodChannel? = null
    private var pendingOpenUpdateSheet: Boolean = false
    private var sensorManager: SensorManager? = null
    private var accelerometer: Sensor? = null
    private var shakeEnabled: Boolean = false
    private var shakeThresholdG: Double = 2.15
    private var shakeRegistered: Boolean = false
    private var isResumedState: Boolean = false
    private var lastShakePeakMs: Long = 0L
    private var shakePeakCount: Int = 0
    private var lastShakeTriggerMs: Long = 0L

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, COOKIE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCookies" -> {
                        val url = call.argument<String>("url") ?: "https://music.youtube.com"
                        val cookieManager = CookieManager.getInstance()
                        cookieManager.flush()
                        val primaryCookies = cookieManager.getCookie(url) ?: ""
                        val rootDomainUrl = if (url.contains("jiosaavn.com", ignoreCase = true)) {
                            "https://.jiosaavn.com"
                        } else {
                            "https://.youtube.com"
                        }
                        val rootCookies = cookieManager.getCookie(rootDomainUrl) ?: ""
                        val merged = mergeCookies(primaryCookies, rootCookies)
                        result.success(merged)
                    }
                    "clearCookies" -> {
                        val cookieManager = CookieManager.getInstance()
                        cookieManager.removeAllCookies {
                            cookieManager.flush()
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SYSTEM_EQ_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isSystemEqAvailable" -> {
                        val eqIntent = Intent(AudioEffect.ACTION_DISPLAY_AUDIO_EFFECT_CONTROL_PANEL)
                        result.success(eqIntent.resolveActivity(packageManager) != null)
                    }
                    "openSystemEq" -> {
                        val sessionId = call.argument<Int>("audioSessionId")
                        val eqIntent = Intent(AudioEffect.ACTION_DISPLAY_AUDIO_EFFECT_CONTROL_PANEL).apply {
                            putExtra(AudioEffect.EXTRA_PACKAGE_NAME, packageName)
                            putExtra(AudioEffect.EXTRA_CONTENT_TYPE, AudioEffect.CONTENT_TYPE_MUSIC)
                            if ((sessionId != null) && (sessionId > 0)) {
                                putExtra(AudioEffect.EXTRA_AUDIO_SESSION, sessionId)
                            }
                        }
                        val openedSystemEq = try {
                            if (eqIntent.resolveActivity(packageManager) != null) {
                                @Suppress("DEPRECATION")
                                startActivityForResult(eqIntent, EQ_PANEL_REQUEST)
                                true
                            } else {
                                false
                            }
                        } catch (_: Throwable) {
                            false
                        }
                        if (openedSystemEq) {
                            result.success(mapOf("opened" to true, "isSystemEq" to true))
                        } else {
                            val soundIntent = Intent(Settings.ACTION_SOUND_SETTINGS)
                            val openedFallback = try {
                                if (soundIntent.resolveActivity(packageManager) != null) {
                                    startActivity(soundIntent)
                                    true
                                } else {
                                    false
                                }
                            } catch (_: Throwable) {
                                false
                            }
                            result.success(mapOf("opened" to openedFallback, "isSystemEq" to false))
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SPATIAL_AUDIO_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setVirtualizer" -> {
                        val sessionId = call.argument<Int>("audioSessionId") ?: 0
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val strength = (call.argument<Int>("strength") ?: 0)
                            .coerceIn(0, 1000)
                        result.success(
                            mapOf(
                                "active" to setVirtualizer(sessionId, enabled, strength),
                            ),
                        )
                    }
                    "releaseVirtualizer" -> {
                        val sessionId = call.argument<Int>("audioSessionId") ?: 0
                        releaseVirtualizer(sessionId)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LIQUID_GLASS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSupportInfo" -> {
                        result.success(
                            mapOf(
                                "supported" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S),
                                "sdkInt" to Build.VERSION.SDK_INT,
                            ),
                        )
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BACKGROUND_AUDIO_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasNotificationPermission" -> {
                        result.success(hasPostNotificationPermission())
                    }
                    "requestNotificationPermission" -> {
                        if (hasPostNotificationPermission()) {
                            result.success(true)
                        } else if (pendingNotificationPermissionResult != null) {
                            result.success(false)
                        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            pendingNotificationPermissionResult = result
                            requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                NOTIFICATION_PERMISSION_REQUEST,
                            )
                        } else {
                            result.success(true)
                        }
                    }
                    "setBackgroundPlayEnabled" -> {
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        accelerometer = sensorManager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        val shakeMethodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SHAKE_CHANNEL,
        )
        shakeChannel = shakeMethodChannel
        shakeMethodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> {
                    result.success(accelerometer != null)
                }
                "setConfig" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val thresholdG = call.argument<Double>("thresholdG") ?: 2.15
                    shakeEnabled = enabled
                    shakeThresholdG = thresholdG.coerceIn(1.3, 4.0)
                    shakePeakCount = 0
                    lastShakePeakMs = 0L
                    syncShakeSensorRegistration()
                    result.success(accelerometer != null)
                }
                else -> result.notImplemented()
            }
        }

        val visChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            VISUALIZER_CHANNEL,
        )
        visualizerChannel = visChannel
        visChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> {
                    result.success(hasRecordAudioPermission())
                }
                "requestPermission" -> {
                    if (hasRecordAudioPermission()) {
                        result.success(true)
                    } else if (pendingRecordAudioPermissionResult != null) {
                        result.success(false)
                    } else {
                        pendingRecordAudioPermissionResult = result
                        requestPermissions(
                            arrayOf(Manifest.permission.RECORD_AUDIO),
                            RECORD_AUDIO_PERMISSION_REQUEST,
                        )
                    }
                }
                "start" -> {
                    val sessionId = call.argument<Int>("audioSessionId") ?: 0
                    visualizerRequested = true
                    visualizerSessionId = sessionId
                    if (!hasRecordAudioPermission()) {
                        result.success(mapOf("active" to false, "needsPermission" to true))
                    } else {
                        val started = startNativeVisualizer(sessionId)
                        result.success(mapOf("active" to started, "needsPermission" to false))
                    }
                }
                "stop" -> {
                    visualizerRequested = false
                    stopNativeVisualizer()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        val appWidgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DwaniWidgetBridge.CHANNEL_NAME,
        )
        widgetChannel = appWidgetChannel
        DwaniWidgetBridge.attach(appWidgetChannel)
        appWidgetChannel.setMethodCallHandler { call, result ->
            DwaniWidgetBridge.handleMethodCall(this, call, result)
        }


        val wakeAlarmMethodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WAKE_ALARM_CHANNEL,
        )
        wakeAlarmChannel = wakeAlarmMethodChannel
        wakeAlarmMethodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "schedule" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    WakeAlarmScheduler.saveSpec(
                        this,
                        enabled = enabled,
                        hour = call.argument<Int>("hour") ?: 7,
                        minute = call.argument<Int>("minute") ?: 0,
                        repeatDays = call.argument<List<Int>>("repeatDays")
                            ?: emptyList(),
                        snoozeMinutes = call.argument<Int>("snoozeMinutes") ?: 5,
                        title = call.argument<String>("title") ?: "Wake up",
                        body = call.argument<String>("body") ?: "",
                    )
                    if (enabled) {
                        WakeAlarmScheduler.scheduleNext(this)
                    } else {
                        WakeAlarmScheduler.cancel(this)
                    }
                    result.success(WakeAlarmScheduler.status(this))
                }
                "cancel" -> {
                    WakeAlarmScheduler.cancel(this)
                    result.success(true)
                }
                "snooze" -> {
                    WakeAlarmScheduler.snooze(
                        this,
                        call.argument<Int>("minutes") ?: 5,
                    )
                    result.success(true)
                }
                "acknowledge" -> {
                    val triggerMs = (call.argument<Number>("triggerAtMs")
                        ?.toLong()) ?: 0L
                    WakeAlarmScheduler.acknowledge(this, triggerMs)
                    result.success(true)
                }
                "consumePending" -> {
                    result.success(WakeAlarmScheduler.consumePending(this))
                }
                "status" -> result.success(WakeAlarmScheduler.status(this))
                "requestNotificationPermission" -> {
                    if (hasPostNotificationPermission()) {
                        result.success(true)
                    } else if (pendingNotificationPermissionResult != null) {
                        result.success(false)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        pendingNotificationPermissionResult = result
                        requestPermissions(
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            NOTIFICATION_PERMISSION_REQUEST,
                        )
                    } else {
                        result.success(true)
                    }
                }
                "openExactAlarmSettings" -> {
                    result.success(openExactAlarmSettings())
                }
                "openNotificationSettings" -> {
                    result.success(openNotificationSettings())
                }
                "openFullScreenIntentSettings" -> {
                    result.success(openFullScreenIntentSettings())
                }
                else -> result.notImplemented()
            }
        }

        captureUpdateSheetExtra(intent)
        captureWidgetQueueExtra(intent)

        val appUpdaterChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            APP_UPDATER_CHANNEL,
        )
        updaterChannel = appUpdaterChannel
        appUpdaterChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppVersion" -> {
                    result.success(buildAppVersionMap())
                }
                "canRequestPackageInstalls" -> {
                    result.success(canInstallUnknownPackages())
                }
                "openInstallPermissionSettings" -> {
                    result.success(openUnknownSourcesSettings())
                }
                "installApk" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    result.success(installApkFile(filePath))
                }
                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    result.success(openExternalUrl(url))
                }
                "consumePendingOpenUpdateSheet" -> {
                    val pending = pendingOpenUpdateSheet
                    pendingOpenUpdateSheet = false
                    result.success(pending)
                }
                "showUpdateAvailableNotification" -> {
                    val versionName = call.argument<String>("versionName") ?: ""
                    val title = call.argument<String>("title") ?: ""
                    val body = call.argument<String>("body") ?: ""
                    result.success(
                        showUpdateAvailableNotification(versionName, title, body),
                    )
                }
                "showUpdateDownloadProgressNotification" -> {
                    val versionName = call.argument<String>("versionName") ?: ""
                    val progress = call.argument<Int>("progress") ?: 0
                    result.success(
                        showUpdateDownloadProgressNotification(versionName, progress),
                    )
                }
                "showUpdateReadyNotification" -> {
                    val versionName = call.argument<String>("versionName") ?: ""
                    result.success(showUpdateReadyNotification(versionName))
                }
                "cancelUpdateNotification" -> {
                    cancelUpdateNotification()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (captureUpdateSheetExtra(intent)) {
            updaterChannel?.invokeMethod("openUpdateSheet", null)
        }
        if (captureWidgetQueueExtra(intent)) {
            widgetChannel?.invokeMethod(
                "onWidgetAction",
                mapOf("action" to "openQueue"),
            )
        }
        if (intent.getBooleanExtra(WakeAlarmScheduler.EXTRA_OPEN_ALARM, false)) {
            // The pending firing also stays stored for consumePending;
            // Dart de-dupes by trigger timestamp.
            wakeAlarmChannel?.invokeMethod(
                "onAlarmEvent",
                mapOf(
                    "action" to "fire",
                    "triggerAtMs" to intent.getLongExtra(
                        WakeAlarmScheduler.EXTRA_TRIGGER_MS,
                        0L,
                    ),
                    "firedAtMs" to System.currentTimeMillis(),
                ),
            )
        }
    }

    private fun openExactAlarmSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
        return try {
            startActivity(
                Intent(
                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                    Uri.parse("package:$packageName"),
                ),
            )
            true
        } catch (_: Throwable) {
            try {
                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:$packageName")
                })
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    private fun openNotificationSettings(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startActivity(
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                        putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    },
                )
            } else {
                startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                        data = Uri.parse("package:$packageName")
                    },
                )
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun openFullScreenIntentSettings(): Boolean {
        if (Build.VERSION.SDK_INT < 34) return false
        return try {
            startActivity(
                Intent(
                    "android.settings.MANAGE_APP_USE_FULL_SCREEN_INTENT",
                    Uri.parse("package:$packageName"),
                ),
            )
            true
        } catch (_: Throwable) {
            openNotificationSettings()
        }
    }

    override fun onResume() {
        super.onResume()
        isResumedState = true
        syncShakeSensorRegistration()
        if (visualizerRequested && hasRecordAudioPermission()) {
            startNativeVisualizer(visualizerSessionId)
        }
    }

    override fun onPause() {
        isResumedState = false
        unregisterShakeSensor()
        stopNativeVisualizer()
        super.onPause()
    }

    private fun syncShakeSensorRegistration() {
        if (shakeEnabled && isResumedState && accelerometer != null) {
            if (!shakeRegistered) {
                shakeRegistered = sensorManager?.registerListener(
                    this,
                    accelerometer,
                    SensorManager.SENSOR_DELAY_UI,
                ) == true
            }
        } else {
            unregisterShakeSensor()
        }
    }

    private fun unregisterShakeSensor() {
        if (shakeRegistered) {
            try {
                sensorManager?.unregisterListener(this)
            } catch (_: Throwable) {}
            shakeRegistered = false
        }
        shakePeakCount = 0
        lastShakePeakMs = 0L
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null || !shakeEnabled) return
        if (event.sensor.type != Sensor.TYPE_ACCELEROMETER) return
        val x = event.values[0].toDouble()
        val y = event.values[1].toDouble()
        val z = event.values[2].toDouble()
        val gForce = sqrt(x * x + y * y + z * z) / SensorManager.GRAVITY_EARTH
        val nowMs = System.currentTimeMillis()

        if (nowMs - lastShakeTriggerMs < 1200L) return

        if (gForce < shakeThresholdG) {
            if (lastShakePeakMs != 0L && nowMs - lastShakePeakMs > 550L) {
                shakePeakCount = 0
            }
            return
        }

        if (lastShakePeakMs == 0L || nowMs - lastShakePeakMs > 550L) {
            shakePeakCount = 1
            lastShakePeakMs = nowMs
            return
        }

        if (nowMs - lastShakePeakMs < 70L) return

        shakePeakCount += 1
        lastShakePeakMs = nowMs
        if (shakePeakCount >= 2) {
            shakePeakCount = 0
            lastShakePeakMs = 0L
            lastShakeTriggerMs = nowMs
            runOnUiThread {
                shakeChannel?.invokeMethod("onShakeDetected", null)
            }
        }
    }

    private fun hasPostNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun hasRecordAudioPermission(): Boolean {
        return checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIFICATION_PERMISSION_REQUEST) {
            val pending = pendingNotificationPermissionResult
            pendingNotificationPermissionResult = null
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pending?.success(granted)
        } else if (requestCode == RECORD_AUDIO_PERMISSION_REQUEST) {
            val pending = pendingRecordAudioPermissionResult
            pendingRecordAudioPermissionResult = null
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pending?.success(granted)
            if (granted && visualizerRequested && isResumedState) {
                startNativeVisualizer(visualizerSessionId)
            }
        }
    }

    override fun onDestroy() {
        widgetChannel?.let {
            it.setMethodCallHandler(null)
            DwaniWidgetBridge.detach(it)
        }
        widgetChannel = null
        updaterChannel?.setMethodCallHandler(null)
        updaterChannel = null
        wakeAlarmChannel?.setMethodCallHandler(null)
        wakeAlarmChannel = null
        unregisterShakeSensor()
        stopNativeVisualizer()
        releaseAllVirtualizers()
        super.onDestroy()
    }

    /**
     * Attaches/updates the Virtualizer for [sessionId]. Returns true
     * only when the effect exists, strength is supported by the
     * device, and it is enabled — the Dart side shows an honest
     * "unavailable" state otherwise instead of faking spatial audio.
     * Virtualizer strength range is 0..1000.
     */
    private fun setVirtualizer(sessionId: Int, enabled: Boolean, strength: Int): Boolean {
        if (sessionId <= 0) return false
        if (!enabled) {
            releaseVirtualizer(sessionId)
            return false
        }
        return try {
            val virtualizer = virtualizers.getOrPut(sessionId) {
                // Priority 0: share the session with the equalizer /
                // loudness enhancer instead of taking it over.
                Virtualizer(0, sessionId)
            }
            // getStrengthSupported() is an instance method on
            // Virtualizer (not static) — check it on the effect.
            if (!virtualizer.strengthSupported) {
                releaseVirtualizer(sessionId)
                return false
            }
            virtualizer.setStrength(strength.toShort())
            virtualizer.enabled = true
            virtualizer.enabled
        } catch (_: Throwable) {
            // Some devices/outputs reject the effect (e.g. no
            // virtualization on the current route). Drop it so a
            // later route/session change can retry cleanly.
            releaseVirtualizer(sessionId)
            false
        }
    }

    private fun releaseVirtualizer(sessionId: Int) {
        val virtualizer = virtualizers.remove(sessionId) ?: return
        try {
            virtualizer.enabled = false
        } catch (_: Throwable) {}
        try {
            virtualizer.release()
        } catch (_: Throwable) {}
    }

    private fun releaseAllVirtualizers() {
        for (sessionId in virtualizers.keys.toList()) {
            releaseVirtualizer(sessionId)
        }
    }

    private fun startNativeVisualizer(sessionId: Int): Boolean {
        stopNativeVisualizer()
        if (!hasRecordAudioPermission()) return false
        return try {
            val vis = Visualizer(if (sessionId > 0) sessionId else 0)
            val sizeRange = Visualizer.getCaptureSizeRange()
            val captureSize = sizeRange[1].coerceAtMost(1024).coerceAtLeast(sizeRange[0])
            vis.captureSize = captureSize
            val rate = Visualizer.getMaxCaptureRate().coerceAtMost(30000)
            visualizerBassAvg = 0.08
            visualizerBeatEnv = 0.0

            vis.setDataCaptureListener(
                object : Visualizer.OnDataCaptureListener {
                    override fun onWaveFormDataCapture(
                        visualizer: Visualizer?,
                        waveform: ByteArray?,
                        samplingRate: Int,
                    ) {}

                    override fun onFftDataCapture(
                        visualizer: Visualizer?,
                        fft: ByteArray?,
                        samplingRate: Int,
                    ) {
                        if (fft == null || fft.size < 8) return
                        processAndEmitFft(fft, samplingRate)
                    }
                },
                rate,
                false,
                true,
            )
            vis.enabled = true
            audioVisualizer = vis
            true
        } catch (_: Throwable) {
            stopNativeVisualizer()
            false
        }
    }

    private fun stopNativeVisualizer() {
        val vis = audioVisualizer
        audioVisualizer = null
        if (vis != null) {
            try {
                vis.enabled = false
            } catch (_: Throwable) {}
            try {
                vis.release()
            } catch (_: Throwable) {}
        }
    }

    private fun processAndEmitFft(fft: ByteArray, samplingRateMilliHz: Int) {
        val bandCount = 31
        val n = fft.size
        val half = n / 2
        if (half <= 2) return

        val sampleRateHz = (samplingRateMilliHz / 1000.0).coerceAtLeast(16000.0)
        val minFreq = 38.0
        val maxFreq = minOf(12500.0, sampleRateHz * 0.45)
        val ratio = maxFreq / minFreq

        val bands = ArrayList<Double>(bandCount)
        var bassSum = 0.0
        var totalSum = 0.0

        for (i in 0 until bandCount) {
            val fLow = minFreq * ratio.pow(i.toDouble() / bandCount)
            val fHigh = minFreq * ratio.pow((i + 1).toDouble() / bandCount)
            val bStart = (fLow * n / sampleRateHz).toInt().coerceIn(1, half - 1)
            val bEnd = (fHigh * n / sampleRateHz).toInt().coerceIn(bStart, half - 1)

            var peakMag = 0.0
            var avgMag = 0.0
            var count = 0
            for (k in bStart..bEnd) {
                val re = fft[2 * k].toDouble()
                val im = fft[2 * k + 1].toDouble()
                val mag = hypot(re, im)
                if (mag > peakMag) peakMag = mag
                avgMag += mag
                count++
            }
            val blended = if (count > 0) (avgMag / count) * 0.55 + peakMag * 0.45 else 0.0
            val tilt = 1.0 + i * 0.035
            val norm = (ln(1.0 + blended * tilt * 0.42) / ln(1.0 + 46.0)).coerceIn(0.0, 1.0)
            bands.add(norm)
            if (i < 5) bassSum += norm
            totalSum += norm
        }

        val bass = bassSum / 5.0
        val level = (totalSum / bandCount).coerceIn(0.0, 1.0)
        visualizerBassAvg = visualizerBassAvg * 0.90 + bass * 0.10
        if (bass > visualizerBassAvg * 1.25 && bass > 0.11) {
            val impulse = ((bass - visualizerBassAvg * 1.08) * 2.7).coerceIn(0.0, 1.0)
            visualizerBeatEnv = max(visualizerBeatEnv, impulse)
        } else {
            visualizerBeatEnv *= 0.80
        }
        val beat = visualizerBeatEnv.coerceIn(0.0, 1.0)

        runOnUiThread {
            visualizerChannel?.invokeMethod(
                "onVisualizerFrame",
                mapOf(
                    "bands" to bands,
                    "beat" to beat,
                    "level" to level,
                ),
            )
        }
    }

    private fun mergeCookies(primary: String, secondary: String): String {
        val map = linkedMapOf<String, String>()
        for (raw in listOf(secondary, primary)) {
            if (raw.isBlank()) continue
            for (part in raw.split(";")) {
                val trimmed = part.trim()
                val eqIdx = trimmed.indexOf('=')
                if (eqIdx > 0) {
                    val key = trimmed.substring(0, eqIdx).trim()
                    val value = trimmed.substring(eqIdx + 1).trim()
                    if (key.isNotEmpty()) {
                        map[key] = value
                    }
                }
            }
        }
        return map.entries.joinToString("; ") { "${it.key}=${it.value}" }
    }

    private fun getPackageInfoCompat(flags: Int = 0): PackageInfo? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(flags.toLong()),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, flags)
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun getArchivePackageInfoCompat(filePath: String, flags: Int): PackageInfo? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageArchiveInfo(
                    filePath,
                    PackageManager.PackageInfoFlags.of(flags.toLong()),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageArchiveInfo(filePath, flags)
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun extractVersionCode(info: PackageInfo): Long {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
    }

    private fun extractCertSha256Set(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo
            if (signingInfo != null) {
                if (signingInfo.hasMultipleSigners()) {
                    signingInfo.apkContentsSigners
                } else {
                    signingInfo.signingCertificateHistory ?: signingInfo.apkContentsSigners
                }
            } else {
                null
            }
        } else {
            @Suppress("DEPRECATION")
            info.signatures
        } ?: return emptySet()

        val md = MessageDigest.getInstance("SHA-256")
        val result = HashSet<String>(signatures.size)
        for (sig in signatures) {
            val bytes = md.digest(sig.toByteArray())
            result.add(bytes.joinToString("") { "%02x".format(it) })
        }
        return result
    }

    private fun buildAppVersionMap(): Map<String, Any?> {
        val info = getPackageInfoCompat()
        val versionCode = info?.let { extractVersionCode(it) } ?: 1L
        return mapOf(
            "versionName" to (info?.versionName ?: "1.0.0"),
            "versionCode" to versionCode.toInt(),
            "packageName" to packageName,
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
        )
    }

    private fun canInstallUnknownPackages(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    private fun openUnknownSourcesSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return try {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun installApkFile(filePath: String): Map<String, Any?> {
        if (filePath.isBlank()) {
            return mapOf("started" to false, "needsPermission" to false, "error" to "Empty APK path")
        }
        val file = File(filePath)
        if (!file.exists() || !file.isFile || file.length() <= 0L) {
            return mapOf("started" to false, "needsPermission" to false, "error" to "APK file not found")
        }

        val signingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }
        val archiveInfo = getArchivePackageInfoCompat(file.absolutePath, signingFlags)
            ?: return mapOf(
                "started" to false,
                "needsPermission" to false,
                "error" to "Downloaded APK appears corrupted or unreadable. Please download again.",
            )

        if (archiveInfo.packageName != packageName) {
            return mapOf(
                "started" to false,
                "needsPermission" to false,
                "error" to "APK package (${archiveInfo.packageName}) does not match installed app ($packageName).",
            )
        }

        val installedInfo = getPackageInfoCompat(signingFlags)
        if (installedInfo != null) {
            val installedCode = extractVersionCode(installedInfo)
            val archiveCode = extractVersionCode(archiveInfo)
            if (archiveCode < installedCode) {
                return mapOf(
                    "started" to false,
                    "needsPermission" to false,
                    "error" to "Downloaded APK build ($archiveCode) is older than the installed build ($installedCode).",
                )
            }

            val installedCerts = extractCertSha256Set(installedInfo)
            val archiveCerts = extractCertSha256Set(archiveInfo)
            if (installedCerts.isNotEmpty() &&
                archiveCerts.isNotEmpty() &&
                installedCerts.intersect(archiveCerts).isEmpty()
            ) {
                return mapOf(
                    "started" to false,
                    "needsPermission" to false,
                    "incompatibleSignature" to true,
                    "error" to "This update was signed with a different certificate than the Spotune build currently installed on your phone (e.g., an older unsigned/debug build). Uninstall the current Spotune app once, then install the new APK from the release page — all future updates will install automatically.",
                )
            }
        }

        if (!canInstallUnknownPackages()) {
            return mapOf("started" to false, "needsPermission" to true)
        }
        return try {
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            mapOf("started" to true, "needsPermission" to false)
        } catch (t: Throwable) {
            mapOf(
                "started" to false,
                "needsPermission" to false,
                "error" to (t.message ?: "Unable to launch package installer"),
            )
        }
    }

    private fun openExternalUrl(url: String): Boolean {
        if (url.isBlank()) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun captureWidgetQueueExtra(intent: Intent?): Boolean {
        if (intent == null) return false
        val open = intent.getBooleanExtra(
            DwaniWidgetBridge.EXTRA_OPEN_QUEUE,
            false,
        )
        if (open) {
            DwaniWidgetBridge.pendingOpenQueue = true
            intent.removeExtra(DwaniWidgetBridge.EXTRA_OPEN_QUEUE)
        }
        return open
    }

    private fun captureUpdateSheetExtra(intent: Intent?): Boolean {
        if (intent == null) return false
        val open = intent.getBooleanExtra(EXTRA_OPEN_UPDATE_SHEET, false)
        if (open) {
            pendingOpenUpdateSheet = true
            intent.removeExtra(EXTRA_OPEN_UPDATE_SHEET)
        }
        return open
    }

    private fun ensureUpdateNotificationChannels(nm: NotificationManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (nm.getNotificationChannel(UPDATE_NOTIFICATION_CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    UPDATE_NOTIFICATION_CHANNEL_ID,
                    "App Updates",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    description = "Notifications when a new version of Spotune is available"
                }
                nm.createNotificationChannel(channel)
            }
            if (nm.getNotificationChannel(UPDATE_PROGRESS_CHANNEL_ID) == null) {
                val progressChannel = NotificationChannel(
                    UPDATE_PROGRESS_CHANNEL_ID,
                    "App Update Downloads",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Progress notifications while downloading a Spotune update"
                    setSound(null, null)
                }
                nm.createNotificationChannel(progressChannel)
            }
        }
    }

    private fun createOpenUpdatePendingIntent(): PendingIntent {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_OPEN_UPDATE_SHEET, true)
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            }
        return PendingIntent.getActivity(this, 4901, launchIntent, piFlags)
    }

    private fun showUpdateAvailableNotification(
        versionName: String,
        title: String,
        body: String,
    ): Boolean {
        if (!hasPostNotificationPermission()) return false
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false
        ensureUpdateNotificationChannels(nm)
        val label = versionName.trim().ifEmpty { "New version" }
        val notifTitle = title.trim().ifEmpty { "Spotune $label Available" }
        val notifBody = body.trim().ifEmpty {
            "A new version of Spotune ($label) is available. Tap to update."
        }
        val builder = NotificationCompat.Builder(this, UPDATE_NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(notifTitle)
            .setContentText(notifBody)
            .setStyle(NotificationCompat.BigTextStyle().bigText(notifBody))
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(NotificationCompat.CATEGORY_RECOMMENDATION)
            .setContentIntent(createOpenUpdatePendingIntent())
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
        nm.notify(UPDATE_NOTIFICATION_ID, builder.build())
        return true
    }

    private fun showUpdateDownloadProgressNotification(
        versionName: String,
        progress: Int,
    ): Boolean {
        if (!hasPostNotificationPermission()) return false
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false
        ensureUpdateNotificationChannels(nm)
        val pct = progress.coerceIn(0, 100)
        val label = versionName.trim().ifEmpty { "update" }
        val builder = NotificationCompat.Builder(this, UPDATE_PROGRESS_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("Downloading Spotune $label")
            .setContentText("$pct% downloaded")
            .setProgress(100, pct, pct <= 0)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(createOpenUpdatePendingIntent())
        nm.notify(UPDATE_NOTIFICATION_ID, builder.build())
        return true
    }

    private fun showUpdateReadyNotification(versionName: String): Boolean {
        if (!hasPostNotificationPermission()) return false
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false
        ensureUpdateNotificationChannels(nm)
        val label = versionName.trim().ifEmpty { "Update" }
        val builder = NotificationCompat.Builder(this, UPDATE_NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle("Spotune $label Ready to Install")
            .setContentText("Download complete. Tap to install the update.")
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setContentIntent(createOpenUpdatePendingIntent())
            .setOngoing(false)
            .setAutoCancel(true)
        nm.notify(UPDATE_NOTIFICATION_ID, builder.build())
        return true
    }

    private fun cancelUpdateNotification() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        nm.cancel(UPDATE_NOTIFICATION_ID)
    }
}
