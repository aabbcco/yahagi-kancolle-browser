package app.yahagi.kancollebrowser.dualscreen

import android.app.Activity
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger

internal enum class DualScreenNativeState(val wireName: String) {
    UNSUPPORTED("unsupported"),
    DISABLED("disabled"),
    ACTIVE("active"),
    PAUSED("paused"),
    SCREEN_OFF("screen_off"),
}

internal data class DualScreenStatusSnapshot(
    val supported: Boolean,
    val reason: DualScreenReason,
    val displayId: Int?,
    val widthPx: Int,
    val heightPx: Int,
    val densityDpi: Int,
    val rotation: Int,
    val hasTouch: Boolean,
    val state: DualScreenNativeState,
    val brightness: Float?,
    val screenOff: Boolean,
) {
    fun toWireMap(): Map<String, Any?> = mapOf(
        "supported" to supported,
        "reason" to reason.wireName,
        "displayId" to displayId,
        "widthPx" to widthPx,
        "heightPx" to heightPx,
        "densityDpi" to densityDpi,
        "rotation" to rotation,
        "hasTouch" to hasTouch,
        "state" to state.wireName,
        "brightness" to brightness?.toDouble(),
        "screenOff" to screenOff,
    )
}

internal interface DualScreenEnvironment {
    fun probeDisplays(): List<DisplayCandidate>
    fun createPresentation(displayId: Int): PresentationHost?
    fun createEngine(relay: EngineMessageRelay): BottomEngineHandle
}

internal interface BottomEngineHandle : SecondaryEngineControl {
    fun attachTo(presentation: PresentationHost)
}

internal class AndroidDualScreenEnvironment(
    private val activity: Activity,
    private val probe: DisplayProbe,
) : DualScreenEnvironment {
    override fun probeDisplays(): List<DisplayCandidate> = probe.probeCandidates()

    override fun createPresentation(displayId: Int): PresentationHost? {
        val display = probe.findDisplayById(displayId) ?: return null
        return BottomScreenPresentation(activity, display)
    }

    override fun createEngine(relay: EngineMessageRelay): BottomEngineHandle {
        val host = BottomEngineHost(activity, relay)
        return object : BottomEngineHandle {
            override fun attachTo(presentation: PresentationHost) {
                presentation.attachEngine(host.engine)
            }

            override fun onResume() = host.onResume()
            override fun onPause() = host.onPause()
            override fun destroy() = host.destroy()
        }
    }
}

/**
 * Pure coordination core for secondary display lifecycle & presentation ownership,
 * decoupled from Android framework singletons for deterministic JVM unit testing.
 */
