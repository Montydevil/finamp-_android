package com.unicornsonlsd.finamp

import android.content.Context
import android.util.Log
import androidx.glance.appwidget.updateAll
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/** Lets Dart ask for an immediate widget redraw after it has saved new playback state. */
object WidgetChannel {
    private const val CHANNEL = "com.unicornsonlsd.finamp/home_widget"
    private const val LOG_TAG = "HomeWidgetChannel"
    private val scope = CoroutineScope(Dispatchers.Default)

    fun register(engine: FlutterEngine, context: Context) {
        val app = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    scope.launch {
                        try {
                            WidgetStore.refresh(app)
                            FinampWidget().updateAll(app)
                        } catch (e: Exception) {
                            Log.e(LOG_TAG, "Widget update failed", e)
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
