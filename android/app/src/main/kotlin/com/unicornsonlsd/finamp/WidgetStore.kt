package com.unicornsonlsd.finamp

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withContext
import org.json.JSONArray

/** One recently played album, playlist or artist shown as a square tile. */
data class RecentTile(val id: String, val name: String, val bitmap: Bitmap?)

data class WidgetSnapshot(val data: WidgetData, val art: ResolvedArt, val recents: List<RecentTile>)

/**
 * Holds the latest widget content. The widget collects [state] inside its composition,
 * because Glance does not re-run provideGlance on update() while a session is still active.
 */
object WidgetStore {
    private const val RECENTS_KEY = "flutter.finamp_widget_recents"
    private const val TILE_PX = 128
    private const val MAX_TILES = 9

    private val _state = MutableStateFlow<WidgetSnapshot?>(null)
    val state: StateFlow<WidgetSnapshot?> = _state

    suspend fun refresh(context: Context) {
        val app = context.applicationContext
        val snapshot = withContext(Dispatchers.IO) {
            val data = WidgetData.load(app)
            WidgetSnapshot(data, WidgetArt.resolve(app, data.artUri), loadRecents(app))
        }
        _state.value = snapshot
    }

    private fun loadRecents(context: Context): List<RecentTile> {
        val raw = context.getSharedPreferences(WidgetKeys.FLUTTER_PREFS, Context.MODE_PRIVATE)
            .getString(RECENTS_KEY, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            (0 until minOf(array.length(), MAX_TILES)).map { i ->
                val o = array.getJSONObject(i)
                RecentTile(o.getString("id"), o.optString("name"), decodeTile(o.optString("image")))
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    private fun decodeTile(path: String): Bitmap? {
        if (path.isEmpty()) return null
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= TILE_PX && bounds.outHeight / (sample * 2) >= TILE_PX) {
                sample *= 2
            }
            BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
        } catch (e: Exception) {
            null
        }
    }
}
