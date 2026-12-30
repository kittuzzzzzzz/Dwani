package com.music.dwani.dwani_music

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.LruCache
import android.view.KeyEvent
import android.widget.RemoteViews
import com.ryanheise.audioservice.MediaButtonReceiver
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import kotlin.math.min

data class DwaniWidgetState(
    val hasTrack: Boolean = false,
    val videoId: String = "",
    val title: String = "Dwani Music",
    val artist: String = "Tap to play your music",
    val thumbnailUrl: String = "",
    val isPlaying: Boolean = false,
    val isLiked: Boolean = false,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val themeMode: String = "arcticBlue",
    val isDark: Boolean = true,
    val bgStartColor: Int = 0xFF071224.toInt(),
    val bgEndColor: Int = 0xFF050B16.toInt(),
    val topRightGlowColor: Int = 0xFF3B82F6.toInt(),
    val topLeftGlowColor: Int = 0xFF60A5FA.toInt(),
    val accentPrimaryColor: Int = 0xFF60A5FA.toInt(),
    val accentSecondaryColor: Int = 0xFF3B82F6.toInt(),
    val accentTertiaryColor: Int = 0xFF38BDF8.toInt(),
) {
    val progressPermille: Int
        get() = if (durationMs > 0L) {
            ((positionMs.toDouble() / durationMs.toDouble()) * 1000.0)
                .toInt()
                .coerceIn(0, 1000)
        } else {
            0
        }

    companion object {
        private const val PREFS_NAME = "dwani_app_widget_prefs"

        fun load(context: Context): DwaniWidgetState {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            return DwaniWidgetState(
                hasTrack = prefs.getBoolean("hasTrack", false),
                videoId = prefs.getString("videoId", "") ?: "",
                title = prefs.getString("title", null)?.takeIf { it.isNotBlank() }
                    ?: "Dwani Music",
                artist = prefs.getString("artist", null)?.takeIf { it.isNotBlank() }
                    ?: "Tap to play your music",
                thumbnailUrl = prefs.getString("thumbnailUrl", "") ?: "",
                isPlaying = prefs.getBoolean("isPlaying", false),
                isLiked = prefs.getBoolean("isLiked", false),
                positionMs = prefs.getLong("positionMs", 0L),
                durationMs = prefs.getLong("durationMs", 0L),
                themeMode = prefs.getString("themeMode", "arcticBlue") ?: "arcticBlue",
                isDark = prefs.getBoolean("isDark", true),
                bgStartColor = prefs.getInt("bgStartColor", 0xFF071224.toInt()),
                bgEndColor = prefs.getInt("bgEndColor", 0xFF050B16.toInt()),
                topRightGlowColor = prefs.getInt("topRightGlowColor", 0xFF3B82F6.toInt()),
                topLeftGlowColor = prefs.getInt("topLeftGlowColor", 0xFF60A5FA.toInt()),
                accentPrimaryColor = prefs.getInt("accentPrimaryColor", 0xFF60A5FA.toInt()),
                accentSecondaryColor = prefs.getInt("accentSecondaryColor", 0xFF3B82F6.toInt()),
                accentTertiaryColor = prefs.getInt("accentTertiaryColor", 0xFF38BDF8.toInt()),
            )
        }

        fun save(context: Context, state: DwaniWidgetState) {
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
                .putBoolean("hasTrack", state.hasTrack)
                .putString("videoId", state.videoId)
                .putString("title", state.title)
                .putString("artist", state.artist)
                .putString("thumbnailUrl", state.thumbnailUrl)
                .putBoolean("isPlaying", state.isPlaying)
                .putBoolean("isLiked", state.isLiked)
                .putLong("positionMs", state.positionMs)
                .putLong("durationMs", state.durationMs)
                .putString("themeMode", state.themeMode)
                .putBoolean("isDark", state.isDark)
                .putInt("bgStartColor", state.bgStartColor)
                .putInt("bgEndColor", state.bgEndColor)
                .putInt("topRightGlowColor", state.topRightGlowColor)
                .putInt("topLeftGlowColor", state.topLeftGlowColor)
                .putInt("accentPrimaryColor", state.accentPrimaryColor)
                .putInt("accentSecondaryColor", state.accentSecondaryColor)
                .putInt("accentTertiaryColor", state.accentTertiaryColor)
                .apply()
        }
    }
}

