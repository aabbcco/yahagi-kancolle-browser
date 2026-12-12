package app.yahagi.kancollebrowser.dualscreen

import android.content.Context
import android.graphics.Point
import android.hardware.display.DisplayManager
import android.hardware.input.InputManager
import android.view.Display
import android.view.InputDevice
import android.view.MotionEvent
import java.lang.reflect.Method

internal class DisplayProbe(context: Context) {
    private val appContext = context.applicationContext
    private val displayManager =
        appContext.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
    private val inputManager =
        appContext.getSystemService(Context.INPUT_SERVICE) as? InputManager

    private val getTypeMethod: Method? by lazy {
        try {
            Display::class.java.getMethod("getType")
        } catch (_: Throwable) {
            null
        }
    }

    fun touchAxes(): List<TouchAxisInfo> {
        val manager = inputManager ?: return emptyList()
        val axes = mutableListOf<TouchAxisInfo>()
        for (deviceId in manager.inputDeviceIds) {
            val device = manager.getInputDevice(deviceId) ?: continue
            if ((device.sources and InputDevice.SOURCE_TOUCHSCREEN) != InputDevice.SOURCE_TOUCHSCREEN) {
                continue
            }
            val rangeX = device.getMotionRange(MotionEvent.AXIS_X) ?: continue
            val rangeY = device.getMotionRange(MotionEvent.AXIS_Y) ?: continue
            // Span can be max - min + 1 on some digitizers or max - min on others;
            // tolerance in DualScreenRules covers 1px/fractional differences.
            axes.add(
                TouchAxisInfo(
                    rangeX = rangeX.range,
                    rangeY = rangeY.range,
                ),
            )
        }
        return axes
    }

    fun probeCandidates(): List<DisplayCandidate> {
        val manager = displayManager ?: return emptyList()
        val rawDisplays = linkedMapOf<Int, Display>()
        for (display in manager.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION)) {
            rawDisplays[display.displayId] = display
        }
        for (display in manager.displays) {
            rawDisplays.putIfAbsent(display.displayId, display)
        }
        val axes = touchAxes()
        return rawDisplays.values.map { display -> toCandidate(display, axes) }
    }

    fun findDisplayById(displayId: Int): Display? {
        return displayManager?.getDisplay(displayId)
    }

    fun registerListener(listener: DisplayManager.DisplayListener, handler: android.os.Handler) {
        displayManager?.registerDisplayListener(listener, handler)
    }

    fun unregisterListener(listener: DisplayManager.DisplayListener) {
        displayManager?.unregisterDisplayListener(listener)
    }

    private fun toCandidate(display: Display, axes: List<TouchAxisInfo>): DisplayCandidate {
        val (widthPx, heightPx) = readPixelSize(display)
        val densityDpi = readDensityDpi(display)
        val displayType = reflectDisplayType(display)
        val hasTouch = DualScreenRules.matchesTouchDigitizer(widthPx, heightPx, axes)
        return DisplayCandidate(
            displayId = display.displayId,
            name = display.name ?: "",
            widthPx = widthPx,
            heightPx = heightPx,
            densityDpi = densityDpi,
            rotation = display.rotation,
            refreshRate = display.refreshRate,
            flags = display.flags,
            displayType = displayType,
            hasTouchDigitizer = hasTouch,
        )
    }

    @Suppress("DEPRECATION")
    private fun readPixelSize(display: Display): Pair<Int, Int> {
        val mode = display.mode
        if (mode.physicalWidth > 0 && mode.physicalHeight > 0) {
            return mode.physicalWidth to mode.physicalHeight
        }
        val size = Point()
        display.getRealSize(size)
        return size.x to size.y
    }

    @Suppress("DEPRECATION")
    private fun readDensityDpi(display: Display): Int {
        val metrics = android.util.DisplayMetrics()
        display.getRealMetrics(metrics)
        return metrics.densityDpi
    }

    private fun reflectDisplayType(display: Display): Int? {
        return try {
            (getTypeMethod?.invoke(display) as? Number)?.toInt()
        } catch (_: Throwable) {
            null
        }
    }
}
