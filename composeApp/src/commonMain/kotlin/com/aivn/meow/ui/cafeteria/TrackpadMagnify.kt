package com.aivn.meow.ui.cafeteria

import kotlinx.coroutines.flow.Flow

/**
 * #185 트랙패드 핀치(확대 · 축소) 변화량. 1 이 기준이 아니라 증감분이다 (예: +0.05 → 5% 확대).
 * macOS 데스크톱은 Compose 가 트랙패드 핀치를 포인터 이벤트로 주지 않아 AWT 제스처로 따로 받는다.
 * 터치 기기(iOS)의 핀치는 pointerInput 의 멀티 터치로 처리하므로 여기선 비어 있다.
 */
internal expect val trackpadMagnifyEvents: Flow<Float>
