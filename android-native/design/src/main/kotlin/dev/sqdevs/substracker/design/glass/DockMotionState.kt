package dev.sqdevs.substracker.design.glass

import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** Four-state gesture phase owned by [DockMotionController]. */
enum class DockGesturePhase {
    IDLE,
    PRESSED,
    DRAGGING,
    SETTLING,
}

/** Single atomic decision emitted on drag release or cancellation. */
data class DockReleaseDecision(
    val gestureId: Long,
    val fromSlots: Float,
    val targetSlot: Int,
    val velocitySlotsPerSec: Float,
    val shouldCommit: Boolean,
)

/** Per-frame trace row matching `qa/trace_gate.py` CSV schema verbatim. */
data class DockTraceFrame(
    val ms: Long,
    val positionSlots: Float,
    val slotPx: Float,
    val lensTintAlpha: Float,
    val visibleFraction: Float,
    val commitCount: Int,
    val release: Int,
    val source: String,
    val path: String,
) {
    fun toCsvRow(): String = String.format(
        Locale.US,
        "%d,%.4f,%.2f,%.4f,%.4f,%d,%d,%s,%s",
        ms,
        positionSlots,
        slotPx,
        lensTintAlpha,
        visibleFraction,
        commitCount,
        release,
        source,
        path,
    )

    companion object {
        const val CSV_HEADER =
            "ms,positionSlots,slotPx,lensTintAlpha,visibleFraction,commitCount,release,source,path"
    }
}

/**
 * Normalizes release velocity purely in slots/second:
 * - Cancelled gestures and pauses >= 65ms release with 0 velocity.
 * - Non-finite values release with 0 velocity.
 * - Clamped symmetrically to [-4, 4] slots/second.
 */
fun releaseSlots(velocitySlotsPerSec: Float, idleMs: Long, cancelled: Boolean): Float =
    if (cancelled || idleMs >= 65L || !velocitySlotsPerSec.isFinite()) 0f
    else velocitySlotsPerSec.coerceIn(-4f, 4f)

/**
 * Symmetric bounded over-drag resistance shared by left and right edges.
 * Both ends saturate smoothly at +/- 0.45 slots.
 */
fun symmetricBoundedPosition(startSlot: Float, deltaSlots: Float, count: Int): Float {
    if (count <= 0) return 0f
    val max = (count - 1).toFloat()
    val raw = startSlot + deltaSlots
    return when {
        raw < 0f -> -(sqrt(-raw) * 0.35f).coerceAtMost(0.45f)
        raw > max -> max + (sqrt(raw - max) * 0.35f).coerceAtMost(0.45f)
        else -> raw
    }
}

/**
 * Single-owner motion state machine for [LiquidDock].
 * Operates exclusively in slot units; pixel-to-slot conversion happens once at pointer intake.
 */
