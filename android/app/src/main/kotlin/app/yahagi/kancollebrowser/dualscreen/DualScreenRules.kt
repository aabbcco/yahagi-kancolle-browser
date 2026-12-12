package app.yahagi.kancollebrowser.dualscreen

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Pure-Kotlin secondary display classification rules (v1.3 §5.1).
 * Kept free of Android framework classes so JVM unit tests run directly.
 */
internal enum class DualScreenReason(val wireName: String) {
    SUPPORTED("supported"),
    NO_SECONDARY_DISPLAY("no_secondary_display"),
    NOT_PRESENTATION("not_presentation"),
    NOT_INTERNAL("not_internal"),
    NO_TOUCH_DIGITIZER("no_touch_digitizer"),
    ASPECT_NOT_4_3("aspect_not_4_3"),
}

internal data class TouchAxisInfo(
    val rangeX: Float,
    val rangeY: Float,
)

internal data class DisplayCandidate(
    val displayId: Int,
    val name: String,
    val widthPx: Int,
    val heightPx: Int,
    val densityDpi: Int,
    val rotation: Int,
    val refreshRate: Float,
    val flags: Int,
    val displayType: Int?,
    val hasTouchDigitizer: Boolean,
) {
    val isDefault: Boolean
        get() = displayId == DualScreenRules.DEFAULT_DISPLAY_ID
}

internal data class BottomDisplayMatch(
    val candidate: DisplayCandidate?,
    val reason: DualScreenReason,
    val hasTouch: Boolean,
)

internal object DualScreenRules {
    const val DEFAULT_DISPLAY_ID = 0

    // Android Display.TYPE_INTERNAL hidden API value. Defined as an explicit
    // constant so compilation never depends on hidden SDK symbols.
    const val TYPE_INTERNAL = 1

    // Android Display.FLAG_PRIVATE = 1 shl 2, Display.FLAG_PRESENTATION = 1 shl 3.
    const val FLAG_PRIVATE = 1 shl 2
    const val FLAG_PRESENTATION = 1 shl 3

    private const val FOUR_BY_THREE = 4.0 / 3.0

    fun isFourByThreeAspect(
        widthPx: Int,
        heightPx: Int,
        tolerance: Double = 0.02,
    ): Boolean {
        if (widthPx <= 0 || heightPx <= 0) return false
        val longSide = max(widthPx, heightPx).toDouble()
        val shortSide = min(widthPx, heightPx).toDouble()
        val ratio = longSide / shortSide
        return abs(ratio - FOUR_BY_THREE) <= FOUR_BY_THREE * tolerance
    }

    /**
     * Checks whether any touch digitizer axis range matches the display bounds,
     * allowing transposed orientation for naturally portrait secondary panels
     * rotated 90/270 degrees.
     */
    fun matchesTouchDigitizer(
        widthPx: Int,
        heightPx: Int,
        axes: List<TouchAxisInfo>,
        toleranceRatio: Double = 0.05,
    ): Boolean {
        if (widthPx <= 0 || heightPx <= 0 || axes.isEmpty()) return false
        val w = widthPx.toDouble()
        val h = heightPx.toDouble()
        return axes.any { axis ->
            if (axis.rangeX <= 0f || axis.rangeY <= 0f) {
                false
            } else {
                val directMatch = withinRatio(axis.rangeX.toDouble(), w, toleranceRatio) &&
                    withinRatio(axis.rangeY.toDouble(), h, toleranceRatio)
                val transposedMatch = withinRatio(axis.rangeX.toDouble(), h, toleranceRatio) &&
                    withinRatio(axis.rangeY.toDouble(), w, toleranceRatio)
                directMatch || transposedMatch
            }
        }
    }

    private fun withinRatio(actual: Double, expected: Double, toleranceRatio: Double): Boolean {
        if (expected <= 0.0) return false
        return abs(actual - expected) <= expected * toleranceRatio
    }

    fun evaluateCandidate(
        candidate: DisplayCandidate,
        allowExternal: Boolean,
    ): DualScreenReason {
        if (candidate.isDefault || candidate.widthPx <= 0 || candidate.heightPx <= 0) {
            return DualScreenReason.NO_SECONDARY_DISPLAY
        }
        val isPresentation = (candidate.flags and FLAG_PRESENTATION) != 0
        if (!allowExternal && !isPresentation) {
            return DualScreenReason.NOT_PRESENTATION
        }
        if ((candidate.flags and FLAG_PRIVATE) != 0) {
            return DualScreenReason.NOT_INTERNAL
        }
        if (!allowExternal) {
            val type = candidate.displayType
            if (type != null) {
                if (type != TYPE_INTERNAL) {
                    return DualScreenReason.NOT_INTERNAL
                }
            }
            // Both when Display.getType() succeeds and on Android 16 when
            // reflection is blocked (displayType == null), require touch digitizer.
            if (!candidate.hasTouchDigitizer) {
                return DualScreenReason.NO_TOUCH_DIGITIZER
            }
            if (!isFourByThreeAspect(candidate.widthPx, candidate.heightPx)) {
                return DualScreenReason.ASPECT_NOT_4_3
            }
        }
        return DualScreenReason.SUPPORTED
    }

    fun findBottomDisplay(
        candidates: List<DisplayCandidate>,
        allowExternal: Boolean,
    ): BottomDisplayMatch {
        val nonDefault = candidates.filter { !it.isDefault && it.widthPx > 0 && it.heightPx > 0 }
        if (nonDefault.isEmpty()) {
            return BottomDisplayMatch(
                candidate = null,
                reason = DualScreenReason.NO_SECONDARY_DISPLAY,
                hasTouch = false,
            )
        }

        val eligible = nonDefault
            .filter { evaluateCandidate(it, allowExternal) == DualScreenReason.SUPPORTED }
            .sortedWith(
                compareByDescending<DisplayCandidate> { it.displayType == TYPE_INTERNAL }
                    .thenByDescending { isFourByThreeAspect(it.widthPx, it.heightPx) }
                    .thenByDescending { it.hasTouchDigitizer }
                    .thenBy { it.displayId },
            )

        if (eligible.isNotEmpty()) {
            val chosen = eligible.first()
            return BottomDisplayMatch(
                candidate = chosen,
                reason = DualScreenReason.SUPPORTED,
                hasTouch = chosen.hasTouchDigitizer,
            )
        }

        // Report the most informative rejection reason from non-default displays.
        val bestFailure = nonDefault.first()
        return BottomDisplayMatch(
            candidate = null,
            reason = evaluateCandidate(bestFailure, allowExternal),
            hasTouch = nonDefault.any { it.hasTouchDigitizer },
        )
    }
}
