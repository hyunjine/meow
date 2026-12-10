package com.aivn.meow.ui.cafeteria

import java.awt.AWTEvent
import java.awt.Toolkit
import java.awt.event.WindowEvent
import java.lang.reflect.Method
import java.lang.reflect.Proxy
import javax.swing.JComponent
import javax.swing.RootPaneContainer
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow

private val magnifyEvents = MutableSharedFlow<Float>(extraBufferCapacity = 64)

internal actual val trackpadMagnifyEvents: Flow<Float> = magnifyEvents

/**
 * #185 macOS 트랙패드 핀치를 받는다. JDK 내부 API(com.apple.eawt.event)라 리플렉션으로 붙이며,
 * 실행 시 `--add-exports java.desktop/com.apple.eawt.event=ALL-UNNAMED` 가 필요하다 (build.gradle.kts jvmArgs).
 * 팝업이 별도 창으로 떠도 받을 수 있게, 열리는 모든 창의 루트 패널에 등록한다. 실패하면 조용히 넘어간다(스크롤 확대는 그대로).
 */
object TrackpadMagnify {
    private var installed = false

    fun install() {
        if (installed || !System.getProperty("os.name").orEmpty().contains("Mac", ignoreCase = true)) return
        installed = true
        val register = runCatching { registrar() }.getOrNull() ?: return
        Toolkit.getDefaultToolkit().addAWTEventListener({ event ->
            if (event.id != WindowEvent.WINDOW_OPENED) return@addAWTEventListener
            val root = ((event as WindowEvent).window as? RootPaneContainer)?.rootPane ?: return@addAWTEventListener
            if (root.getClientProperty(KEY) == true) return@addAWTEventListener
            root.putClientProperty(KEY, true)
            runCatching { register(root) }
        }, AWTEvent.WINDOW_EVENT_MASK)
    }

    private const val KEY = "meow.trackpadMagnify"

    private fun registrar(): (JComponent) -> Unit {
        val pkg = "com.apple.eawt.event"
        val listenerType = Class.forName("$pkg.MagnificationListener")
        val gestureListenerType = Class.forName("$pkg.GestureListener")
        val getMagnification: Method = Class.forName("$pkg.MagnificationEvent").getMethod("getMagnification")
        val add: Method = Class.forName("$pkg.GestureUtilities")
            .getMethod("addGestureListenerTo", JComponent::class.java, gestureListenerType)
        val listener = Proxy.newProxyInstance(TrackpadMagnify::class.java.classLoader, arrayOf(listenerType)) { proxy, method, args ->
            when (method.name) {
                "magnify" -> {
                    val delta = (getMagnification.invoke(args[0]) as Double).toFloat()
                    if (delta != 0f) magnifyEvents.tryEmit(delta)
                    null
                }
                "hashCode" -> System.identityHashCode(proxy)
                "equals" -> proxy === args?.getOrNull(0)
                "toString" -> "TrackpadMagnifyListener"
                else -> null
            }
        }
        return { component -> add.invoke(null, component, listener) }
    }
}
