package com.music.dwani.dwani_music

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioMixerAttributes
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.audiofx.AudioEffect
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Equalizer
import android.media.audiofx.Visualizer
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.CookieManager
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt

class MainActivity : AudioServiceActivity(), SensorEventListener {
    companion object {
        private const val COOKIE_CHANNEL = "com.music.dwani.dwani_music/ytm_cookies"
        private const val LOSSLESS_CHANNEL = "com.music.dwani.dwani_music/lossless_audio"
        private const val CRYSTAL_CLEAR_CHANNEL = "com.music.dwani.dwani_music/crystal_clear_audio"
        private const val LIQUID_GLASS_CHANNEL = "com.music.dwani.dwani_music/liquid_glass"
        private const val BACKGROUND_AUDIO_CHANNEL = "com.music.dwani.dwani_music/background_audio"
        private const val SHAKE_CHANNEL = "com.music.dwani.dwani_music/shake_detector"
        private const val VISUALIZER_CHANNEL = "com.music.dwani.dwani_music/visualizer"
        private const val APP_UPDATER_CHANNEL = "com.music.dwani.dwani_music/app_updater"
        private const val PICK_LOSSLESS_REQUEST = 4201
        private const val EQ_PANEL_REQUEST = 4202
        private const val NOTIFICATION_PERMISSION_REQUEST = 4203
        private const val RECORD_AUDIO_PERMISSION_REQUEST = 4204
    }

    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private var pendingRecordAudioPermissionResult: MethodChannel.Result? = null
    private var bitPerfectRequested: Boolean = false
    private var dynamicsProcessing: DynamicsProcessing? = null
    private var fallbackEqualizer: Equalizer? = null
    private var crystalClearSessionId: Int? = null
    private var crystalClearEnabledState: Boolean = false
    private var crystalClearEngineName: String = "Standby"
    private var crystalClearLimiterActive: Boolean = false
    private var crystalClearBandCount: Int = 0

    private var visualizerChannel: MethodChannel? = null
    private var audioVisualizer: Visualizer? = null
    private var visualizerSessionId: Int = 0
    private var visualizerRequested: Boolean = false
    private var visualizerBassAvg: Double = 0.08
    private var visualizerBeatEnv: Double = 0.0

