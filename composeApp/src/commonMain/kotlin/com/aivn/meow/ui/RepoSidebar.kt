package com.aivn.meow.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.zIndex
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aivn.meow.theme.MeowColors
import com.aivn.meow.theme.glassSurface
import com.aivn.meow.ui.common.MeowType

/** #127 사이드바 레포 한 줄. [fullName] = `owner/name`, [count] 는 모든 탭 항목 중 이 레포 항목 수 (url 중복 제외). */
internal data class SidebarRepo(val fullName: String, val name: String, val checked: Boolean, val count: Int)

private val CheckedRowTint = Color(0xFFF3F5FF)
private val UncheckedText = Color(0xFF9AA0BD)
private val UncheckedMuted = Color(0xFFC9CCDA)

/**
 * #127 즐겨찾기 레포 사이드바. 즐겨찾기 순서대로 체크 목록을 보여주고, 행 · 체크박스를 누르면 체크를 토글한다.
 * 오른쪽 내용은 체크한 레포의 항목만 보여준다. '관리' 는 즐겨찾기 관리 모달을 연다.
 * #179 행을 위아래로 드래그하면 순서가 바뀌고, 놓을 때 [onMove] (레포, 새 위치) 로 한 번 알린다.
 */
@Composable
internal fun RepoSidebar(
    repos: List<SidebarRepo>,
    onToggle: (String) -> Unit,
    onMove: (String, Int) -> Unit,
    onManage: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val rowGapPx = with(LocalDensity.current) { RowGap.toPx() }
    val currentRepos by rememberUpdatedState(repos)
    val currentOnMove by rememberUpdatedState(onMove)
    // 드래그 중에는 손가락(포인터) 위치에 맞춰 바뀐 임시 순서를 보여주고, 놓으면 저장된 순서로 돌아간다.
    var dragging by remember { mutableStateOf<String?>(null) }
    var dragOrder by remember { mutableStateOf(emptyList<String>()) }
    var dragOffset by remember { mutableFloatStateOf(0f) }
    val rowHeights = remember { mutableStateMapOf<String, Int>() }
    // 놓은 뒤 저장된 순서가 내려올 때까지 한두 프레임 동안 놓은 순서를 그대로 보여준다 (예전 순서로 깜빡임 방지).
    var settledOrder by remember { mutableStateOf<List<String>?>(null) }
    val repoNames = repos.map { it.fullName }
    LaunchedEffect(repoNames) { settledOrder = null }
    val byName = repos.associateBy { it.fullName }
    val order = when {
        dragging != null -> dragOrder
        settledOrder != null -> settledOrder!!
        else -> repoNames
    }.filter { it in byName }

    fun endDrag(commit: Boolean) {
        val name = dragging ?: return
        val to = dragOrder.indexOf(name)
        dragging = null
        dragOffset = 0f
        if (commit && to >= 0 && to != currentRepos.indexOfFirst { it.fullName == name }) {
            settledOrder = dragOrder
            currentOnMove(name, to)
        }
    }

    Column(
        modifier = modifier
            .glassSurface(corner = 24.dp)
            .padding(horizontal = 12.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(RowGap),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = 12.dp, end = 4.dp, bottom = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = "즐겨찾기",
                modifier = Modifier.weight(1f),
                style = MeowType.Meta,
                color = MeowColors.TextTertiary,
                fontWeight = FontWeight.SemiBold,
            )
            Text(
                text = "${repos.count { it.checked }}/${repos.size}",
                style = MeowType.Meta,
                color = MeowColors.TextTertiary,
                fontWeight = FontWeight.SemiBold,
            )
            Text(
                text = "관리",
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(onClick = onManage)
                    .padding(horizontal = 8.dp, vertical = 2.dp),
                style = MeowType.Meta,
                color = MeowColors.Brand,
                fontWeight = FontWeight.SemiBold,
            )
        }
        if (repos.isEmpty()) {
            Text(
                text = "관리에서 레포를 즐겨찾기해 보세요",
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                style = MeowType.Meta,
                color = MeowColors.TextTertiary,
            )
        }
        order.forEach { name ->
            val repo = byName.getValue(name)
            key(name) {
                val isDragged = dragging == name
                RepoCheckRow(
                    repo = repo,
                    onClick = { onToggle(name) },
                    dragged = isDragged,
                    modifier = Modifier
                        .onSizeChanged { rowHeights[name] = it.height }
                        .zIndex(if (isDragged) 1f else 0f)
                        .graphicsLayer { translationY = if (isDragged) dragOffset else 0f }
                        .pointerInput(name) {
                            detectDragGestures(
                                onDragStart = {
                                    dragOrder = currentRepos.map { it.fullName }
                                    dragOffset = 0f
                                    dragging = name
                                },
                                onDragEnd = { endDrag(commit = true) },
                                onDragCancel = { endDrag(commit = false) },
                                onDrag = { change, amount ->
                                    change.consume()
                                    dragOffset += amount.y
                                    // 이웃 행의 절반을 넘으면 자리를 바꾸고, 바뀐 자리만큼 오프셋을 되돌린다.
                                    while (true) {
                                        val i = dragOrder.indexOf(name)
                                        val neighbor = when {
                                            dragOffset > 0 && i < dragOrder.lastIndex -> i + 1
                                            dragOffset < 0 && i > 0 -> i - 1
                                            else -> break
                                        }
                                        val step = (rowHeights[dragOrder[neighbor]] ?: 0) + rowGapPx
                                        if (step <= 0f || kotlin.math.abs(dragOffset) < step / 2) break
                                        dragOrder = dragOrder.toMutableList().apply {
                                            this[i] = this[neighbor]
                                            this[neighbor] = name
                                        }
                                        dragOffset += if (neighbor > i) -step else step
                                    }
                                },
                            )
                        },
                )
            }
        }
    }
}