object DwaniWidgetBridge {
    const val CHANNEL_NAME = "com.music.dwani.dwani_music/app_widget"
    const val ACTION_PLAY_PAUSE = "com.music.dwani.dwani_music.widget.PLAY_PAUSE"
    const val ACTION_NEXT = "com.music.dwani.dwani_music.widget.NEXT"
    const val ACTION_PREVIOUS = "com.music.dwani.dwani_music.widget.PREVIOUS"
    const val ACTION_TOGGLE_LIKE = "com.music.dwani.dwani_music.widget.TOGGLE_LIKE"
    const val ACTION_OPEN_QUEUE = "com.music.dwani.dwani_music.widget.OPEN_QUEUE"
    const val EXTRA_OPEN_QUEUE = "com.music.dwani.dwani_music.OPEN_QUEUE"

    /** Set when the app is cold-started from the widget queue button. */
    @Volatile
    var pendingOpenQueue: Boolean = false

    @Volatile
    private var activeChannel: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    fun attach(channel: MethodChannel) {
        activeChannel = channel
    }

    fun detach(channel: MethodChannel) {
        if (activeChannel === channel) {
            activeChannel = null
        }
    }

    fun handleMethodCall(
        context: Context,
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        when (call.method) {
            "updateWidget" -> {
                val hasTrack = call.argument<Boolean>("hasTrack") ?: false
                val title = call.argument<String>("title")?.takeIf { it.isNotBlank() }
                    ?: "Dwani Music"
                val artist = call.argument<String>("artist")?.takeIf { it.isNotBlank() }
                    ?: if (hasTrack) "Unknown Artist" else "Tap to play your music"
                val state = DwaniWidgetState(
                    hasTrack = hasTrack,
                    videoId = call.argument<String>("videoId") ?: "",
                    title = title,
                    artist = artist,
                    thumbnailUrl = call.argument<String>("thumbnailUrl") ?: "",
                    isPlaying = call.argument<Boolean>("isPlaying") ?: false,
                    isLiked = call.argument<Boolean>("isLiked") ?: false,
                    positionMs = (call.argument<Number>("positionMs")?.toLong() ?: 0L)
                        .coerceAtLeast(0L),
                    durationMs = (call.argument<Number>("durationMs")?.toLong() ?: 0L)
                        .coerceAtLeast(0L),
                    themeMode = call.argument<String>("themeMode") ?: "arcticBlue",
                    isDark = call.argument<Boolean>("isDark") ?: true,
                    bgStartColor = call.argument<Number>("bgStartColor")?.toInt()
                        ?: 0xFF071224.toInt(),
                    bgEndColor = call.argument<Number>("bgEndColor")?.toInt()
                        ?: 0xFF050B16.toInt(),
                    topRightGlowColor = call.argument<Number>("topRightGlowColor")?.toInt()
                        ?: 0xFF3B82F6.toInt(),
                    topLeftGlowColor = call.argument<Number>("topLeftGlowColor")?.toInt()
                        ?: 0xFF60A5FA.toInt(),
                    accentPrimaryColor = call.argument<Number>("accentPrimaryColor")?.toInt()
                        ?: 0xFF60A5FA.toInt(),
                    accentSecondaryColor = call.argument<Number>("accentSecondaryColor")?.toInt()
                        ?: 0xFF3B82F6.toInt(),
                    accentTertiaryColor = call.argument<Number>("accentTertiaryColor")?.toInt()
                        ?: 0xFF38BDF8.toInt(),
                )
                DwaniWidgetState.save(context.applicationContext, state)
                DwaniWidgetUpdater.updateAllWidgets(context.applicationContext)
                result.success(true)
            }
            "consumePendingOpenQueue" -> {
                val pending = pendingOpenQueue
                pendingOpenQueue = false
                result.success(pending)
            }
            "isPinSupported" -> {
                result.success(isPinSupported(context))
            }
            "requestPinWidget" -> {
                val kind = call.argument<String>("widgetType") ?: "player"
                result.success(requestPinWidget(context, kind))
            }
            else -> result.notImplemented()
        }
    }