internal class DualScreenStateMachine(
    private val environment: DualScreenEnvironment,
    private val relay: EngineMessageRelay,
    private val onStatusChanged: (DualScreenStatusSnapshot) -> Unit = {},
) {
    private var enabled: Boolean = false
    private var allowExternal: Boolean = false
    private var foreground: Boolean = true
    private var destroyed: Boolean = false
    private var brightness: Float? = null
    private var screenOff: Boolean = false

    private var engine: BottomEngineHandle? = null
    private var presentation: PresentationHost? = null
    private var lastMatch: BottomDisplayMatch = BottomDisplayMatch(
        candidate = null,
        reason = DualScreenReason.NO_SECONDARY_DISPLAY,
        hasTouch = false,
    )

    fun getStatus(): DualScreenStatusSnapshot {
        refreshMatchOnly()
        return buildSnapshot()
    }

    fun setEnabled(enabled: Boolean, allowExternal: Boolean): DualScreenStatusSnapshot {
        this.enabled = enabled
        this.allowExternal = allowExternal
        reconcile(notify = true)
        return buildSnapshot()
    }

    fun setBrightness(value: Float?) {
        brightness = value?.coerceIn(0.05f, 1.0f)
        presentation?.setBrightness(brightness)
    }

    fun setScreenOff(off: Boolean) {
        if (screenOff == off) return
        screenOff = off
        presentation?.setScreenOff(off) {
            if (!destroyed && screenOff) {
                screenOff = false
                if (foreground) {
                    engine?.onResume()
                }
                onStatusChanged(buildSnapshot())
            }
        }
        if (off) {
            engine?.onPause()
        } else if (foreground) {
            engine?.onResume()
        }
        onStatusChanged(buildSnapshot())
    }

    fun onDisplayTopologyChanged() {
        reconcile(notify = true)
    }

    fun onResume() {
        foreground = true
        reconcile(notify = true)
    }

    fun onPause() {
        foreground = false
        engine?.onPause()
        onStatusChanged(buildSnapshot())
    }

    /**
     * Must be invoked in `MainActivity.onDestroy()` BEFORE `super.onDestroy()`
     * to avoid `WindowLeaked` on the Presentation window (v1.3 §5.2).
     */
    fun onDestroyBeforeSuper() {
        if (destroyed) return
        destroyed = true
        teardownPresentation()
        engine?.destroy()
        engine = null
        relay.detachAll()
    }

    private fun refreshMatchOnly() {
        if (destroyed) return
        lastMatch = DualScreenRules.findBottomDisplay(
            candidates = environment.probeDisplays(),
            allowExternal = allowExternal,
        )
    }

    private fun reconcile(notify: Boolean) {
        if (destroyed) return
        lastMatch = DualScreenRules.findBottomDisplay(
            candidates = environment.probeDisplays(),
            allowExternal = allowExternal,
        )
        val matched = lastMatch.candidate

        if (!enabled || matched == null) {
            teardownPresentation()
            if (matched == null) {
                screenOff = false
            }
            engine?.onPause()
            if (!enabled) {
                engine?.destroy()
                engine = null
            }
            if (notify) onStatusChanged(buildSnapshot())
            return
        }

        // Replace Presentation cleanly if display ID changed: MUST detach old
        // FlutterView before attaching to a new Presentation.
        val existingPresentation = presentation
        if (existingPresentation != null && existingPresentation.displayId != matched.displayId) {
            teardownPresentation()
        }

        if (!foreground) {
            engine?.onPause()
            if (notify) onStatusChanged(buildSnapshot())
            return
        }

        if (engine == null) {
            engine = environment.createEngine(relay)
        }

        if (presentation == null) {
            val created = environment.createPresentation(matched.displayId)
            if (created != null) {
                presentation = created
                created.setBrightness(brightness)
                created.setScreenOff(screenOff) {
                    if (!destroyed && screenOff) {
                        screenOff = false
                        if (foreground) {
                            engine?.onResume()
                        }
                        onStatusChanged(buildSnapshot())
                    }
                }
                engine?.attachTo(created)
                if (!created.showSafely()) {
                    teardownPresentation()
                }
            }
        } else {
            presentation?.let { active ->
                engine?.attachTo(active)
                active.showSafely()
            }
        }

        if (presentation != null && !screenOff && foreground) {
            engine?.onResume()
        } else {
            engine?.onPause()
        }

        if (notify) onStatusChanged(buildSnapshot())
    }

    private fun teardownPresentation() {
        val current = presentation ?: return
        presentation = null
        current.detachEngine()
        current.dismissSafely()
    }

    private fun buildSnapshot(): DualScreenStatusSnapshot {
        val matched = lastMatch.candidate
        val supported = matched != null
        val state = when {
            !supported -> DualScreenNativeState.UNSUPPORTED
            !enabled || presentation == null -> DualScreenNativeState.DISABLED
            screenOff -> DualScreenNativeState.SCREEN_OFF
            !foreground -> DualScreenNativeState.PAUSED
            else -> DualScreenNativeState.ACTIVE
        }
        return DualScreenStatusSnapshot(
            supported = supported,
            reason = lastMatch.reason,
            displayId = matched?.displayId,
            widthPx = matched?.widthPx ?: 0,
            heightPx = matched?.heightPx ?: 0,
            densityDpi = matched?.densityDpi ?: 0,
            rotation = matched?.rotation ?: 0,
            hasTouch = lastMatch.hasTouch,
            state = state,
            brightness = brightness,
            screenOff = screenOff,
        )
    }
}

internal class DualScreenCoordinator(
    activity: Activity,
    private val probe: DisplayProbe = DisplayProbe(activity),
    val relay: EngineMessageRelay = EngineMessageRelay(),
    private val mainHandler: Handler = Handler(Looper.getMainLooper()),
    private val onStatusChanged: (DualScreenStatusSnapshot) -> Unit = {},
) : DisplayManager.DisplayListener {

    private val stateMachine = DualScreenStateMachine(
        environment = AndroidDualScreenEnvironment(activity, probe),
        relay = relay,
        onStatusChanged = onStatusChanged,
    )

    private var listenerRegistered = false

    fun bindPrimaryEngine(messenger: BinaryMessenger) {
        relay.attachPrimary(FlutterRelayMessenger(messenger))
        if (!listenerRegistered) {
            probe.registerListener(this, mainHandler)
            listenerRegistered = true
        }
    }

    fun unbindPrimaryEngine() {
        relay.detachPrimary()
    }

    fun getStatus(): DualScreenStatusSnapshot = stateMachine.getStatus()

    fun setEnabled(enabled: Boolean, allowExternal: Boolean): DualScreenStatusSnapshot =
        stateMachine.setEnabled(enabled, allowExternal)

    fun setBrightness(value: Float?) = stateMachine.setBrightness(value)

    fun setScreenOff(off: Boolean) = stateMachine.setScreenOff(off)

    fun onResume() {
        try {
            stateMachine.onResume()
        } catch (_: Throwable) {
            // Never let dual-screen exceptions interrupt main Activity onResume.
        }
    }

    fun onPause() {
        try {
            stateMachine.onPause()
        } catch (_: Throwable) {
            // Never let dual-screen exceptions interrupt main Activity onPause.
        }
    }

    fun onDestroyBeforeSuper() {
        if (listenerRegistered) {
            probe.unregisterListener(this)
            listenerRegistered = false
        }
        stateMachine.onDestroyBeforeSuper()
    }

    override fun onDisplayAdded(displayId: Int) {
        stateMachine.onDisplayTopologyChanged()
    }

    override fun onDisplayRemoved(displayId: Int) {
        stateMachine.onDisplayTopologyChanged()
    }

    override fun onDisplayChanged(displayId: Int) {
        stateMachine.onDisplayTopologyChanged()
    }
}
