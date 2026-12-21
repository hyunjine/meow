package com.aivn.meow.ui.cafeteria

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.click
import androidx.compose.ui.test.doubleClick
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.pinch
import androidx.compose.ui.test.runComposeUiTest
import androidx.compose.ui.unit.dp
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** #187 메뉴표 크게 보기의 핀치 · 탭 처리. 화면 400x400 가운데에 100x100 이미지. */
@OptIn(ExperimentalTestApi::class)
class ZoomGesturesTest {
    private fun zoomTest(block: ComposeUiTest.(ZoomState, () -> Boolean) -> Unit) = runComposeUiTest {
        val state = ZoomState()
        var closed by mutableStateOf(false)
        setContent {
            Box(Modifier.size(400.dp).testTag("area").zoomGestures(state, key = Unit, onTapOutside = { closed = true })) {
                Box(Modifier.size(100.dp).align(Alignment.Center).onGloballyPositioned { state.imageBounds = it.boundsInRoot() })
            }
        }
        waitForIdle()
        block(state) { closed }
    }

    @Test
    fun pinchWithOneFingerOutsideImageZooms() = zoomTest { state, closed ->
        val c = 200f * density.density
        val near = 30f * density.density // 이미지 안
        val far = 150f * density.density // 이미지 밖
        onNodeWithTag("area").performTouchInput {
            pinch(
                start0 = Offset(c - near, c), end0 = Offset(c - near - 40f, c),
                start1 = Offset(c + far, c), end1 = Offset(c + far + 120f, c),
            )
        }
        waitForIdle()
        assertTrue(state.scale > 1f, "scale=${state.scale}")
        assertFalse(closed(), "핀치가 닫기로 처리됨")
    }

    @Test
    fun tapOutsideImageClosesImmediately() = zoomTest { _, closed ->
        mainClock.autoAdvance = false
        onNodeWithTag("area").performTouchInput { click(Offset(10f, 10f)) }
        // 더블탭 대기(약 300ms) 없이 바로 닫혀야 한다.
        mainClock.advanceTimeByFrame()
        assertTrue(closed())
    }

    @Test
    fun doubleTapOnImageResetsZoom() = zoomTest { state, closed ->
        val c = 200f * density.density
        onNodeWithTag("area").performTouchInput {
            pinch(Offset(c - 20f, c), Offset(c - 60f, c), Offset(c + 20f, c), Offset(c + 60f, c))
        }
        waitForIdle()
        assertTrue(state.scale > 1f)
        onNodeWithTag("area").performTouchInput { doubleClick(center) }
        waitForIdle()
        assertEquals(1f, state.scale)
        assertFalse(closed())
    }

    @Test
    fun tapOnImageDoesNotClose() = zoomTest { state, closed ->
        onNodeWithTag("area").performTouchInput { click(center) }
        mainClock.advanceTimeBy(1_000)
        waitForIdle()
        assertFalse(closed())
        assertEquals(1f, state.scale)
    }

    @Test
    fun tapOutsideAfterPinchCloses() = zoomTest { state, closed ->
        val c = 200f * density.density
        onNodeWithTag("area").performTouchInput {
            pinch(Offset(c - 20f, c), Offset(c - 60f, c), Offset(c + 20f, c), Offset(c + 60f, c))
        }
        waitForIdle()
        assertTrue(state.scale > 1f)
        onNodeWithTag("area").performTouchInput { click(Offset(10f, 10f)) }
        mainClock.advanceTimeBy(1_000)
        waitForIdle()
        assertTrue(closed())
    }
}