    fun isPinSupported(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            AppWidgetManager.getInstance(context).isRequestPinAppWidgetSupported
        } catch (_: Throwable) {
            false
        }
    }

    fun requestPinWidget(context: Context, kind: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            val manager = AppWidgetManager.getInstance(context)
            if (!manager.isRequestPinAppWidgetSupported) return false
            val providerClass = if (kind == "mini") {
                DwaniMiniWidgetProvider::class.java
            } else {
                DwaniPlayerWidgetProvider::class.java
            }
            val component = ComponentName(context, providerClass)
            manager.requestPinAppWidget(component, null, null)
        } catch (_: Throwable) {
            false
        }
    }

    fun dispatchWidgetBroadcast(context: Context, action: String): Boolean {
        val command = when (action) {
            ACTION_PLAY_PAUSE -> "playPause"
            ACTION_NEXT -> "next"
            ACTION_PREVIOUS -> "previous"
            ACTION_TOGGLE_LIKE -> "toggleLike"
            ACTION_OPEN_QUEUE -> "openQueue"
            else -> return false
        }

        val state = DwaniWidgetState.load(context)
        val channel = activeChannel
        if (command == "openQueue") {
            // Bring the app forward, then open the queue sheet. On a
            // cold start there is no channel yet, so the launch extra
            // is captured as a pending request for the Dart shell.
            launchMainActivity(context, openQueue = channel == null)
            if (channel != null) {
                mainHandler.post {
                    try {
                        channel.invokeMethod(
                            "onWidgetAction",
                            mapOf("action" to command),
                        )
                    } catch (_: Throwable) {}
                }
            }
            return true
        }
        if (channel != null) {
            if (!state.hasTrack && command == "playPause") {
                launchMainActivity(context)
                return true
            }
            mainHandler.post {
                try {
                    channel.invokeMethod(
                        "onWidgetAction",
                        mapOf("action" to command),
                    )
                } catch (_: Throwable) {}
            }
            return true
        }

        // App Flutter engine is not currently attached: fall back to media key event or launch app.
        if (!state.hasTrack) {
            launchMainActivity(context)
            return true
        }

        val keyCode = when (command) {
            "playPause" -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
            "next" -> KeyEvent.KEYCODE_MEDIA_NEXT
            "previous" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
            else -> null
        }

        if (keyCode != null) {
            try {
                val mediaIntent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                    component = ComponentName(context, MediaButtonReceiver::class.java)
                    putExtra(
                        Intent.EXTRA_KEY_EVENT,
                        KeyEvent(KeyEvent.ACTION_DOWN, keyCode),
                    )
                }
                context.sendBroadcast(mediaIntent)
            } catch (_: Throwable) {
                launchMainActivity(context)
            }
        } else {
            launchMainActivity(context)
        }
        return true
    }

    fun launchMainActivity(context: Context, openQueue: Boolean = false) {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            if (openQueue) putExtra(EXTRA_OPEN_QUEUE, true)
        }
        try {
            context.startActivity(intent)
        } catch (_: Throwable) {}
    }
}

object DwaniWidgetUpdater {
    private val bgCache = LruCache<String, Bitmap>(16)
    private val playBtnCache = LruCache<String, Bitmap>(8)
    private val artCache = LruCache<String, Bitmap>(16)
    private val inFlightArtUrls = HashSet<String>()
    private val artLock = Any()
    private val executor = Executors.newSingleThreadExecutor()

