package app.yahagi.kancollebrowser.dualscreen

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Control MethodChannel bridging primary Dart settings to DualScreenCoordinator.
 * Never inspects state/command relay payloads (v1.3 §4.2, §6.2).
 */
internal class DualScreenChannel(
    messenger: BinaryMessenger,
    private val coordinator: DualScreenCoordinator,
) : MethodChannel.MethodCallHandler {
    companion object {
        const val METHOD_CHANNEL_NAME = "app.yahagi.kancollebrowser/dualscreen"
    }

    private val channel = MethodChannel(messenger, METHOD_CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var disposed = false

    init {
        channel.setMethodCallHandler(this)
    }

    fun emitDisplayChanged(snapshot: DualScreenStatusSnapshot) {
        if (disposed) return
        val emit = {
            if (!disposed) {
                try {
                    channel.invokeMethod("onDisplayChanged", snapshot.toWireMap())
                } catch (_: Throwable) {
                    // Ignore when primary engine is tearing down.
                }
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            emit()
        } else {
            mainHandler.post(emit)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStatus" -> {
                result.success(coordinator.getStatus().toWireMap())
            }
            "setEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                val allowExternal = call.argument<Boolean>("allowExternal") ?: false
                val snapshot = coordinator.setEnabled(enabled, allowExternal)
                result.success(snapshot.toWireMap())
            }
            "setBrightness" -> {
                val raw = call.argument<Number>("value")?.toFloat()
                coordinator.setBrightness(raw)
                result.success(mapOf("ok" to true))
            }
            "setScreenOff" -> {
                val off = call.argument<Boolean>("off") ?: false
                coordinator.setScreenOff(off)
                result.success(mapOf("ok" to true))
            }
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
    }
}
