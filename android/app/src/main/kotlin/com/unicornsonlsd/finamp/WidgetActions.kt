package com.unicornsonlsd.finamp

import android.content.ComponentName
import android.content.Context
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.session.MediaControllerCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import androidx.glance.GlanceId
import androidx.glance.action.ActionParameters
import androidx.glance.appwidget.action.ActionCallback
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlin.coroutines.resume

/** Sends shuffle/repeat changes to Finamp without opening the app. */
object WidgetPlaybackControl {
    private const val AUDIO_SERVICE = "com.ryanheise.audioservice.AudioService"

    // The widget runs inside the app process, so the running audio service can be reached directly.
    private fun directController(): MediaControllerCompat? {
        return try {
            val cls = Class.forName(AUDIO_SERVICE)
            val service = cls.getDeclaredField("instance").apply { isAccessible = true }.get(null)
                ?: return null
            val session = cls.getDeclaredField("mediaSession").apply { isAccessible = true }.get(service)
                as? MediaSessionCompat ?: return null
            session.controller
        } catch (e: Exception) {
            null
        }
    }

    private suspend fun withController(context: Context, block: (MediaControllerCompat) -> Unit) {
        val direct = directController()
        if (direct != null) {
            block(direct)
            return
        }
        val app = context.applicationContext
        withContext(Dispatchers.Main) {
            suspendCancellableCoroutine<Unit> { cont ->
                var browser: MediaBrowserCompat? = null
                browser = MediaBrowserCompat(
                    app,
                    ComponentName(app.packageName, AUDIO_SERVICE),
                    object : MediaBrowserCompat.ConnectionCallback() {
                        override fun onConnected() {
                            val token = browser?.sessionToken
                            if (token != null) {
                                runCatching { block(MediaControllerCompat(app, token)) }
                            }
                            browser?.disconnect()
                            if (cont.isActive) cont.resume(Unit)
                        }

                        override fun onConnectionFailed() {
                            if (cont.isActive) cont.resume(Unit)
                        }
                    },
                    null,
                )
                browser?.connect()
            }
        }
    }

    suspend fun toggleShuffle(context: Context) {
        // Preferred path: run the same code the in-app shuffle button uses.
        if (WidgetChannel.callDart("toggleShuffle")) return
        val mode = if (WidgetData.load(context).isShuffled) {
            PlaybackStateCompat.SHUFFLE_MODE_NONE
        } else {
            PlaybackStateCompat.SHUFFLE_MODE_ALL
        }
        withController(context) { it.transportControls.setShuffleMode(mode) }
    }

    suspend fun cycleRepeat(context: Context) {
        if (WidgetChannel.callDart("toggleRepeat")) return
        val mode = when (WidgetData.load(context).repeatMode) {
            "none" -> PlaybackStateCompat.REPEAT_MODE_ALL
            "all" -> PlaybackStateCompat.REPEAT_MODE_ONE
            else -> PlaybackStateCompat.REPEAT_MODE_NONE
        }
        withController(context) { it.transportControls.setRepeatMode(mode) }
    }
}

class ToggleShuffleAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        WidgetPlaybackControl.toggleShuffle(context)
    }
}

class ToggleRepeatAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        WidgetPlaybackControl.cycleRepeat(context)
    }
}