    fun updateAllWidgets(context: Context) {
        val appContext = context.applicationContext
        val manager = AppWidgetManager.getInstance(appContext)
        val state = DwaniWidgetState.load(appContext)

        val playerIds = manager.getAppWidgetIds(
            ComponentName(appContext, DwaniPlayerWidgetProvider::class.java),
        )
        if (playerIds.isNotEmpty()) {
            updateWidgets(
                context = appContext,
                manager = manager,
                appWidgetIds = playerIds,
                isMini = false,
                state = state,
            )
        }

        val miniIds = manager.getAppWidgetIds(
            ComponentName(appContext, DwaniMiniWidgetProvider::class.java),
        )
        if (miniIds.isNotEmpty()) {
            updateWidgets(
                context = appContext,
                manager = manager,
                appWidgetIds = miniIds,
                isMini = true,
                state = state,
            )
        }
    }

    fun updateWidgets(
        context: Context,
        manager: AppWidgetManager,
        appWidgetIds: IntArray,
        isMini: Boolean,
        state: DwaniWidgetState = DwaniWidgetState.load(context),
    ) {
        if (appWidgetIds.isEmpty()) return

        val layoutId = if (isMini) R.layout.widget_dwani_mini else R.layout.widget_dwani_player
        val providerClass = if (isMini) {
            DwaniMiniWidgetProvider::class.java
        } else {
            DwaniPlayerWidgetProvider::class.java
        }

        val cachedArt = if (state.thumbnailUrl.isNotBlank()) {
            artCache.get(state.thumbnailUrl)?.takeIf { !it.isRecycled }
        } else {
            null
        }
        if (state.thumbnailUrl.isNotBlank() && cachedArt == null) {
            fetchArtworkAsync(context.applicationContext, state.thumbnailUrl)
        }

        val bgBitmap = getOrCreateGlassBackground(state, isMini)
        val playBtnBitmap = getOrCreatePlayButtonBg(state)

        val titleColor = if (state.isDark) 0xFFFFFFFF.toInt() else 0xFF0F172A.toInt()
        val subtitleColor = if (state.isDark) 0xB8FFFFFF.toInt() else 0xFF475569.toInt()
        val controlIconTint = if (state.isDark) 0xFFFFFFFF.toInt() else 0xFF1E293B.toInt()
        val statusColor = if (state.isDark) 0x99FFFFFF.toInt() else 0xFF64748B.toInt()

        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, layoutId)

            views.setInt(R.id.widget_root, "setBackgroundResource", 0)
            views.setImageViewBitmap(R.id.widget_bg_image, bgBitmap)
            views.setImageViewBitmap(R.id.widget_play_btn_bg, playBtnBitmap)

            views.setTextViewText(R.id.widget_title, state.title)
            views.setTextColor(R.id.widget_title, titleColor)

            views.setTextViewText(R.id.widget_artist, state.artist)
            views.setTextColor(R.id.widget_artist, subtitleColor)

            views.setProgressBar(
                R.id.widget_progress,
                1000,
                state.progressPermille,
                false,
            )

            if (cachedArt != null && !cachedArt.isRecycled) {
                views.setImageViewBitmap(R.id.widget_artwork, cachedArt)
            } else {
                views.setImageViewResource(R.id.widget_artwork, R.mipmap.ic_launcher)
            }

