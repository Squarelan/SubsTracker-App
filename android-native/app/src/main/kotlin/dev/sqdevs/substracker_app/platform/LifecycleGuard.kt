package dev.sqdevs.substracker_app.platform

import android.os.SystemClock
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** Monotonic background timing used for the strict >5000ms relock boundary. */
class LifecycleGuard(private val nowNanos: () -> Long = { SystemClock.elapsedRealtimeNanos() }) {
    private val _backgrounded = MutableStateFlow(false)
    val backgrounded: StateFlow<Boolean> = _backgrounded
    private val _relockTicks = MutableStateFlow(0)
    val relockTicks: StateFlow<Int> = _relockTicks
    private var backgroundAtNanos: Long? = null
    private var enabled: Boolean = true

    fun setLockEnabled(enabled: Boolean) { this.enabled = enabled }

    fun onStop() {
        _backgrounded.value = true
        backgroundAtNanos = nowNanos()
    }

    fun onStart() {
        _backgrounded.value = false
        val at = backgroundAtNanos ?: return
        backgroundAtNanos = null
        val elapsedMs = (nowNanos() - at) / 1_000_000L
        if (enabled && elapsedMs > 5000L) _relockTicks.value += 1
    }

    fun onWindowFocusLost() { _backgrounded.value = true }
    fun onWindowFocusGained() { _backgrounded.value = false }
}
