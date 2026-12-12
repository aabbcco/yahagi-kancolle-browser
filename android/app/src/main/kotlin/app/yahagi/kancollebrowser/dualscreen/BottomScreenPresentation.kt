package app.yahagi.kancollebrowser.dualscreen

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Presentation
import android.graphics.Color
import android.os.Bundle
import android.view.Display
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine

internal interface PresentationHost {
    val displayId: Int
    fun showSafely(): Boolean
    fun attachEngine(engine: FlutterEngine)
    fun detachEngine()
    fun setBrightness(value: Float?)
    fun setScreenOff(off: Boolean, onWake: () -> Unit)
    fun dismissSafely()
}

/**
 * Hosts a secondary FlutterView inside an android.app.Presentation on the bottom
 * Display with `FLAG_NOT_FOCUSABLE` so touches never steal input focus or trigger
 * `onWindowFocusChanged` / `onPause` on the primary game Activity (v1.3 §5.2, §5.7).
 */
internal class BottomScreenPresentation(
    activity: Activity,
    display: Display,
) : Presentation(activity, display), PresentationHost {

    override val displayId: Int = display.displayId

    private lateinit var rootContainer: FrameLayout
    private lateinit var flutterView: FlutterView
    private lateinit var screenOffOverlay: View
    private var attachedEngine: FlutterEngine? = null
    private var requestedBrightness: Float? = null
    private var screenOff: Boolean = false
    private var wakeCallback: (() -> Unit)? = null
    private var pendingWakeUp: Boolean = false

    @SuppressLint("ClickableViewAccessibility")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        window?.addFlags(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE)

        rootContainer = FrameLayout(context).apply {
            setBackgroundColor(Color.BLACK)
        }
        val textureView = FlutterTextureView(context)
        flutterView = FlutterView(context, textureView)
        rootContainer.addView(
            flutterView,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            ),
        )

        screenOffOverlay = View(context).apply {
            setBackgroundColor(Color.BLACK)
            visibility = if (screenOff) View.VISIBLE else View.GONE
            setOnTouchListener { _, event ->
                if (!screenOff) return@setOnTouchListener false
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        pendingWakeUp = true
                        true
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        if (pendingWakeUp) {
                            pendingWakeUp = false
                            setScreenOff(false) {}
                            wakeCallback?.invoke()
                        }
                        // Swallow the wake-up touch completely so it does not trigger
                        // any widget underneath.
                        true
                    }
                    else -> true
                }
            }
        }
        rootContainer.addView(
            screenOffOverlay,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            ),
        )

        setContentView(rootContainer)
        applyWindowBrightness()
        attachedEngine?.let { engine ->
            flutterView.attachToFlutterEngine(engine)
        }
    }

    override fun showSafely(): Boolean {
        return try {
            if (!isShowing) {
                show()
            }
            applyWindowBrightness()
            true
        } catch (_: Throwable) {
            false
        }
    }

    override fun attachEngine(engine: FlutterEngine) {
        if (attachedEngine === engine) return
        detachEngine()
        attachedEngine = engine
        if (::flutterView.isInitialized) {
            flutterView.attachToFlutterEngine(engine)
        }
    }

    override fun detachEngine() {
        attachedEngine = null
        if (::flutterView.isInitialized) {
            try {
                flutterView.detachFromFlutterEngine()
            } catch (_: Throwable) {
                // Ignore if already detached during teardown.
            }
        }
    }

    override fun setBrightness(value: Float?) {
        requestedBrightness = value?.coerceIn(0.05f, 1.0f)
        applyWindowBrightness()
    }

    override fun setScreenOff(off: Boolean, onWake: () -> Unit) {
        screenOff = off
        wakeCallback = if (off) onWake else null
        pendingWakeUp = false
        if (::screenOffOverlay.isInitialized) {
            screenOffOverlay.visibility = if (off) View.VISIBLE else View.GONE
        }
        applyWindowBrightness()
    }

    private fun applyWindowBrightness() {
        val currentWindow = window ?: return
        val params = currentWindow.attributes
        params.screenBrightness = when {
            screenOff -> 0f // BRIGHTNESS_OVERRIDE_OFF
            requestedBrightness != null -> requestedBrightness!!
            else -> WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        }
        currentWindow.attributes = params
    }

    override fun dismissSafely() {
        detachEngine()
        try {
            if (isShowing) {
                dismiss()
            }
        } catch (_: Throwable) {
            // Ignore InvalidDisplayException / WindowManager teardown races.
        }
    }
}