            views.setImageViewResource(
                R.id.widget_btn_play_pause,
                if (state.isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
            )

            views.setInt(R.id.widget_btn_prev, "setColorFilter", controlIconTint)
            views.setInt(R.id.widget_btn_next, "setColorFilter", controlIconTint)

            if (!isMini) {
                views.setTextColor(R.id.widget_brand_badge, state.accentPrimaryColor)
                views.setTextViewText(
                    R.id.widget_status_label,
                    when {
                        !state.hasTrack -> "Ready"
                        state.isPlaying -> "Playing"
                        else -> "Paused"
                    },
                )
                views.setTextColor(R.id.widget_status_label, statusColor)
            }

            // Like button on both widgets (player + mini).
            run {
                if (state.isLiked) {
                    views.setImageViewResource(
                        R.id.widget_btn_like,
                        R.drawable.ic_widget_heart_filled,
                    )
                    views.setInt(
                        R.id.widget_btn_like,
                        "setColorFilter",
                        0xFFFF4081.toInt(),
                    )
                } else {
                    views.setImageViewResource(
                        R.id.widget_btn_like,
                        R.drawable.ic_widget_heart_outline,
                    )
                    views.setInt(R.id.widget_btn_like, "setColorFilter", controlIconTint)
                }
            }
            if (!isMini) {
                views.setInt(R.id.widget_btn_queue, "setColorFilter", controlIconTint)
            }

            val baseReqCode = (if (isMini) 2000 else 1000) + (appWidgetId and 0xFF) * 10
            views.setOnClickPendingIntent(
                R.id.widget_root,
                createLaunchPendingIntent(context, baseReqCode),
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_play_pause,
                createActionPendingIntent(
                    context,
                    providerClass,
                    DwaniWidgetBridge.ACTION_PLAY_PAUSE,
                    baseReqCode + 1,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_next,
                createActionPendingIntent(
                    context,
                    providerClass,
                    DwaniWidgetBridge.ACTION_NEXT,
                    baseReqCode + 2,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_prev,
                createActionPendingIntent(
                    context,
                    providerClass,
                    DwaniWidgetBridge.ACTION_PREVIOUS,
                    baseReqCode + 3,
                ),
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_like,
                createActionPendingIntent(
                    context,
                    providerClass,
                    DwaniWidgetBridge.ACTION_TOGGLE_LIKE,
                    baseReqCode + 4,
                ),
            )
            if (!isMini) {
                views.setOnClickPendingIntent(
                    R.id.widget_btn_queue,
                    createActionPendingIntent(
                        context,
                        providerClass,
                        DwaniWidgetBridge.ACTION_OPEN_QUEUE,
                        baseReqCode + 5,
                    ),
                )
            }

            manager.updateAppWidget(appWidgetId, views)
        }
    }

    private fun createLaunchPendingIntent(context: Context, requestCode: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getActivity(context, requestCode, intent, flags)
    }

    private fun createActionPendingIntent(
        context: Context,
        providerClass: Class<*>,
        action: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, providerClass).apply {
            this.action = action
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getBroadcast(context, requestCode, intent, flags)
    }

    private fun fetchArtworkAsync(context: Context, urlString: String) {
        synchronized(artLock) {
            if (artCache.get(urlString) != null || inFlightArtUrls.contains(urlString)) {
                return
            }
            inFlightArtUrls.add(urlString)
        }

        executor.execute {
            var rounded: Bitmap? = null
            try {
                val url = URL(urlString)
                val conn = (url.openConnection() as HttpURLConnection).apply {
                    connectTimeout = 6000
                    readTimeout = 6000
                    instanceFollowRedirects = true
                    setRequestProperty("User-Agent", "DwaniMusic/1.0")
                }
                conn.inputStream.use { input ->
                    val decoded = BitmapFactory.decodeStream(input)
                    if (decoded != null) {
                        rounded = createRoundedSquareBitmap(decoded, 320, 48f)
                        if (decoded !== rounded) {
                            decoded.recycle()
                        }
                    }
                }
                conn.disconnect()
            } catch (_: Throwable) {
            } finally {
                synchronized(artLock) {
                    inFlightArtUrls.remove(urlString)
                    rounded?.let { artCache.put(urlString, it) }
                }
                if (rounded != null) {
                    val current = DwaniWidgetState.load(context)
                    if (current.thumbnailUrl == urlString) {
                        updateAllWidgets(context)
                    }
                }
            }
        }
    }

    private fun createRoundedSquareBitmap(source: Bitmap, size: Int, radiusPx: Float): Bitmap {
        val output = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val rect = RectF(0f, 0f, size.toFloat(), size.toFloat())

        val srcSize = min(source.width, source.height)
        val left = (source.width - srcSize) / 2
        val top = (source.height - srcSize) / 2
        val srcRect = Rect(left, top, left + srcSize, top + srcSize)

        canvas.drawRoundRect(rect, radiusPx, radiusPx, paint)
        paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        canvas.drawBitmap(source, srcRect, rect, paint)
        paint.xfermode = null
        return output
    }

    private fun getOrCreateGlassBackground(state: DwaniWidgetState, isMini: Boolean): Bitmap {
        val key = "${isMini}_${state.themeMode}_${state.isDark}_${state.bgStartColor}_${state.topRightGlowColor}"
        bgCache.get(key)?.let { if (!it.isRecycled) return it }

        val w = 640
        val h = if (isMini) 144 else 320
        val radius = if (isMini) 38f else 44f
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val rect = RectF(1.5f, 1.5f, w - 1.5f, h - 1.5f)

        val basePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f,
                0f,
                w.toFloat(),
                h.toFloat(),
                withAlpha(state.bgStartColor, if (state.isDark) 238 else 245),
                withAlpha(state.bgEndColor, if (state.isDark) 244 else 242),
                Shader.TileMode.CLAMP,
            )
        }
        canvas.drawRoundRect(rect, radius, radius, basePaint)