class DockMotionController(
    initialSelected: Int,
    initialCount: Int,
) {
    var phase: DockGesturePhase = DockGesturePhase.IDLE
        private set

    var gestureId: Long = 0L
        private set

    var itemCount: Int = initialCount.coerceAtLeast(1)
        private set

    var committedTarget: Int = initialSelected.coerceIn(0, (itemCount - 1).coerceAtLeast(0))
        private set

    var pendingTarget: Int? = null
        private set

    var previewIndex: Int = committedTarget
        private set

    var dragStartSlots: Float = committedTarget.toFloat()
        private set

    var dragPosSlots: Float = committedTarget.toFloat()
        private set

    var accumulatedSlots: Float = 0f
        private set

    var dragVelocitySlotsPerSec: Float = 0f
        private set

    var commitCountInGesture: Int = 0
        private set

    var lastSampleUptimeMs: Long = 0L
        private set

    private val velocitySamples = ArrayList<Pair<Long, Float>>(8)

    fun maxSlot(): Float = (itemCount - 1).coerceAtLeast(0).toFloat()

    /** Called on pointer down / press before drag slop completes. */
    fun onPressDown(currentRenderedSlots: Float, selectedIndex: Int, count: Int) {
        itemCount = count.coerceAtLeast(1)
        val safeSelected = selectedIndex.coerceIn(0, (itemCount - 1).coerceAtLeast(0))
        committedTarget = safeSelected
        if (phase != DockGesturePhase.DRAGGING) {
            phase = DockGesturePhase.PRESSED
            dragStartSlots = currentRenderedSlots.coerceIn(-0.45f, maxSlot() + 0.45f)
            dragPosSlots = dragStartSlots
            previewIndex = safeSelected
        }
    }

    /** Begins a horizontal drag from the exact interrupted rendered position. */
    fun onDragStart(currentRenderedSlots: Float, selectedIndex: Int, count: Int, uptimeMs: Long) {
        itemCount = count.coerceAtLeast(1)
        val safeSelected = selectedIndex.coerceIn(0, (itemCount - 1).coerceAtLeast(0))
        gestureId += 1L
        phase = DockGesturePhase.DRAGGING
        committedTarget = safeSelected
        pendingTarget = null
        commitCountInGesture = 0
        val start = currentRenderedSlots.coerceIn(0f, maxSlot())
        dragStartSlots = start
        dragPosSlots = start
        accumulatedSlots = 0f
        dragVelocitySlotsPerSec = 0f
        previewIndex = safeSelected
        lastSampleUptimeMs = uptimeMs
        velocitySamples.clear()
        velocitySamples.add(uptimeMs to start)
    }

    /**
     * Advances the active drag in logical slot units.
     * [isRtl] flips pointer dx exactly once so dragging left increases slot index in RTL.
     */
    fun onDragDelta(deltaPx: Float, slotPx: Float, isRtl: Boolean, uptimeMs: Long): Int {
        if (phase != DockGesturePhase.DRAGGING || slotPx <= 0f) return previewIndex
        val dir = if (isRtl) -1f else 1f
        val deltaSlots = (deltaPx * dir) / slotPx
        accumulatedSlots += deltaSlots
        dragPosSlots = symmetricBoundedPosition(dragStartSlots, accumulatedSlots, itemCount)
        if (velocitySamples.isEmpty() || uptimeMs >= velocitySamples.last().first) {
            if (velocitySamples.isNotEmpty() && uptimeMs == velocitySamples.last().first) {
                velocitySamples[velocitySamples.lastIndex] = uptimeMs to dragPosSlots
            } else {
                velocitySamples.add(uptimeMs to dragPosSlots)
            }
            lastSampleUptimeMs = uptimeMs
            while (velocitySamples.size > 3 && uptimeMs - velocitySamples.first().first > 100L) {
                velocitySamples.removeAt(0)
            }
        }
        dragVelocitySlotsPerSec = DockDragMath.velocitySlotsPerSecond(velocitySamples, windowMs = 48L)
        previewIndex = dragPosSlots.roundToInt().coerceIn(0, (itemCount - 1).coerceAtLeast(0))
        return previewIndex
    }

    /** Finishes drag, computing slot-only release velocity with 65ms idle cutoff. */
    fun onDragEnd(nowUptimeMs: Long): DockReleaseDecision {
        val idleMs = if (lastSampleUptimeMs > 0L) (nowUptimeMs - lastSampleUptimeMs).coerceAtLeast(0L) else 0L
        val rawVel = DockDragMath.velocitySlotsPerSecond(velocitySamples, windowMs = 48L)
        val clampedVel = releaseSlots(rawVel, idleMs, cancelled = false)
        val from = dragPosSlots
        val target = previewIndex.coerceIn(0, (itemCount - 1).coerceAtLeast(0))
        val shouldCommit = target != committedTarget
        commitCountInGesture = if (shouldCommit) 1 else 0
        pendingTarget = if (shouldCommit) target else null
        dragVelocitySlotsPerSec = 0f
        accumulatedSlots = 0f
        velocitySamples.clear()
        phase = DockGesturePhase.SETTLING
        return DockReleaseDecision(
            gestureId = gestureId,
            fromSlots = from,
            targetSlot = target,
            velocitySlotsPerSec = clampedVel,
            shouldCommit = shouldCommit,
        )
    }

    /** Cancels drag: zero commits, zero velocity, settle back to committedTarget. */
    fun onDragCancel(): DockReleaseDecision {
        val from = dragPosSlots
        val target = committedTarget.coerceIn(0, (itemCount - 1).coerceAtLeast(0))
        commitCountInGesture = 0
        pendingTarget = null
        previewIndex = target
        dragVelocitySlotsPerSec = 0f
        accumulatedSlots = 0f
        velocitySamples.clear()
        phase = DockGesturePhase.SETTLING
        return DockReleaseDecision(
            gestureId = gestureId,
            fromSlots = from,
            targetSlot = target,
            velocitySlotsPerSec = 0f,
            shouldCommit = false,
        )
    }

    fun onSettleFinished() {
        if (phase == DockGesturePhase.SETTLING) {
            phase = DockGesturePhase.IDLE
        }
        dragVelocitySlotsPerSec = 0f
    }

    /**
     * Reconciles external [selectedIndex] updates.
     * Returns `false` when the external update echoes our own [pendingTarget], confirming it
     * without restarting the settle spring. Returns `true` when a new target animation is needed.
     */
    fun onExternalSelection(selectedIndex: Int, count: Int): Boolean {
        itemCount = count.coerceAtLeast(1)
        val safe = selectedIndex.coerceIn(0, (itemCount - 1).coerceAtLeast(0))
        if (phase == DockGesturePhase.DRAGGING) {
            // Do not fight an active finger drag; commit ownership stays with this gesture.
            return false
        }
        val pending = pendingTarget
        if (pending != null && safe == pending) {
            committedTarget = safe
            pendingTarget = null
            previewIndex = safe
            return false
        }
        val changed = safe != committedTarget
        committedTarget = safe
        pendingTarget = null
        previewIndex = safe
        return changed
    }

    /** Resets ownership on instance/tab-count/motion-mode changes. */
    fun onResetForConfigChange(selectedIndex: Int, count: Int) {
        itemCount = count.coerceAtLeast(1)
        val safe = selectedIndex.coerceIn(0, (itemCount - 1).coerceAtLeast(0))
        phase = DockGesturePhase.IDLE
        committedTarget = safe
        pendingTarget = null
        previewIndex = safe
        dragStartSlots = safe.toFloat()
        dragPosSlots = safe.toFloat()
        accumulatedSlots = 0f
        dragVelocitySlotsPerSec = 0f
        commitCountInGesture = 0
        velocitySamples.clear()
    }

    /** Current visual stretch magnitude derived from speed (continuous, clamped). */
    fun velocityStretch(): Float = (abs(dragVelocitySlotsPerSec) * 0.025f).coerceIn(0f, 0.10f)
}
