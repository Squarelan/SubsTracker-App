package dev.sqdevs.substracker.design.glass

import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import kotlinx.coroutines.flow.collectLatest

/** Pure direction-aware collapse math: deep-list small reverse scroll restores without returning to top. */
object ScrollCollapseMath {
    data class State(val collapse: Float = 0f, val reverseAccumPx: Float = 0f)

    fun step(state: State, deltaPx: Float, collapsePx: Float, releasePx: Float = 28f): State {
        if (collapsePx <= 0f || deltaPx == 0f) return state
        return if (deltaPx > 0f) {
            State((state.collapse + deltaPx / collapsePx).coerceIn(0f, 1f), 0f)
        } else {
            val accum = state.reverseAccumPx + (-deltaPx)
            if (accum >= releasePx) {
                State((state.collapse + deltaPx / collapsePx).coerceIn(0f, 1f), 0f)
            } else {
                state.copy(reverseAccumPx = accum)
            }
        }
    }
}

/**
 * Reads layout scroll deltas only (derived state) and produces collapse 0..1. Small reverse
 * movement at any depth reduces collapse after a 28px threshold, instead of pinning at 1 until
 * the user scrolls back to item 0.
 */
@Composable
fun rememberScrollCollapse(listState: LazyListState, collapsePx: Float, releasePx: Float = 28f): Float {
    var collapse by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(listState, collapsePx, releasePx) {
        var lastIndex = listState.firstVisibleItemIndex
        var lastOffset = listState.firstVisibleItemScrollOffset
        var state = ScrollCollapseMath.State()
        snapshotFlow { listState.firstVisibleItemIndex to listState.firstVisibleItemScrollOffset }
            .collectLatest { (index, offset) ->
                val delta = when {
                    index > lastIndex -> collapsePx * 1.5f
                    index < lastIndex -> -collapsePx * 1.5f
                    else -> (offset - lastOffset).toFloat()
                }
                lastIndex = index
                lastOffset = offset
                state = ScrollCollapseMath.step(state, delta, collapsePx, releasePx)
                collapse = state.collapse
            }
    }
    return collapse
}