        // Clip glows inside rounded rect via BitmapShader or saveLayer
        val layerPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        val glowLeft = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                w * 0.14f,
                h * 0.15f,
                w * 0.52f,
                withAlpha(state.topLeftGlowColor, if (state.isDark) 62 else 28),
                Color.TRANSPARENT,
                Shader.TileMode.CLAMP,
            )
        }
        val glowRight = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                w * 0.88f,
                h * 0.22f,
                w * 0.56f,
                withAlpha(state.topRightGlowColor, if (state.isDark) 78 else 32),
                Color.TRANSPARENT,
                Shader.TileMode.CLAMP,
            )
        }

        // Mask glows cleanly to rounded widget bounds
        val glowLayer = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val gCanvas = Canvas(glowLayer)
        gCanvas.drawRoundRect(rect, radius, radius, Paint(Paint.ANTI_ALIAS_FLAG))
        val srcInPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        }
        val tempGlow = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val tCanvas = Canvas(tempGlow)
        tCanvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), glowLeft)
        tCanvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), glowRight)
        // Subtle frosted top sheen
        val sheenPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f,
                0f,
                0f,
                h * 0.55f,
                if (state.isDark) 0x16FFFFFF else 0x38FFFFFF,
                Color.TRANSPARENT,
                Shader.TileMode.CLAMP,
            )
        }
        tCanvas.drawRect(0f, 0f, w.toFloat(), h * 0.55f, sheenPaint)
        gCanvas.drawBitmap(tempGlow, 0f, 0f, srcInPaint)
        tempGlow.recycle()

        canvas.drawBitmap(glowLayer, 0f, 0f, layerPaint)
        glowLayer.recycle()

        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2.4f
            shader = LinearGradient(
                0f,
                0f,
                w.toFloat(),
                h.toFloat(),
                if (state.isDark) 0x42FFFFFF else 0xAACBD5E1.toInt(),
                withAlpha(state.accentPrimaryColor, if (state.isDark) 58 else 72),
                Shader.TileMode.CLAMP,
            )
        }
        canvas.drawRoundRect(rect, radius, radius, borderPaint)

        bgCache.put(key, bmp)
        return bmp
    }

    private fun getOrCreatePlayButtonBg(state: DwaniWidgetState): Bitmap {
        val key = "${state.accentPrimaryColor}_${state.accentSecondaryColor}_${state.accentTertiaryColor}"
        playBtnCache.get(key)?.let { if (!it.isRecycled) return it }

        val size = 120
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f,
                0f,
                size.toFloat(),
                size.toFloat(),
                intArrayOf(
                    state.accentPrimaryColor,
                    state.accentSecondaryColor,
                    state.accentTertiaryColor,
                ),
                null,
                Shader.TileMode.CLAMP,
            )
        }
        canvas.drawCircle(size / 2f, size / 2f, size / 2f - 2f, paint)
        playBtnCache.put(key, bmp)
        return bmp
    }

    private fun withAlpha(color: Int, alpha: Int): Int {
        return Color.argb(
            alpha.coerceIn(0, 255),
            Color.red(color),
            Color.green(color),
            Color.blue(color),
        )
    }
}