private val RowGap = 2.dp

@Composable
private fun RepoCheckRow(repo: SidebarRepo, onClick: () -> Unit, dragged: Boolean, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .then(if (dragged) Modifier.shadow(8.dp, shape) else Modifier)
            .clip(shape)
            .background(
                when {
                    repo.checked -> CheckedRowTint
                    dragged -> MeowColors.Surface
                    else -> Color.Transparent
                },
            )
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RepoCheckbox(checked = repo.checked)
        Text(
            text = repo.name,
            modifier = Modifier.weight(1f),
            color = if (repo.checked) MeowColors.TextPrimary else UncheckedText,
            fontSize = 14.sp,
            fontWeight = if (repo.checked) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        Text(
            text = repo.count.toString(),
            style = MeowType.Badge,
            color = if (repo.checked) MeowColors.Brand else UncheckedMuted,
            fontWeight = FontWeight.Bold,
        )
    }
}

/** 18dp · 모서리 5dp 체크박스. 체크 = 브랜드 채움 + 흰 체크, 해제 = 흰 바탕 + 회색 테두리. 클릭은 행이 받는다. */
@Composable
private fun RepoCheckbox(checked: Boolean) {
    val shape = RoundedCornerShape(5.dp)
    Box(
        modifier = Modifier
            .size(18.dp)
            .clip(shape)
            .background(if (checked) MeowColors.Brand else MeowColors.Surface)
            .border(1.5.dp, if (checked) MeowColors.Brand else UncheckedMuted, shape),
        contentAlignment = Alignment.Center,
    ) {
        if (checked) {
            Icon(Icons.Default.Check, contentDescription = "체크됨", tint = MeowColors.Surface, modifier = Modifier.size(13.dp))
        }
    }
}

/**
 * #165 폰용 즐겨찾기 줄. 사이드바 대신 탭 위에 가로로 스크롤되는 레포 칩을 둔다.
 * 칩을 누르면 사이드바 체크와 같이 토글되고, 맨 앞 '관리' 칩은 즐겨찾기 관리 모달을 연다.
 */
@Composable
internal fun FavoriteChipRow(
    repos: List<SidebarRepo>,
    onToggle: (String) -> Unit,
    onManage: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val shape = RoundedCornerShape(999.dp)
        Text(
            text = if (repos.isEmpty()) "＋ 레포 즐겨찾기" else "관리 ${repos.count { it.checked }}/${repos.size}",
            modifier = Modifier
                .clip(shape)
                .border(1.dp, MeowColors.Brand.copy(alpha = 0.4f), shape)
                .clickable(onClick = onManage)
                .padding(horizontal = 12.dp, vertical = 7.dp),
            style = MeowType.Meta,
            color = MeowColors.Brand,
            fontWeight = FontWeight.SemiBold,
        )
        repos.forEach { repo ->
            Row(
                modifier = Modifier
                    .clip(shape)
                    .background(if (repo.checked) CheckedRowTint else MeowColors.Surface)
                    .border(1.dp, if (repo.checked) MeowColors.Brand.copy(alpha = 0.5f) else MeowColors.GlassBorder, shape)
                    .clickable { onToggle(repo.fullName) }
                    .padding(horizontal = 12.dp, vertical = 7.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (repo.checked) {
                    Icon(Icons.Default.Check, contentDescription = null, tint = MeowColors.Brand, modifier = Modifier.size(14.dp))
                }
                Text(
                    text = repo.name,
                    style = MeowType.Meta,
                    color = if (repo.checked) MeowColors.TextPrimary else UncheckedText,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                )
                if (repo.count > 0) {
                    Text(
                        text = repo.count.toString(),
                        style = MeowType.Badge,
                        color = if (repo.checked) MeowColors.Brand else UncheckedMuted,
                    )
                }
            }
        }
    }
}
