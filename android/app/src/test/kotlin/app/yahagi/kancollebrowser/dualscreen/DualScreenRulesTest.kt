package app.yahagi.kancollebrowser.dualscreen

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DualScreenRulesTest {
    private fun candidate(
        displayId: Int = 2,
        widthPx: Int = 1280,
        heightPx: Int = 960,
        flags: Int = DualScreenRules.FLAG_PRESENTATION,
        displayType: Int? = DualScreenRules.TYPE_INTERNAL,
        hasTouchDigitizer: Boolean = true,
    ): DisplayCandidate = DisplayCandidate(
        displayId = displayId,
        name = "secondary-$displayId",
        widthPx = widthPx,
        heightPx = heightPx,
        densityDpi = 420,
        rotation = 0,
        refreshRate = 60f,
        flags = flags,
        displayType = displayType,
        hasTouchDigitizer = hasTouchDigitizer,
    )

    @Test
    fun `matches standard 4 by 3 landscape and rotated portrait panels`() {
        assertTrue(DualScreenRules.isFourByThreeAspect(1280, 960))
        assertTrue(DualScreenRules.isFourByThreeAspect(960, 1280))
        assertTrue(DualScreenRules.isFourByThreeAspect(1080, 1440))
        assertFalse(DualScreenRules.isFourByThreeAspect(1920, 1080))
        assertFalse(DualScreenRules.isFourByThreeAspect(0, 960))
    }

    @Test
    fun `touch digitizer matches transposed axes for rotated portrait panel`() {
        val portraitDigitizer = listOf(TouchAxisInfo(rangeX = 959f, rangeY = 1279f))
        assertTrue(DualScreenRules.matchesTouchDigitizer(1280, 960, portraitDigitizer))
        assertTrue(DualScreenRules.matchesTouchDigitizer(960, 1280, portraitDigitizer))
        assertFalse(DualScreenRules.matchesTouchDigitizer(1920, 1080, portraitDigitizer))
    }

    @Test
    fun `rejects non-internal and external presentation displays when allowExternal is false`() {
        val externalHdmi = candidate(displayType = 2 /* TYPE_HDMI */, widthPx = 1920, heightPx = 1080)
        val match = DualScreenRules.findBottomDisplay(listOf(externalHdmi), allowExternal = false)
        assertNull(match.candidate)
        assertEquals(DualScreenReason.NOT_INTERNAL, match.reason)

        val allowed = DualScreenRules.findBottomDisplay(listOf(externalHdmi), allowExternal = true)
        assertNotNull(allowed.candidate)
        assertEquals(DualScreenReason.SUPPORTED, allowed.reason)
    }

    @Test
    fun `android 16 reflection fallback accepts public presentation with touch digitizer when type is null`() {
        val internalFallback = candidate(
            displayId = 3,
            displayType = null,
            flags = DualScreenRules.FLAG_PRESENTATION,
            hasTouchDigitizer = true,
        )
        val match = DualScreenRules.findBottomDisplay(listOf(internalFallback), allowExternal = false)
        assertNotNull(match.candidate)
        assertEquals(3, match.candidate?.displayId)
        assertEquals(DualScreenReason.SUPPORTED, match.reason)

        val privateVirtual = candidate(
            displayId = 4,
            displayType = null,
            flags = DualScreenRules.FLAG_PRESENTATION or DualScreenRules.FLAG_PRIVATE,
            hasTouchDigitizer = true,
        )
        val rejectedPrivate = DualScreenRules.findBottomDisplay(listOf(privateVirtual), allowExternal = false)
        assertNull(rejectedPrivate.candidate)
        assertEquals(DualScreenReason.NOT_INTERNAL, rejectedPrivate.reason)

        val externalWithoutTouch = candidate(
            displayId = 5,
            displayType = null,
            flags = DualScreenRules.FLAG_PRESENTATION,
            hasTouchDigitizer = false,
        )
        val rejectedNoTouch = DualScreenRules.findBottomDisplay(listOf(externalWithoutTouch), allowExternal = false)
        assertNull(rejectedNoTouch.candidate)
        assertEquals(DualScreenReason.NO_TOUCH_DIGITIZER, rejectedNoTouch.reason)
    }

    @Test
    fun `prefers built-in 4 by 3 internal display over secondary default and external candidates`() {
        val primaryDefault = candidate(displayId = 0, widthPx = 1920, heightPx = 1080, flags = 0)
        val nonPresentation = candidate(displayId = 1, flags = 0)
        val builtIn = candidate(displayId = 2, widthPx = 960, heightPx = 1280)
        val match = DualScreenRules.findBottomDisplay(
            listOf(primaryDefault, nonPresentation, builtIn),
            allowExternal = false,
        )
        assertEquals(2, match.candidate?.displayId)
        assertEquals(DualScreenReason.SUPPORTED, match.reason)
    }
}