    private var shakeChannel: MethodChannel? = null
    private var widgetChannel: MethodChannel? = null
    private var spotifySdkBridge: SpotifySdkBridge? = null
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
                        val musicCookies = cookieManager.getCookie(url) ?: ""
                        val rootCookies = cookieManager.getCookie("https://.youtube.com") ?: ""
                        val merged = mergeCookies(musicCookies, rootCookies)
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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOSSLESS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getOutputCapabilities" -> {
                        result.success(buildOutputCapabilitiesMap())
                    }
                    "applyBitPerfect" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val preferredSampleRate = call.argument<Int>("preferredSampleRate")
                        bitPerfectRequested = enabled
                        configureBitPerfectMixer(enabled, preferredSampleRate)
                        result.success(buildOutputCapabilitiesMap())
                    }
                    "pickLosslessFile" -> {
                        if (pendingPickResult != null) {
                            result.error("PICK_IN_PROGRESS", "File picker already open", null)
                            return@setMethodCallHandler
                        }
                        pendingPickResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "audio/*"
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf(
                                    "audio/flac",
                                    "audio/x-flac",
                                    "audio/wav",
                                    "audio/x-wav",
                                    "audio/mp4",
                                    "audio/aac",
                                    "audio/aiff",
                                    "audio/x-aiff",
                                    "audio/ogg",
                                    "audio/*",
                                ),
                            )
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, PICK_LOSSLESS_REQUEST)
                    }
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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CRYSTAL_CLEAR_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "applyCrystalClear" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val sessionId = call.argument<Int>("audioSessionId") ?: 0
                        val freqs = call.argument<List<Int>>("bandFrequenciesHz") ?: emptyList()
                        val gains = call.argument<List<Double>>("bandGainsDb") ?: emptyList()
                        val limiterEnabled = call.argument<Boolean>("limiterEnabled") ?: true
                        result.success(
                            applyCrystalClearDsp(
                                enabled = enabled,
                                sessionId = sessionId,
                                bandFrequenciesHz = freqs,
                                bandGainsDb = gains,
                                limiterEnabled = limiterEnabled,
                            ),
                        )
                    }
                    "getCrystalClearStatus" -> {
                        result.success(buildCrystalClearStatusMap())
                    }
                    "releaseCrystalClear" -> {
                        releaseCrystalClearEffects()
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

        val spotifyChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SpotifySdkBridge.CHANNEL_NAME,
        )
        val bridge = SpotifySdkBridge(this, spotifyChannel)
        spotifySdkBridge = bridge
        spotifyChannel.setMethodCallHandler { call, result ->
            bridge.handleMethodCall(call, result)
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

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            APP_UPDATER_CHANNEL,
        ).setMethodCallHandler { call, result ->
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
                else -> result.notImplemented()
            }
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
        unregisterShakeSensor()
        stopNativeVisualizer()
        releaseCrystalClearEffects()
        spotifySdkBridge?.dispose()
        spotifySdkBridge = null
        super.onDestroy()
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

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (spotifySdkBridge?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        if (requestCode == PICK_LOSSLESS_REQUEST) {
            val pending = pendingPickResult
            pendingPickResult = null
            if (pending == null) return
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {
                pending.success(null)
                return
            }
            try {
                contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            } catch (_: Throwable) {}
            pending.success(extractLosslessFileMetadata(uri))
        }
    }

    private fun extractLosslessFileMetadata(uri: Uri): Map<String, Any?> {
        var displayName = "Local Audio"
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) {
                            displayName = cursor.getString(idx) ?: displayName
                        }
                    }
                }
        } catch (_: Throwable) {}

        val fallbackTitle = displayName.substringBeforeLast('.')
        var title = fallbackTitle
        var artist = "Local Lossless"
        var album = ""
        var durationSeconds = 0
        var bitrateBps: Int? = null
        var mimeType = contentResolver.getType(uri) ?: ""
        var sampleRateHz: Int? = null
        var channels = 2
        var bitDepth: Int? = null

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(this, uri)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)
                ?.takeIf { it.isNotBlank() }?.let { title = it }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)
                ?.takeIf { it.isNotBlank() }?.let { artist = it }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM)
                ?.takeIf { it.isNotBlank() }?.let { album = it }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()?.let { durationSeconds = (it / 1000L).toInt() }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)
                ?.toIntOrNull()?.let { bitrateBps = it }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE)
                ?.takeIf { it.isNotBlank() }?.let { mimeType = it }
        } catch (_: Throwable) {
        } finally {
            try { retriever.release() } catch (_: Throwable) {}
        }

        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(this, uri, null)
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val trackMime = format.getString(MediaFormat.KEY_MIME) ?: ""
                if (trackMime.startsWith("audio/")) {
                    if (mimeType.isBlank()) mimeType = trackMime
                    if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                        sampleRateHz = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    }
                    if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                        channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }
                    if (format.containsKey("bits-per-sample")) {
                        bitDepth = format.getInteger("bits-per-sample")
                    } else if (format.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                        bitDepth = when (format.getInteger(MediaFormat.KEY_PCM_ENCODING)) {
                            AudioFormat.ENCODING_PCM_24BIT_PACKED -> 24
                            AudioFormat.ENCODING_PCM_32BIT, AudioFormat.ENCODING_PCM_FLOAT -> 32
                            else -> 16
                        }
                    }
                    break
                }
            }
        } catch (_: Throwable) {
        } finally {
            try { extractor.release() } catch (_: Throwable) {}
        }

        if (mimeType.isBlank()) {
            val lowerName = displayName.lowercase()
            mimeType = when {
                lowerName.endsWith(".flac") -> "audio/flac"
                lowerName.endsWith(".wav") -> "audio/wav"
                lowerName.endsWith(".aiff") || lowerName.endsWith(".aif") -> "audio/aiff"
                lowerName.endsWith(".m4a") -> "audio/mp4"
                else -> "audio/*"
            }
        }

        return mapOf(
            "uri" to uri.toString(),
            "title" to title,
            "artist" to artist,
            "album" to album,
            "durationSeconds" to durationSeconds,
            "bitrateBps" to bitrateBps,
            "sampleRateHz" to sampleRateHz,
            "bitDepth" to bitDepth,
            "channels" to channels,
            "mimeType" to mimeType,
        )
    }

    private fun musicAudioAttributes(): AudioAttributes {
        return AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()
    }

    private fun selectPrimaryOutputDevice(audioManager: AudioManager): AudioDeviceInfo? {
        val outputs = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val priority = buildList<Int> {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                add(AudioDeviceInfo.TYPE_USB_HEADSET)
            }
            add(AudioDeviceInfo.TYPE_USB_DEVICE)
            add(AudioDeviceInfo.TYPE_USB_ACCESSORY)
            add(AudioDeviceInfo.TYPE_WIRED_HEADPHONES)
            add(AudioDeviceInfo.TYPE_WIRED_HEADSET)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                add(AudioDeviceInfo.TYPE_BLE_HEADSET)
            }
            add(AudioDeviceInfo.TYPE_BLUETOOTH_A2DP)
            add(AudioDeviceInfo.TYPE_BUILTIN_SPEAKER)
        }
        for (targetType in priority) {
            val found = outputs.firstOrNull { it.type == targetType }
            if (found != null) {
                return found
            }
        }
        return outputs.firstOrNull()
    }

    private fun configureBitPerfectMixer(enabled: Boolean, preferredSampleRate: Int?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return
        try {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val attrs = musicAudioAttributes()
            val outputs = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            for (device in outputs) {
                if (!enabled) {
                    try {
                        audioManager.clearPreferredMixerAttributes(attrs, device)
                    } catch (_: Throwable) {}
                } else {
                    try {
                        val supported = audioManager.getSupportedMixerAttributes(device)
                        val bitPerfect = supported.filter {
                            it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT
                        }
                        if (bitPerfect.isNotEmpty()) {
                            val chosen = bitPerfect.firstOrNull {
                                preferredSampleRate != null && it.format.sampleRate == preferredSampleRate
                            } ?: bitPerfect.maxByOrNull { it.format.sampleRate }
                            if (chosen != null) {
                                audioManager.setPreferredMixerAttributes(attrs, device, chosen)
                            }
                        }
                    } catch (_: Throwable) {}
                }
            }
        } catch (_: Throwable) {}
    }

    private fun buildOutputCapabilitiesMap(): Map<String, Any> {
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val device = selectPrimaryOutputDevice(audioManager)

        val deviceType = when (device?.type) {
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_USB_ACCESSORY,
            -> "usb_dac"
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            -> "wired"
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "bluetooth"
            else -> {
                val rawType = device?.type
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    rawType == AudioDeviceInfo.TYPE_USB_HEADSET
                ) {
                    "usb_dac"
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    rawType == AudioDeviceInfo.TYPE_BLE_HEADSET
                ) {
                    "bluetooth"
                } else {
                    "speaker"
                }
            }
        }

        val defaultName = when (deviceType) {
            "usb_dac" -> "USB Hi-Res DAC"
            "wired" -> "Wired Headphones"
            "bluetooth" -> "Bluetooth Audio"
            else -> "Device Speaker"
        }
        val productName = device?.productName?.toString()?.trim()
        val deviceName = if (!productName.isNullOrEmpty() && deviceType != "speaker") {
            productName
        } else {
            defaultName
        }

        val rates = device?.sampleRates ?: intArrayOf()
        val maxSampleRate = rates.maxOrNull()?.takeIf { it > 0 } ?: 48000

        val encodings = device?.encodings ?: intArrayOf()
        val maxBitDepth = when {
            encodings.contains(AudioFormat.ENCODING_PCM_FLOAT) ||
                encodings.contains(AudioFormat.ENCODING_PCM_32BIT) -> 32
            encodings.contains(AudioFormat.ENCODING_PCM_24BIT_PACKED) -> 24
            else -> 16
        }

        var bitPerfectSupported = false
        var bitPerfectActive = bitPerfectRequested && (deviceType == "usb_dac" || deviceType == "wired")

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE && device != null) {
            try {
                val supported = audioManager.getSupportedMixerAttributes(device)
                bitPerfectSupported = supported.any {
                    it.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT
                }
                val pref = audioManager.getPreferredMixerAttributes(musicAudioAttributes(), device)
                if (pref != null) {
                    bitPerfectActive =
                        pref.mixerBehavior == AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT
                }
            } catch (_: Throwable) {}
        }

        return mapOf(
            "deviceName" to deviceName,
            "deviceType" to deviceType,
            "maxSampleRateHz" to maxSampleRate,
            "maxBitDepth" to maxBitDepth,
            "bitPerfectSupported" to bitPerfectSupported,
            "bitPerfectActive" to bitPerfectActive,
            "isWiredOrUsb" to (deviceType == "usb_dac" || deviceType == "wired"),
        )
    }

    private fun buildCrystalClearStatusMap(): Map<String, Any?> {
        return mapOf(
            "enabled" to crystalClearEnabledState,
            "active" to (crystalClearEnabledState && (dynamicsProcessing != null || fallbackEqualizer != null)),
            "engineName" to crystalClearEngineName,
            "audioSessionId" to crystalClearSessionId,
            "limiterActive" to crystalClearLimiterActive,
        )
    }

    private fun releaseCrystalClearEffects() {
        try {
            dynamicsProcessing?.enabled = false
            dynamicsProcessing?.release()
        } catch (_: Throwable) {}
        dynamicsProcessing = null

        try {
            fallbackEqualizer?.enabled = false
            fallbackEqualizer?.release()
        } catch (_: Throwable) {}
        fallbackEqualizer = null

        crystalClearSessionId = null
        crystalClearEnabledState = false
        crystalClearLimiterActive = false
        crystalClearBandCount = 0
        crystalClearEngineName = "Bypassed"
    }

    private fun applyCrystalClearDsp(
        enabled: Boolean,
        sessionId: Int,
        bandFrequenciesHz: List<Int>,
        bandGainsDb: List<Double>,
        limiterEnabled: Boolean,
    ): Map<String, Any?> {
        if (!enabled || sessionId <= 0 || bandFrequenciesHz.isEmpty() || bandGainsDb.isEmpty()) {
            releaseCrystalClearEffects()
            crystalClearEnabledState = enabled
            crystalClearEngineName = if (enabled) {
                "Ready — awaiting active playback session"
            } else {
                "Bypassed"
            }
            return buildCrystalClearStatusMap()
        }

        val bandCount = minOf(bandFrequenciesHz.size, bandGainsDb.size)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                val eq = DynamicsProcessing.Eq(true, true, bandCount)
                for (i in 0 until bandCount) {
                    val cutoffHz = bandFrequenciesHz[i].toFloat()
                    val gainDb = bandGainsDb[i].toFloat().coerceIn(-6f, 6f)
                    eq.setBand(i, DynamicsProcessing.EqBand(true, cutoffHz, gainDb))
                }

                val canReuse =
                    dynamicsProcessing != null &&
                        crystalClearSessionId == sessionId &&
                        crystalClearBandCount == bandCount &&
                        crystalClearLimiterActive == limiterEnabled

                if (canReuse) {
                    dynamicsProcessing?.setPreEqAllChannelsTo(eq)
                    dynamicsProcessing?.enabled = true
                } else {
                    releaseCrystalClearEffects()
                    val configBuilder = DynamicsProcessing.Config.Builder(
                        DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                        1,
                        true,
                        bandCount,
                        false,
                        0,
                        false,
                        0,
                        limiterEnabled,
                    ).setPreEqAllChannelsTo(eq)

                    if (limiterEnabled) {
                        val limiter = DynamicsProcessing.Limiter(
                            true,
                            true,
                            0,
                            1.0f,
                            60.0f,
                            10.0f,
                            -0.8f,
                            0.0f,
                        )
                        configBuilder.setLimiterAllChannelsTo(limiter)
                    }

                    val dp = DynamicsProcessing(0, sessionId, configBuilder.build())
                    dp.enabled = true
                    dynamicsProcessing = dp
                }

                crystalClearSessionId = sessionId
                crystalClearEnabledState = true
                crystalClearBandCount = bandCount
                crystalClearLimiterActive = limiterEnabled
                crystalClearEngineName = if (limiterEnabled) {
                    "DynamicsProcessing $bandCount-Band + Limiter"
                } else {
                    "DynamicsProcessing $bandCount-Band Clarity"
                }
                return buildCrystalClearStatusMap()
            } catch (_: Throwable) {
                releaseCrystalClearEffects()
            }
        }

        // Equalizer fallback
        try {
            if (fallbackEqualizer == null || crystalClearSessionId != sessionId) {
                releaseCrystalClearEffects()
                fallbackEqualizer = Equalizer(0, sessionId)
            }
            val eq = fallbackEqualizer!!
            val numBands = eq.numberOfBands.toInt()
            val range = eq.bandLevelRange
            val minMb = range[0].toInt()
            val maxMb = range[1].toInt()

            for (b in 0 until numBands) {
                val band = b.toShort()
                val centerHz = eq.getCenterFreq(band) / 1000
                var bestIdx = 0
                var bestDist = Int.MAX_VALUE
                for (i in 0 until bandCount) {
                    val dist = abs(centerHz - bandFrequenciesHz[i])
                    if (dist < bestDist) {
                        bestDist = dist
                        bestIdx = i
                    }
                }
                val targetMb = (bandGainsDb[bestIdx] * 100.0).roundToInt().coerceIn(minMb, maxMb)
                eq.setBandLevel(band, targetMb.toShort())
            }
            eq.enabled = true
            crystalClearSessionId = sessionId
            crystalClearEnabledState = true
            crystalClearLimiterActive = false
            crystalClearEngineName = "Hardware Equalizer DSP (${numBands}-Band)"
            return buildCrystalClearStatusMap()
        } catch (_: Throwable) {
            releaseCrystalClearEffects()
            crystalClearEnabledState = true
            crystalClearEngineName = "DSP unavailable on current output"
            return buildCrystalClearStatusMap()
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

    private fun getPackageInfoCompat(): PackageInfo? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, 0)
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun buildAppVersionMap(): Map<String, Any?> {
        val info = getPackageInfoCompat()
        val versionCode = if (info == null) {
            1L
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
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
}
