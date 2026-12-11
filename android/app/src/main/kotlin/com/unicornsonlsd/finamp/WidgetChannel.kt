package com.unicornsonlsd.finamp

import android.content.Context
import android.util.Log
import androidx.glance.appwidget.updateAll
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume

/** Lets Dart ask for an immediate widget redraw, and lets the widget send commands to Dart. */
object WidgetChannel {
    private const val CHANNEL = "com.unicornsonlsd.finamp/home_widget"
    private const val LOG_TAG = "HomeWidgetChannel"
    private val scope = CoroutineScope(Dispatchers.Default)

    @Volatile
    private var messenger: BinaryMessenger? = null

    fun register(engine: FlutterEngine, context: Context) {
        val app = context.applicationContext
        messenger = engine.dartExecutor.binaryMessenger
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

    /** Runs a command in the Flutter app. Returns true only if Dart handled it. */
    suspend fun callDart(method: String): Boolean {
        val m = messenger ?: return false
        return withTimeoutOrNull(1500) {
            withContext(Dispatchers.Main) {
                suspendCancellableCoroutine<Boolean> { cont ->
                    try {
                        MethodChannel(m, CHANNEL).invokeMethod(
                            method,
                            null,
                            object : MethodChannel.Result {
                                override fun success(result: Any?) {
                                    if (cont.isActive) cont.resume(true)
                                }

                                override fun error(code: String, message: String?, details: Any?) {
                                    Log.w(LOG_TAG, "Dart command $method failed: $code $message")
                                    if (cont.isActive) cont.resume(false)
                                }

                                override fun notImplemented() {
                                    if (cont.isActive) cont.resume(false)
                                }
                            },
                        )
                    } catch (e: Exception) {
                        Log.w(LOG_TAG, "Could not call Dart: $method", e)
                        if (cont.isActive) cont.resume(false)
                    }
                }
            }
        } ?: false
    }
}
