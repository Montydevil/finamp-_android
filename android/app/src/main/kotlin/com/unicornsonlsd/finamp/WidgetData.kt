package com.unicornsonlsd.finamp

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.SharedPreferences
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.core.graphics.ColorUtils
import androidx.glance.appwidget.updateAll
import androidx.palette.graphics.Palette
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.io.File
import java.net.URL

/** Keys written by lib/services/home_widget_service.dart through shared_preferences ("flutter." prefix). */
object WidgetKeys {
    const val FLUTTER_PREFS = "FlutterSharedPreferences"
    const val TITLE = "flutter.finamp_widget_title"
    const val ARTIST = "flutter.finamp_widget_artist"
    const val ART_URI = "flutter.finamp_widget_art_uri"
    const val STATE = "flutter.finamp_widget_state"
    const val SHUFFLE = "flutter.finamp_widget_shuffle"
    const val REPEAT = "flutter.finamp_widget_repeat"
    const val TICK = "flutter.finamp_widget_tick"
}

/** state is one of: none, stopped, paused, playing */
data class WidgetData(
    val title: String,
    val artist: String,
    val artUri: String,
    val state: String,
    val isShuffled: Boolean = false,
    val repeatMode: String = "none",
) {
    val hasTrack: Boolean get() = title.isNotEmpty()
    val isPlaying: Boolean get() = state == "playing"

    companion object {
        fun load(context: Context): WidgetData {
            val p = context.getSharedPreferences(WidgetKeys.FLUTTER_PREFS, Context.MODE_PRIVATE)
            return WidgetData(
                title = p.getString(WidgetKeys.TITLE, "") ?: "",
                artist = p.getString(WidgetKeys.ARTIST, "") ?: "",
                artUri = p.getString(WidgetKeys.ART_URI, "") ?: "",
                state = p.getString(WidgetKeys.STATE, "none") ?: "none",
                isShuffled = p.getBoolean(WidgetKeys.SHUFFLE, false),
                repeatMode = p.getString(WidgetKeys.REPEAT, "none") ?: "none",
            )
        }
    }
}

data class ResolvedArt(val bitmap: Bitmap?, val accent: Int?)

object WidgetArt {
    private const val NATIVE_PREFS = "finamp_widget_native"
    private const val CACHE_FILE = "widget_art.png"
    private const val MAX_PX = 320

    /** Loads the current cover (content:// URIs come from MediaItemContentProvider) and caches the last one. */
    fun resolve(context: Context, uri: String): ResolvedArt {
        val prefs = context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
        val cacheFile = File(context.cacheDir, CACHE_FILE)
        if (uri.isNotEmpty() && (uri != prefs.getString("uri", null) || !cacheFile.exists())) {
            val bmp = decode(context, uri)
            if (bmp != null) {
                val accent = accentOf(bmp)
                runCatching {
                    cacheFile.outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
                }
                prefs.edit().putString("uri", uri).putInt("accent", accent).apply()
                return ResolvedArt(bmp, accent)
            }
        }
        val cached = if (cacheFile.exists()) BitmapFactory.decodeFile(cacheFile.absolutePath) else null
        val accent = if (prefs.contains("accent")) prefs.getInt("accent", 0) else null
        return ResolvedArt(cached, accent)
    }

    private fun decode(context: Context, uriString: String): Bitmap? = try {
        val uri = Uri.parse(uriString)
        fun open() = if (uri.scheme == "http" || uri.scheme == "https") {
            URL(uriString).openStream()
        } else {
            context.contentResolver.openInputStream(uri)
        }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        open()?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= MAX_PX && bounds.outHeight / (sample * 2) >= MAX_PX) {
            sample *= 2
        }
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        open()?.use { BitmapFactory.decodeStream(it, null, opts) }
    } catch (e: Exception) {
        null
    }

    /** Muted swatch first (same idea as Kustom's bp(muted)), dominant as fallback. */
    private fun accentOf(bmp: Bitmap): Int {
        val palette = Palette.from(bmp).generate()
        val color = palette.getMutedColor(palette.getDominantColor(0xFF6B6B6B.toInt()))
        return color or 0xFF000000.toInt()
    }

    /** Black or white, whichever has the better contrast on [background]. */
    fun onColor(background: Int): Int {
        val white = 0xFFFFFFFF.toInt()
        val black = 0xFF000000.toInt()
        return if (ColorUtils.calculateContrast(white, background) >= ColorUtils.calculateContrast(black, background)) {
            white
        } else {
            black
        }
    }
}

object WidgetBridge {
    private var listener: SharedPreferences.OnSharedPreferenceChangeListener? = null
    private val scope = CoroutineScope(Dispatchers.Default)

    @Synchronized
    fun start(context: Context) {
        if (listener != null) return
        val app = context.applicationContext
        val prefs = app.getSharedPreferences(WidgetKeys.FLUTTER_PREFS, Context.MODE_PRIVATE)
        // SharedPreferences only keeps a weak reference, so hold the listener in this object.
        val l = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
            if (key == WidgetKeys.TICK) {
                scope.launch { FinampWidget().updateAll(app) }
            }
        }
        listener = l
        prefs.registerOnSharedPreferenceChangeListener(l)
    }
}

/** Empty provider whose only job is to start [WidgetBridge] when the app process starts. */
class WidgetBridgeInitializer : ContentProvider() {
    override fun onCreate(): Boolean {
        context?.let { WidgetBridge.start(it) }
        return true
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun getType(uri: Uri): String? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int = 0
}
