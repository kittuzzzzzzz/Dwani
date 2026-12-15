package com.music.dwani.dwani_music

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.Build
import com.spotify.android.appremote.api.ConnectionParams
import com.spotify.android.appremote.api.Connector
import com.spotify.android.appremote.api.ContentApi
import com.spotify.android.appremote.api.SpotifyAppRemote
import com.spotify.protocol.client.Subscription
import com.spotify.protocol.types.Capabilities
import com.spotify.protocol.types.Image
import com.spotify.protocol.types.ImageUri
import com.spotify.protocol.types.ListItem
import com.spotify.protocol.types.PlayerState
import com.spotify.protocol.types.Repeat
import com.spotify.sdk.android.auth.AuthorizationClient
import com.spotify.sdk.android.auth.AuthorizationRequest
import com.spotify.sdk.android.auth.AuthorizationResponse
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class SpotifySdkBridge(
    private val activity: Activity,
    private val channel: MethodChannel,
) {
    companion object {
        const val CHANNEL_NAME = "com.music.dwani.dwani_music/spotify_sdk"
        const val AUTH_REQUEST_CODE = 4204
        const val DEFAULT_REDIRECT_URI = "dwani-spotify://callback"
        private const val SPOTIFY_PACKAGE = "com.spotify.music"
    }

    private var appRemote: SpotifyAppRemote? = null
    private var playerStateSubscription: Subscription<PlayerState>? = null
    private var pendingAuthResult: MethodChannel.Result? = null
    private val cachedListItems = LinkedHashMap<String, ListItem>()

    fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSpotifyInstalled" -> {
                result.success(
                    mapOf(
                        "installed" to isSpotifyAppInstalled(activity),
                        "packageName" to SPOTIFY_PACKAGE,
                    ),
                )
            }
            "isConnected" -> {
                result.success(appRemote?.isConnected == true)
            }
            "authorize" -> {
                val clientId = call.argument<String>("clientId")?.trim().orEmpty()
                val redirectUri = call.argument<String>("redirectUri")?.trim()
                    ?.takeIf { it.isNotEmpty() } ?: DEFAULT_REDIRECT_URI
                val scopes = call.argument<List<String>>("scopes")?.toTypedArray()
                    ?: arrayOf(
                        "app-remote-control",
                        "user-read-private",
                        "user-read-email",
                        "user-library-read",
                        "playlist-read-private",
                        "user-top-read",
                    )

                if (clientId.isEmpty()) {
                    result.error("MISSING_CLIENT_ID", "Spotify Client ID is required", null)
                    return
                }
                if (pendingAuthResult != null) {
                    result.error("AUTH_IN_PROGRESS", "Spotify authorization already open", null)
                    return
                }
                pendingAuthResult = result
                try {
                    val request = AuthorizationRequest.Builder(
                        clientId,
                        AuthorizationResponse.Type.TOKEN,
                        redirectUri,
                    )
                        .setScopes(scopes)
                        .setShowDialog(false)
                        .build()
                    AuthorizationClient.openLoginActivity(activity, AUTH_REQUEST_CODE, request)
                } catch (t: Throwable) {
                    pendingAuthResult = null
                    result.error("AUTH_LAUNCH_FAILED", t.message ?: "Unable to launch Spotify login", null)
                }
            }
            "connect" -> {
                val clientId = call.argument<String>("clientId")?.trim().orEmpty()
                val redirectUri = call.argument<String>("redirectUri")?.trim()
                    ?.takeIf { it.isNotEmpty() } ?: DEFAULT_REDIRECT_URI
                val showAuthView = call.argument<Boolean>("showAuthView") ?: true

                if (clientId.isEmpty()) {
                    result.error("MISSING_CLIENT_ID", "Spotify Client ID is required", null)
                    return
                }
                if (!isSpotifyAppInstalled(activity)) {
                    result.error(
                        "SPOTIFY_NOT_INSTALLED",
                        "Spotify app is not installed on this device.",
                        null,
                    )
                    return
                }

                disconnectInternal(notifyFlutter = false)

                val params = ConnectionParams.Builder(clientId)
                    .setRedirectUri(redirectUri)
                    .showAuthView(showAuthView)
                    .build()

                var completed = false
                SpotifyAppRemote.connect(
                    activity.applicationContext,
                    params,
                    object : Connector.ConnectionListener {
                        override fun onConnected(remote: SpotifyAppRemote) {
                            appRemote = remote
                            subscribeToPlayerState(remote)
                            emitConnectionChanged(connected = true, error = null)
                            if (!completed) {
                                completed = true
                                result.success(mapOf("connected" to true))
                            }
                        }

                        override fun onFailure(throwable: Throwable) {
                            appRemote = null
                            val msg = throwable.message ?: throwable.javaClass.simpleName
                            emitConnectionChanged(connected = false, error = msg)
                            if (!completed) {
                                completed = true
                                result.error("SPOTIFY_CONNECT_FAILED", msg, null)
                            }
                        }
                    },
                )
            }
            "disconnect" -> {
                disconnectInternal(notifyFlutter = true)
                result.success(true)
            }
            "getPlayerState" -> {
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                remote.playerApi.playerState
                    .setResultCallback { state -> result.success(playerStateToMap(state)) }
                    .setErrorCallback { err ->
                        result.error("PLAYER_STATE_ERROR", err.message ?: "Failed to read player state", null)
                    }
            }
            "playUri" -> {
                val uri = call.argument<String>("uri")?.trim().orEmpty()
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                if (uri.isEmpty()) {
                    result.error("INVALID_URI", "Spotify URI is required", null)
                    return
                }
                remote.playerApi.play(uri)
                    .setResultCallback { result.success(true) }
                    .setErrorCallback { err ->
                        result.error("PLAY_FAILED", err.message ?: "Failed to play Spotify URI", null)
                    }
            }
            "pause" -> {
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                remote.playerApi.pause()
                    .setResultCallback { result.success(true) }
                    .setErrorCallback { err ->
                        result.error("PAUSE_FAILED", err.message ?: "Failed to pause", null)
                    }
            }
            "resume" -> {
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                remote.playerApi.resume()
                    .setResultCallback { result.success(true) }
                    .setErrorCallback { err ->
                        result.error("RESUME_FAILED", err.message ?: "Failed to resume", null)
                    }
            }
            "skipNext" -> {
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                remote.playerApi.skipNext()
                    .setResultCallback { result.success(true) }
                    .setErrorCallback { err ->
                        result.error("SKIP_NEXT_FAILED", err.message ?: "Failed to skip next", null)
                    }
            }
            "skipPrevious" -> {
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                remote.playerApi.skipPrevious()
                    .setResultCallback { result.success(true) }
                    .setErrorCallback { err ->
                        result.error("SKIP_PREV_FAILED", err.message ?: "Failed to skip previous", null)
                    }
            }
            "seekTo" -> {
                val posMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                remote.playerApi.seekTo(posMs.coerceAtLeast(0L))
                    .setResultCallback { result.success(true) }
                    .setErrorCallback { err ->
                        result.error("SEEK_FAILED", err.message ?: "Failed to seek", null)
                    }
            }
            "toggleShuffle" -> {
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                remote.playerApi.toggleShuffle()
                    .setResultCallback { result.success(true) }
                    .setErrorCallback { err ->
                        result.error("SHUFFLE_FAILED", err.message ?: "Failed to toggle shuffle", null)
                    }
            }
            "toggleRepeat" -> {
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                remote.playerApi.toggleRepeat()
                    .setResultCallback { result.success(true) }
                    .setErrorCallback { err ->
                        result.error("REPEAT_FAILED", err.message ?: "Failed to toggle repeat", null)
                    }
            }
            "getUserCapabilities" -> {
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                remote.userApi.capabilities
                    .setResultCallback { caps: Capabilities ->
                        result.success(mapOf("canPlayOnDemand" to caps.canPlayOnDemand))
                    }
                    .setErrorCallback { err ->
                        result.error("CAPABILITIES_FAILED", err.message ?: "Failed to query capabilities", null)
                    }
            }
            "getRecommendedItems" -> {
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                val contentType = call.argument<String>("type")?.takeIf { it.isNotEmpty() }
                    ?: ContentApi.ContentType.DEFAULT
                remote.contentApi.getRecommendedContentItems(contentType)
                    .setResultCallback { listItems ->
                        val items = listItems.items?.toList().orEmpty()
                        for (item in items) {
                            cachedListItems[item.uri] = item
                        }
                        result.success(items.map(::listItemToMap))
                    }
                    .setErrorCallback { err ->
                        result.error("CONTENT_ERROR", err.message ?: "Failed to fetch recommended items", null)
                    }
            }
            "getChildrenOfItem" -> {
                val remote = connectedRemoteOrNull()
                if (remote == null) {
                    result.error("NOT_CONNECTED", "Spotify App Remote is not connected", null)
                    return
                }
                val uri = call.argument<String>("uri").orEmpty()
                val parent = cachedListItems[uri]
                if (parent == null) {
                    result.success(emptyList<Map<String, Any?>>())
                    return
                }
                val perPage = call.argument<Int>("perPage") ?: 25
                val offset = call.argument<Int>("offset") ?: 0
                remote.contentApi.getChildrenOfItem(parent, perPage, offset)
                    .setResultCallback { listItems ->
                        val items = listItems.items?.toList().orEmpty()
                        for (item in items) {
                            cachedListItems[item.uri] = item
                        }
                        result.success(items.map(::listItemToMap))
                    }
                    .setErrorCallback { err ->
                        result.error("CONTENT_CHILDREN_ERROR", err.message ?: "Failed to load children", null)
                    }
            }
            "getTrackImage" -> {
                val imageUriRaw = call.argument<String>("imageUri")?.trim().orEmpty()
                val remote = connectedRemoteOrNull()
                if ((remote == null) || imageUriRaw.isEmpty()) {
                    result.success(null)
                    return
                }
                remote.imagesApi.getImage(ImageUri(imageUriRaw), Image.Dimension.LARGE)
                    .setResultCallback { bitmap ->
                        val stream = ByteArrayOutputStream()
                        bitmap.compress(Bitmap.CompressFormat.PNG, 92, stream)
                        result.success(stream.toByteArray())
                    }
                    .setErrorCallback {
                        result.success(null)
                    }
            }
            else -> result.notImplemented()
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != AUTH_REQUEST_CODE) return false
        val pending = pendingAuthResult
        pendingAuthResult = null
        if (pending == null) return true

        val response = AuthorizationClient.getResponse(resultCode, data)
        when (response.type) {
            AuthorizationResponse.Type.TOKEN -> {
                pending.success(
                    mapOf(
                        "accessToken" to response.accessToken,
                        "expiresIn" to response.expiresIn,
                        "state" to response.state,
                    ),
                )
            }
            AuthorizationResponse.Type.CODE -> {
                pending.success(
                    mapOf(
                        "code" to response.code,
                        "state" to response.state,
                    ),
                )
            }
            AuthorizationResponse.Type.ERROR -> {
                pending.error(
                    "SPOTIFY_AUTH_ERROR",
                    response.error ?: "Spotify authentication failed",
                    null,
                )
            }
            else -> {
                pending.success(mapOf("cancelled" to true))
            }
        }
        return true
    }

    fun dispose() {
        pendingAuthResult = null
        disconnectInternal(notifyFlutter = false)
    }

    private fun connectedRemoteOrNull(): SpotifyAppRemote? {
        val remote = appRemote
        return if ((remote != null) && remote.isConnected) remote else null
    }

    @Suppress("UNCHECKED_CAST")
    private fun subscribeToPlayerState(remote: SpotifyAppRemote) {
        try {
            playerStateSubscription?.let {
                if (!it.isCanceled) it.cancel()
            }
        } catch (_: Throwable) {}

        playerStateSubscription = remote.playerApi.subscribeToPlayerState()
            .setEventCallback { state ->
                activity.runOnUiThread {
                    channel.invokeMethod("onPlayerStateChanged", playerStateToMap(state))
                }
            }
            .setErrorCallback { err ->
                emitConnectionChanged(connected = false, error = err.message)
            } as? Subscription<PlayerState>
    }

    private fun disconnectInternal(notifyFlutter: Boolean) {
        try {
            playerStateSubscription?.let {
                if (!it.isCanceled) it.cancel()
            }
        } catch (_: Throwable) {}
        playerStateSubscription = null

        appRemote?.let {
            try {
                SpotifyAppRemote.disconnect(it)
            } catch (_: Throwable) {}
        }
        appRemote = null
        cachedListItems.clear()

        if (notifyFlutter) {
            emitConnectionChanged(connected = false, error = null)
        }
    }

    private fun emitConnectionChanged(connected: Boolean, error: String?) {
        activity.runOnUiThread {
            channel.invokeMethod(
                "onConnectionChanged",
                mapOf(
                    "connected" to connected,
                    "error" to error,
                ),
            )
        }
    }

    private fun playerStateToMap(state: PlayerState): Map<String, Any?> {
        val track = state.track
        val repeatModeStr = when (state.playbackOptions.repeatMode) {
            Repeat.ALL -> "all"
            Repeat.ONE -> "one"
            else -> "off"
        }
        return mapOf(
            "trackName" to track?.name,
            "trackUri" to track?.uri,
            "artistName" to (track?.artists?.joinToString(", ") { it.name } ?: track?.artist?.name),
            "albumName" to track?.album?.name,
            "durationMs" to (track?.duration ?: 0L),
            "positionMs" to state.playbackPosition,
            "isPaused" to state.isPaused,
            "isShuffling" to state.playbackOptions.isShuffling,
            "repeatMode" to repeatModeStr,
            "imageUri" to track?.imageUri?.raw,
        )
    }

    private fun listItemToMap(item: ListItem): Map<String, Any?> {
        return mapOf(
            "id" to item.id,
            "uri" to item.uri,
            "title" to item.title,
            "subtitle" to item.subtitle,
            "playable" to item.playable,
            "hasChildren" to item.hasChildren,
            "imageUri" to item.imageUri?.raw,
        )
    }

    private fun isSpotifyAppInstalled(context: Context): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    SPOTIFY_PACKAGE,
                    PackageManager.PackageInfoFlags.of(0L),
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(SPOTIFY_PACKAGE, 0)
            }
            true
        } catch (_: Throwable) {
            false
        }
    }
}
