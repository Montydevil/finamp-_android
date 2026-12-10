package com.unicornsonlsd.finamp

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withContext
import java.util.concurrent.atomic.AtomicInteger

data class WidgetSnapshot(val data: WidgetData, val art: ResolvedArt, val debug: String)

/**
 * Holds the latest widget content. The widget collects [state] inside its composition,
 * because Glance does not re-run provideGlance on update() while a session is still active.
 */
object WidgetStore {
    private val _state = MutableStateFlow<WidgetSnapshot?>(null)
    val state: StateFlow<WidgetSnapshot?> = _state
    private val refreshCount = AtomicInteger(0)

    suspend fun refresh(context: Context) {
        val app = context.applicationContext
        val snapshot = withContext(Dispatchers.IO) {
            val data = WidgetData.load(app)
            val art = WidgetArt.resolve(app, data.artUri)
            val tick = app.getSharedPreferences(WidgetKeys.FLUTTER_PREFS, Context.MODE_PRIVATE)
                .getString(WidgetKeys.TICK, "-") ?: "-"
            val n = refreshCount.incrementAndGet()
            val debug = "n=$n tick=${tick.takeLast(5)} st=${data.state} art=${if (art.bitmap != null) "y" else "n"}"
            WidgetSnapshot(data, art, debug)
        }
        _state.value = snapshot
    }
}
