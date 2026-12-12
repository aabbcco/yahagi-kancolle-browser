package app.yahagi.kancollebrowser.dualscreen

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.JSONMethodCodec
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

internal interface SecondaryEngineControl {
    fun onResume()
    fun onPause()
    fun destroy()
}

/**
 * Owns the secondary FlutterEngine lifecycle (v1.3 §5.2).
 *
 * Uses `FlutterEngine(appOrActivityContext, null, false)` and strictly binds
 * `flutter/platform` no-op handler + relay BEFORE calling `executeDartEntrypoint`
 * so the secondary isolate cannot emit unhandled startup calls or drop `bridge.ready`.
 */
internal class BottomEngineHost(
    context: Context,
    private val relay: EngineMessageRelay,
) : SecondaryEngineControl {
    companion object {
        const val ENTRYPOINT_LIBRARY_URI =
            "package:yahagi_kancolle_browser/src/dualscreen/bottom_entrypoint.dart"
        const val ENTRYPOINT_FUNCTION = "bottomMain"
    }

    val engine: FlutterEngine
    private val platformChannel: MethodChannel
    private var destroyed = false

    init {
        val safeContext = context.applicationContext
        val flutterLoader = FlutterInjector.instance().flutterLoader()
        if (!flutterLoader.initialized()) {
            flutterLoader.startInitialization(safeContext)
        }
        flutterLoader.ensureInitializationComplete(safeContext, null)

        // Never pass a Presentation context into FlutterEngine.
        engine = FlutterEngine(safeContext, null, false)
        val messenger = engine.dartExecutor.binaryMessenger

        // Prevent MaterialApp / SystemChrome in the bottom engine from failing
        // or mutating primary Activity window chrome.
        platformChannel = MethodChannel(
            messenger,
            "flutter/platform",
            JSONMethodCodec.INSTANCE,
        )
        platformChannel.setMethodCallHandler { call, result ->
            if (call.method == "Clipboard.setData") {
                val text = when (val args = call.arguments) {
                    is JSONObject -> args.optString("text", "")
                    is Map<*, *> -> args["text"]?.toString()
                    else -> null
                }
                if (text != null) {
                    val clipboard =
                        safeContext.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                    clipboard?.setPrimaryClip(ClipData.newPlainText("yahagi", text))
                }
            }
            result.success(null)
        }

        relay.attachSecondary(FlutterRelayMessenger(messenger))

        val entrypoint = DartExecutor.DartEntrypoint(
            flutterLoader.findAppBundlePath(),
            ENTRYPOINT_LIBRARY_URI,
            ENTRYPOINT_FUNCTION,
        )
        engine.dartExecutor.executeDartEntrypoint(entrypoint)
    }

    override fun onResume() {
        if (destroyed) return
        engine.lifecycleChannel.appIsResumed()
    }

    override fun onPause() {
        if (destroyed) return
        engine.lifecycleChannel.appIsInactive()
    }

    override fun destroy() {
        if (destroyed) return
        destroyed = true
        relay.detachSecondary()
        platformChannel.setMethodCallHandler(null)
        engine.lifecycleChannel.appIsDetached()
        engine.destroy()
    }
}
