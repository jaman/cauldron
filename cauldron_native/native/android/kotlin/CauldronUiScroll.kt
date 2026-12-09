package cauldron.app

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import kotlinx.coroutines.launch

private const val END_TOLERANCE = 24

private data class ScrollExtent(val offset: Int, val end: Int) {
    fun follows(following: Boolean, previous: ScrollExtent): Boolean {
        val movedUp = offset < previous.offset && end >= previous.end
        if (movedUp) return offset >= end
        val tolerance = if (offset > previous.offset) END_TOLERANCE else 0
        return following || offset >= end - tolerance
    }
}

@Composable
internal fun NodeFollowingScroll(node: UiNode, modifier: Modifier) {
    val state = rememberScrollState(Int.MAX_VALUE)
    var following by remember { mutableStateOf(true) }

    LaunchedEffect(state) {
        var previous = ScrollExtent(state.value, state.maxValue)
        snapshotFlow { ScrollExtent(state.value, state.maxValue) }.collect { extent ->
            following = extent.follows(following, previous)
            if (following && extent.end != previous.end) launch { state.scrollTo(extent.end) }
            previous = extent
        }
    }

    LaunchedEffect(node.props["end_key"]) {
        following = true
        launch { state.scrollTo(state.maxValue) }
    }

    Column(modifier = modifier.verticalScroll(state)) { ColumnChildren(node) }
}
