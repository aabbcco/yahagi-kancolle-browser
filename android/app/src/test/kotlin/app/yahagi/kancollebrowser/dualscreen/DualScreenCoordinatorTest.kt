package app.yahagi.kancollebrowser.dualscreen

import io.flutter.embedding.engine.FlutterEngine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private class FakePresentationHost(
    override val displayId: Int,
    private val events: MutableList<String>,
) : PresentationHost {
    var wakeCallback: (() -> Unit)? = null
    var lastBrightness: Float? = null
    var screenOff: Boolean = false
    var showing: Boolean = false

    override fun showSafely(): Boolean {
        showing = true
        events += "presentation[$displayId].show"
        return true
    }

    override fun attachEngine(engine: FlutterEngine) {
        events += "presentation[$displayId].attach"
    }

    override fun detachEngine() {
        events += "presentation[$displayId].detach"
    }

    override fun setBrightness(value: Float?) {
        lastBrightness = value
    }

    override fun setScreenOff(off: Boolean, onWake: () -> Unit) {
        screenOff = off
        wakeCallback = if (off) onWake else null
    }

    override fun dismissSafely() {
        showing = false
        events += "presentation[$displayId].dismiss"
    }
}

private class FakeBottomEngineHandle(
    private val events: MutableList<String>,
) : BottomEngineHandle {
    var resumed = false
    var destroyed = false

    override fun attachTo(presentation: PresentationHost) {
        events += "engine.attachTo[${presentation.displayId}]"
    }

    override fun onResume() {
        resumed = true
        events += "engine.resume"
    }

    override fun onPause() {
        resumed = false
        events += "engine.pause"
    }

    override fun destroy() {
        destroyed = true
        events += "engine.destroy"
    }
}

private class FakeDualScreenEnvironment : DualScreenEnvironment {
    val events = mutableListOf<String>()
    var candidates: List<DisplayCandidate> = emptyList()
    val presentations = mutableMapOf<Int, FakePresentationHost>()
    var createdEngine: FakeBottomEngineHandle? = null

    override fun probeDisplays(): List<DisplayCandidate> = candidates

    override fun createPresentation(displayId: Int): PresentationHost? {
        return FakePresentationHost(displayId, events).also {
            presentations[displayId] = it
        }
    }

    override fun createEngine(relay: EngineMessageRelay): BottomEngineHandle {
        events += "engine.create"
        return FakeBottomEngineHandle(events).also { createdEngine = it }
    }
}

class DualScreenCoordinatorTest {
    private fun internalDisplay(displayId: Int = 2) = DisplayCandidate(
        displayId = displayId,
        name = "secondary",
        widthPx = 1280,
        heightPx = 960,
        densityDpi = 420,
        rotation = 0,
        refreshRate = 60f,
        flags = DualScreenRules.FLAG_PRESENTATION,
        displayType = DualScreenRules.TYPE_INTERNAL,
        hasTouchDigitizer = true,
    )

    @Test
    fun `replacing presentation detaches old view before showing new one`() {
        val env = FakeDualScreenEnvironment()
        env.candidates = listOf(internalDisplay(2))
        val snapshots = mutableListOf<DualScreenStatusSnapshot>()
        val sm = DualScreenStateMachine(env, EngineMessageRelay()) { snapshots += it }

        val first = sm.setEnabled(enabled = true, allowExternal = false)
        assertEquals(DualScreenNativeState.ACTIVE, first.state)
        assertEquals(2, first.displayId)

        env.candidates = listOf(internalDisplay(3))
        sm.onDisplayTopologyChanged()

        val detachIdx = env.events.indexOf("presentation[2].detach")
        val dismissIdx = env.events.indexOf("presentation[2].dismiss")
        val attachNewIdx = env.events.indexOf("engine.attachTo[3]")
        val showNewIdx = env.events.indexOf("presentation[3].show")

        assertTrue(detachIdx >= 0 && dismissIdx > detachIdx)
        assertTrue(attachNewIdx > dismissIdx)
        assertTrue(showNewIdx > attachNewIdx)
    }

    @Test
    fun `screen off pauses engine and wake touch resumes it`() {
        val env = FakeDualScreenEnvironment()
        env.candidates = listOf(internalDisplay(2))
        var lastSnapshot: DualScreenStatusSnapshot? = null
        val sm = DualScreenStateMachine(env, EngineMessageRelay()) { lastSnapshot = it }

        sm.setEnabled(enabled = true, allowExternal = false)
        sm.setScreenOff(true)
        assertEquals(DualScreenNativeState.SCREEN_OFF, lastSnapshot?.state)
        assertFalse(env.createdEngine!!.resumed)

        env.presentations[2]!!.wakeCallback?.invoke()
        assertEquals(DualScreenNativeState.ACTIVE, lastSnapshot?.state)
        assertTrue(env.createdEngine!!.resumed)
    }

    @Test
    fun `onDestroyBeforeSuper dismisses presentation and destroys engine`() {
        val env = FakeDualScreenEnvironment()
        env.candidates = listOf(internalDisplay(2))
        val sm = DualScreenStateMachine(env, EngineMessageRelay())

        sm.setEnabled(enabled = true, allowExternal = false)
        sm.onDestroyBeforeSuper()

        assertTrue(env.createdEngine!!.destroyed)
        assertFalse(env.presentations[2]!!.showing)
        val detachIdx = env.events.lastIndexOf("presentation[2].detach")
        val dismissIdx = env.events.lastIndexOf("presentation[2].dismiss")
        val destroyIdx = env.events.lastIndexOf("engine.destroy")
        assertTrue(detachIdx >= 0 && dismissIdx > detachIdx && destroyIdx > dismissIdx)
    }

    @Test
    fun `setEnabled false disables and destroys engine, brightness clamps, and onResume preserves screenOff`() {
        val env = FakeDualScreenEnvironment()
        env.candidates = listOf(internalDisplay(2))
        var lastSnapshot: DualScreenStatusSnapshot? = null
        val sm = DualScreenStateMachine(env, EngineMessageRelay()) { lastSnapshot = it }

        sm.setEnabled(enabled = true, allowExternal = false)
        assertEquals(DualScreenNativeState.ACTIVE, lastSnapshot?.state)
        val firstEngine = env.createdEngine!!
        val presentation = env.presentations[2]!!

        sm.setBrightness(0.01f)
        assertEquals(0.05f, presentation.lastBrightness)
        sm.setBrightness(null)
        assertEquals(null, presentation.lastBrightness)

        sm.onPause()
        assertEquals(DualScreenNativeState.PAUSED, lastSnapshot?.state)
        assertFalse(firstEngine.resumed)

        sm.onResume()
        assertEquals(DualScreenNativeState.ACTIVE, lastSnapshot?.state)
        assertTrue(firstEngine.resumed)

        sm.setScreenOff(true)
        assertEquals(DualScreenNativeState.SCREEN_OFF, lastSnapshot?.state)
        assertFalse(firstEngine.resumed)

        // Activity resume while screen is intentionally slept must stay SCREEN_OFF.
        sm.onResume()
        assertEquals(DualScreenNativeState.SCREEN_OFF, lastSnapshot?.state)
        assertFalse(firstEngine.resumed)

        presentation.wakeCallback?.invoke()
        assertEquals(DualScreenNativeState.ACTIVE, lastSnapshot?.state)
        assertTrue(firstEngine.resumed)

        val disabled = sm.setEnabled(enabled = false, allowExternal = false)
        assertEquals(DualScreenNativeState.DISABLED, disabled.state)
        assertTrue(firstEngine.destroyed)
        assertFalse(presentation.showing)
    }
}
