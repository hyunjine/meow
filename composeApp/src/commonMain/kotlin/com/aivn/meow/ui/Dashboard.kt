package com.aivn.meow.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.UriHandler
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isMetaPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aivn.meow.data.DashboardSnapshot
import com.aivn.meow.data.SectionResult
import com.aivn.meow.config.RepoPrefs
import com.aivn.meow.data.RepoUniverse
import com.aivn.meow.data.onlyCheckedRepos
import com.aivn.meow.data.repoShortName
import com.aivn.meow.model.PullRequest
import com.aivn.meow.theme.MeowColors
import com.aivn.meow.theme.glassSurface
import com.aivn.meow.ui.card.CardDiscussionStore
import com.aivn.meow.ui.card.LocalCardDiscussions
import com.aivn.meow.ui.common.LocalCompactLayout
import com.aivn.meow.ui.common.MeowType
import com.aivn.meow.ui.common.LocalOpenSettings
import com.aivn.meow.ui.common.PageHeader
import com.aivn.meow.ui.common.pageBodyWidth
import com.aivn.meow.ui.common.pageContent
import com.aivn.meow.ui.detail.DetailItem
import com.aivn.meow.ui.detail.DetailModal
import com.aivn.meow.ui.detail.toDetailItem
import com.aivn.meow.ui.sections.MentionsSection
import com.aivn.meow.ui.sections.MyIssueCommentsSection
import com.aivn.meow.ui.sections.MyPrStatusSection
import com.aivn.meow.util.formatKst
import com.aivn.meow.util.formatSyncLabel
import com.aivn.meow.util.relativeTime

@Composable
fun Dashboard(
    state: DashboardUiState,
    onRefresh: () -> Unit,
    onOpenPr: (PullRequest) -> Unit,
    onOpenUrl: (String) -> Unit,
    repoPrefs: RepoPrefs,
    repoUniverse: RepoUniverse?,
    onToggleFavorite: (String) -> Unit,
    onToggleSidebarRepo: (String) -> Unit,
    onMoveFavorite: (String, Int) -> Unit,
    discussions: CardDiscussionStore? = null,
    webhookWarning: String? = null,
) {
    Box(
        modifier = Modifier.fillMaxSize().background(MeowColors.Background),
    ) {
        when (state) {
            is DashboardUiState.Loading -> CenteredLoading("PR 목록을 불러오는 중…")
            is DashboardUiState.Error -> CenteredError(state.failure, onRefresh)
            is DashboardUiState.Loaded -> CompositionLocalProvider(LocalCardDiscussions provides discussions) {
                DashboardContent(state, onRefresh, onOpenPr, onOpenUrl, repoPrefs, repoUniverse, onToggleFavorite, onToggleSidebarRepo, onMoveFavorite, webhookWarning)
            }
        }
    }
}

@Composable
private fun DashboardContent(
    state: DashboardUiState.Loaded,
    onRefresh: () -> Unit,
    onOpenPr: (PullRequest) -> Unit,
    onOpenUrl: (String) -> Unit,
    repoPrefs: RepoPrefs,
    repoUniverse: RepoUniverse?,
    onToggleFavorite: (String) -> Unit,
    onToggleSidebarRepo: (String) -> Unit,
    onMoveFavorite: (String, Int) -> Unit,
    webhookWarning: String?,
) {
    // #119 카드 본문(마크다운) 속 링크도 앱의 onOpenUrl 로 연다.
    val uriHandler = remember(onOpenUrl) {
        object : UriHandler {
            override fun openUri(uri: String) = onOpenUrl(uri)
        }
    }
    val compact = LocalCompactLayout.current
    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        val bodyWidth = pageBodyWidth(maxWidth)
        CompositionLocalProvider(LocalUriHandler provides uriHandler) {
            DashboardBody(
                state = state,
                // 본문이 좁으면 사이드바를 숨기고 메인만 보여준다
                // #165 폰은 사이드바 대신 탭 위에 즐겨찾기 칩 줄을 둔다
                showSidebar = !compact && bodyWidth >= SidebarMinBodyWidth,
                showFavoriteChips = compact,
                onRefresh = onRefresh,
                onOpenPr = onOpenPr,
                onOpenUrl = onOpenUrl,
                repoPrefs = repoPrefs,
                repoUniverse = repoUniverse,
                onToggleFavorite = onToggleFavorite,
                onToggleSidebarRepo = onToggleSidebarRepo,
                onMoveFavorite = onMoveFavorite,
                webhookWarning = webhookWarning,
            )
        }
    }
}

private val SidebarWidth = 240.dp
private val SidebarMinBodyWidth = 760.dp

@Composable
private fun DashboardBody(
    state: DashboardUiState.Loaded,
    showSidebar: Boolean,
    showFavoriteChips: Boolean,
    onRefresh: () -> Unit,
    onOpenPr: (PullRequest) -> Unit,
    onOpenUrl: (String) -> Unit,
    repoPrefs: RepoPrefs,
    repoUniverse: RepoUniverse?,
    onToggleFavorite: (String) -> Unit,
    onToggleSidebarRepo: (String) -> Unit,
    onMoveFavorite: (String, Int) -> Unit,
    webhookWarning: String?,
) {
    // 0 = 리뷰 대기 PR, 1.. = 보조 섹션. 앱은 항상 리뷰 대기 PR 탭으로 시작한다.
    var selectedTab by rememberSaveable { mutableStateOf(0) }
    // ↑/↓ · j/k 로 이동하는 키보드 포커스 인덱스 (현재 탭 항목 기준)
    // 키보드 선택 인덱스. -1 = 선택 없음 (↑↓ · j/k 를 처음 누를 때 선택 시작)
    var selectedIndex by rememberSaveable { mutableStateOf(-1) }
    // #144 상세 모달로 연 항목 url. null = 닫힘. 새로고침 후 현재 탭 목록에서 사라지면 닫는다.
    var openUrl by rememberSaveable { mutableStateOf<String?>(null) }
    var showRepoManager by remember { mutableStateOf(false) }
    val focusRequester = remember { FocusRequester() }

    val snapshot = state.snapshot
    val prs = snapshot.pullRequests
        .map { it.copy(relativeTime = relativeTime(it.updatedAtIso)) }
        // 리뷰 대기 PR 은 오래 기다린 것부터 (정렬 선택 없음).
        .sortedBy { it.updatedAtIso }

    val sections = snapshot.sections
    // '모두 확인' 으로 비운 섹션 id. 다음 로딩 결과(fetchedAtIso 가 바뀜)가 오면 초기화된다.
    // 다른 화면에 있는 동안 새 결과가 와도 초기화되도록 어느 결과에서 비웠는지 함께 저장한다.
    var clearedSections by rememberSaveable(stateSaver = ClearedSectionsSaver) {
        mutableStateOf(snapshot.fetchedAtIso to emptySet<String>())
    }
    val clearedSectionIds = clearedSections.second.takeIf { clearedSections.first == snapshot.fetchedAtIso }.orEmpty()
    fun itemsOf(result: SectionResult) = if (result.section.id in clearedSectionIds) emptyList() else result.items

    // #127 사이드바 레포 목록: 즐겨찾기 순서대로 (항목이 없어도 표시). 개수는 같은 url 을 한 번만 센다.
    val repoEntries = prs.map { it.repoFullName to it.url } +
        sections.flatMap { result -> itemsOf(result).map { it.repoFullName to it.url } }
    val repoCounts = repoEntries
        .groupBy({ it.first.lowercase() }, { it.second })
        .mapValues { (_, urls) -> urls.toSet().size }
    val checkedRepos = repoPrefs.checkedFavorites
    val sidebarRepos = repoPrefs.favorites.map { fullName ->
        SidebarRepo(
            fullName = fullName,
            name = repoShortName(fullName),
            checked = fullName in repoPrefs.checked,
            count = repoCounts[fullName.lowercase()] ?: 0,
        )
    }
    // 오른쪽 내용은 사이드바에서 체크한 즐겨찾기 레포의 항목만 (사이드바를 숨겨도 같은 기준). 체크가 없으면 빈 상태.
    val nothingChecked = checkedRepos.isEmpty()
    val visiblePrs = prs.onlyCheckedRepos(checkedRepos) { it.repoFullName }
    fun visibleItemsOf(result: SectionResult) = itemsOf(result).onlyCheckedRepos(checkedRepos) { it.repoFullName }

    val tabKeys = listOf(REVIEW_TAB_KEY) + sections.map { it.section.id }
    val allTabUrls = listOf(prs.map { it.url }) + sections.map { result -> itemsOf(result).map { it.url } }
    val tabUrls = listOf(visiblePrs.map { it.url }) + sections.map { result -> visibleItemsOf(result).map { it.url } }
    val tabIndex = selectedTab.coerceIn(0, tabKeys.lastIndex)
    val currentSection = sections.getOrNull(tabIndex - 1)
    // #144 현재 탭의 1열 목록 · 상세 모달 항목
    val currentItems: List<DetailItem> = if (currentSection == null) {
        visiblePrs.map { it.toDetailItem() }
    } else {
        val section = currentSection.section
        visibleItemsOf(currentSection).map {
            it.toDetailItem(
                showDiscussion = section.showsDiscussion,
                showKind = section.id in MixedKindSectionIds,
                // #130 내 PR 현황에만 머지 바
                mergeable = section.id == MyPrStatusSection.id,
            )
        }
    }
    val currentUrls = currentItems.map { it.url }

    // 탭별로 마지막으로 본 항목 url (메모리만). 탭의 첫 정상 결과와 선택 중인 탭은 본 것으로 기록한다.
    // 선택 중인 탭은 화면에 보인(체크한 레포의) 항목만 기존 기록에 더한다.
    // 화면 전환 후에도 유지해서, 다른 화면에 있는 동안 새로 생긴 항목의 빨간 점이 남게 한다.
    var seenUrls by rememberSaveable(stateSaver = SeenUrlsSaver) { mutableStateOf(emptyMap<String, Set<String>>()) }
    LaunchedEffect(allTabUrls, tabUrls, tabIndex) {
        seenUrls = seenUrls + tabKeys.indices
            .filter { i ->
                val loaded = i == 0 || sections[i - 1].errorMessage == null
                i == tabIndex || (tabKeys[i] !in seenUrls && loaded)
            }
            .associate { i ->
                val seen = seenUrls[tabKeys[i]]
                val urls = if (i == tabIndex && seen != null) seen + tabUrls[i] else allTabUrls[i]
                tabKeys[i] to urls.toSet()
            }
    }
    val tabs = tabKeys.indices.map { i ->
        val seen = seenUrls[tabKeys[i]]
        TabChipInfo(
            label = if (i == 0) "리뷰 대기 PR" else sections[i - 1].section.tabLabel,
            count = if (i == 0) visiblePrs.size else visibleItemsOf(sections[i - 1]).size,
            hasNew = i != tabIndex && seen != null && tabUrls[i].any { it !in seen },
        )
    }

    fun selectTab(index: Int) {
        selectedTab = index
        selectedIndex = -1
    }

    fun toggleSidebarRepo(repo: String) {
        onToggleSidebarRepo(repo)
        selectedIndex = -1
    }

    fun openDetail(index: Int) {
        val url = currentUrls.getOrNull(index) ?: return
        selectedIndex = index
        openUrl = url
    }

    fun openOriginal(item: DetailItem) {
        val pr = if (tabIndex == 0) visiblePrs.firstOrNull { it.url == item.url } else null
        if (pr != null) onOpenPr(pr) else onOpenUrl(item.url)
    }

    val openItem = openUrl?.let { url -> currentItems.firstOrNull { it.url == url } }
    // 열린 항목이 목록에서 빠지면(새로고침 · 사이드바 체크 해제) 모달을 닫는다
    LaunchedEffect(openUrl, openItem == null) { if (openUrl != null && openItem == null) openUrl = null }

    // 정렬 · 새로고침으로 목록이 줄어들면 선택 인덱스를 유효 범위로 맞춘다
    LaunchedEffect(currentUrls.size) {
        if (selectedIndex >= 0) selectedIndex = selectedIndex.coerceAtMost(currentUrls.lastIndex)
    }
    // 시작 시 · 관리 모달 · 상세 모달을 닫은 뒤 키보드 단축키가 다시 동작하도록 포커스를 가져온다
    val anyModalOpen = showRepoManager || openUrl != null
    // #155 글자를 고르면 SelectionContainer 가 포커스를 가져간다. 그 안의 키도 위로 올라와 단축키는 동작하지만,
    // 포커스를 가진 선택 영역이 사라지면(새로고침으로 오류 문구가 없어지는 등) 포커스가 비므로 다시 가져온다.
    var screenHasFocus by remember { mutableStateOf(false) }
    LaunchedEffect(anyModalOpen, screenHasFocus) { if (!anyModalOpen && !screenHasFocus) focusRequester.requestFocus() }

    Box(modifier = Modifier.fillMaxSize()) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .onFocusChanged { screenHasFocus = it.hasFocus }
                .focusRequester(focusRequester)
                .focusable()
                .onPreviewKeyEvent { keyEvent ->
                    if (keyEvent.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                    // ⌘1~⌘9 탭 전환
                    val shortcutTab = TabShortcutKeys.indexOf(keyEvent.key)
                    if (keyEvent.isMetaPressed && shortcutTab in tabKeys.indices) {
                        selectTab(shortcutTab)
                        return@onPreviewKeyEvent true
                    }
                    when (keyEvent.key) {
                        Key.DirectionDown, Key.J -> {
                            if (currentUrls.isNotEmpty()) selectedIndex = (selectedIndex + 1).coerceIn(0, currentUrls.lastIndex)
                            true
                        }
                        Key.DirectionUp, Key.K -> {
                            if (currentUrls.isNotEmpty()) selectedIndex = if (selectedIndex < 0) 0 else (selectedIndex - 1).coerceAtLeast(0)
                            true
                        }
                        // #144 Enter · Space = 선택한 항목의 상세 모달
                        Key.Enter, Key.NumPadEnter, Key.Spacebar -> {
                            openDetail(selectedIndex)
                            true
                        }
                        Key.R -> {
                            if (keyEvent.isMetaPressed) {
                                onRefresh()
                                true
                            } else {
                                false
                            }
                        }
                        else -> false
                    }
                }
                .verticalScroll(rememberScrollState()),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(
                modifier = Modifier.pageContent(),
                verticalArrangement = Arrangement.spacedBy(20.dp),
            ) {
                PageHeader(
                    title = "GitHub",
                    syncLabel = "마지막 동기화",
                    syncValue = formatSyncLabel(snapshot.fetchedAtIso),
                    onSync = onRefresh,
                    syncOk = state.refreshError == null,
                    syncing = state.refreshing,
                    modifier = Modifier.fillMaxWidth(),
                )
                state.refreshError?.let { failure ->
                    RefreshErrorBanner(failure = failure, onRetry = onRefresh, modifier = Modifier.fillMaxWidth())
                }
                webhookWarning?.let { WebhookWarningBanner(it, Modifier.fillMaxWidth()) }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(24.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    if (showSidebar) {
                        RepoSidebar(
                            repos = sidebarRepos,
                            onToggle = ::toggleSidebarRepo,
                            onMove = onMoveFavorite,
                            onManage = { showRepoManager = true },
                            modifier = Modifier.width(SidebarWidth),
                        )
                    }
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(20.dp),
                    ) {
                        if (showFavoriteChips) {
                            FavoriteChipRow(
                                repos = sidebarRepos,
                                onToggle = ::toggleSidebarRepo,
                                onManage = { showRepoManager = true },
                            )
                        }
                        DashboardTabBar(
                            tabs = tabs,
                            selectedIndex = tabIndex,
                            onSelect = ::selectTab,
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            currentSection?.section?.headerAction?.let { action ->
                                GlassChip(
                                    text = action.label,
                                    onClick = {
                                        action.perform()
                                        clearedSections = snapshot.fetchedAtIso to (clearedSectionIds + currentSection.section.id)
                                    },
                                )
                            }
                        }
                        if (nothingChecked) {
                            EmptyStateCard(
                                title = if (showFavoriteChips) "위 즐겨찾기 칩에서 레포를 골라 주세요" else "사이드바에서 레포를 체크해 주세요",
                                hint = "체크한 즐겨찾기 레포의 항목만 여기에 보여요",
                                modifier = Modifier.fillMaxWidth(),
                            )
                        } else if (currentSection == null) {
                            if (visiblePrs.isEmpty()) {
                                EmptyStateCard("리뷰 요청이 없습니다 🎉", "여유로운 하루 보내세요", Modifier.fillMaxWidth())
                            } else {
                                ItemList(currentItems, selectedIndex, onOpen = ::openDetail)
                            }
                        } else {
                            SectionTabContent(
                                result = currentSection,
                                items = currentItems,
                                selectedIndex = selectedIndex,
                                onOpen = ::openDetail,
                            )
                        }
                    }
                }
            }
        }
        openItem?.let { item ->
            DetailModal(
                item = item,
                onClose = { openUrl = null },
                onOpenOriginal = { openOriginal(item) },
                onPrevious = { openDetail(currentUrls.indexOf(item.url) - 1) },
                onNext = { openDetail(currentUrls.indexOf(item.url) + 1) },
            )
        }
        if (showRepoManager) {
            RepoManagerDialog(
                universe = repoUniverse,
                fallbackOrg = "Team-AIVN",
                favorites = repoPrefs.favorites,
                onToggleFavorite = onToggleFavorite,
                onDismiss = { showRepoManager = false },
            )
        }
    }
}

// 드로워로 다른 화면에 다녀와도 GitHub 화면 상태를 유지하기 위한 Saver (App 의 SaveableStateHolder 에 저장)
private val SeenUrlsSaver = Saver<Map<String, Set<String>>, HashMap<String, ArrayList<String>>>(
    save = { map -> HashMap(map.mapValues { ArrayList(it.value) }) },
    restore = { map -> map.mapValues { it.value.toSet() } },
)
private val ClearedSectionsSaver = Saver<Pair<String, Set<String>>, ArrayList<String>>(
    save = { (fetchedAt, ids) -> ArrayList(listOf(fetchedAt) + ids) },
    restore = { it.first() to it.drop(1).toSet() },
)

/** ⌘ 와 함께 눌러 탭을 고르는 숫자 키. 인덱스 = 탭 인덱스. */
private val TabShortcutKeys = listOf(
    Key.One, Key.Two, Key.Three, Key.Four, Key.Five, Key.Six, Key.Seven, Key.Eight, Key.Nine,
)

/** #144 이슈 · PR 이 섞여 목록 행에 `PR` / `Issue` 칩을 붙이는 섹션. */
private val MixedKindSectionIds = setOf(MentionsSection.id, MyIssueCommentsSection.id)

/** 새 항목 점 추적에 쓰는 리뷰 대기 PR 탭 키. 섹션 탭은 섹션 id 를 쓴다. */
private const val REVIEW_TAB_KEY = "review-requests"

@Composable
private fun SectionTabContent(
    result: SectionResult,
    items: List<DetailItem>,
    selectedIndex: Int,
    onOpen: (Int) -> Unit,
) {
    val section = result.section
    when {
        // 첫 로딩부터 실패해 보여줄 목록이 없으면 오류만 카드로 표시
        items.isEmpty() && result.errorMessage != null -> EmptyStateCard(
            title = "불러오지 못했어요",
            hint = result.errorMessage,
            modifier = Modifier.fillMaxWidth(),
            titleColor = MeowColors.Error,
        )
        items.isEmpty() -> EmptyStateCard(section.emptyTitle, section.emptyHint, Modifier.fillMaxWidth())
        else -> Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            result.errorMessage?.let { message ->
                SelectionContainer {
                    Text(
                        text = "불러오지 못했어요 · $message",
                        style = MeowType.Meta,
                        color = MeowColors.Error,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            ItemList(items, selectedIndex, onOpen)
        }
    }
}

/** #144 모든 탭 공통 1열 목록. 행 사이 10dp. 행을 누르면 [onOpen] (상세 모달). */
@Composable
private fun ItemList(items: List<DetailItem>, selectedIndex: Int, onOpen: (Int) -> Unit) {
    Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        items.forEachIndexed { index, item ->
            ListRow(item = item, isSelected = index == selectedIndex, onClick = { onOpen(index) })
        }
    }
}

@Composable
private fun CenteredLoading(message: String) {
    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        CircularProgressIndicator(modifier = Modifier.size(32.dp), color = MeowColors.Brand)
        Text(
            text = message,
            modifier = Modifier.padding(top = 16.dp),
            color = MeowColors.TextSecondary,
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium,
        )
    }
}

/** 실패 원인별 제목 · 해결 안내 문구. */
private data class FailureGuide(val title: String, val hint: String)

private fun LoadFailure.guide(): FailureGuide = when (this) {
    is LoadFailure.Auth -> FailureGuide(
        title = "GitHub 토큰이 만료됐거나 권한이 부족해요",
        hint = "repo:read + read:org 권한 토큰을 새로 발급해 환경변수 GITHUB_TOKEN 또는 " +
            "~/.config/meow/token 에 교체한 뒤 다시 시도를 눌러 주세요.",
    )
    is LoadFailure.RateLimited -> {
        val quota = if (remaining != null && limit != null) "남은 쿼터 $remaining/$limit · " else ""
        val reset = resetAt?.let { "${formatKst(it)} (KST) 이후 다시 시도해 주세요." }
            ?: "잠시 후 다시 시도해 주세요."
        FailureGuide(title = "GitHub API 사용 한도를 초과했어요", hint = quota + reset)
    }
    is LoadFailure.Other -> FailureGuide(
        title = "불러오는 중 문제가 발생했어요",
        hint = "환경변수 GITHUB_TOKEN 또는 ~/.config/meow/token 을 확인한 뒤 다시 시도해 보세요.",
    )
}

@Composable
private fun CenteredError(failure: LoadFailure, onRetry: () -> Unit) {
    val guide = failure.guide()
    Column(
        modifier = Modifier.fillMaxSize().padding(40.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        // #155 오류 원문 · 안내를 복사할 수 있게 한다.
        SelectionContainer {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(
                    text = guide.title,
                    color = MeowColors.TextPrimary,
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Bold,
                )
                Text(
                    text = failure.message,
                    modifier = Modifier.padding(top = 12.dp),
                    style = MeowType.Body,
                    color = MeowColors.TextSecondary,
                )
                Text(
                    text = guide.hint,
                    modifier = Modifier.padding(top = 8.dp),
                    style = MeowType.Meta,
                    color = MeowColors.TextTertiary,
                )
            }
        }
        RetryButton(onClick = onRetry, modifier = Modifier.padding(top = 20.dp))
        // #165 아이폰: 토큰을 바로 바꿀 수 있게 설정 화면으로 보낸다.
        LocalOpenSettings.current?.let { openSettings ->
            Text(
                text = "설정에서 토큰 바꾸기",
                modifier = Modifier
                    .padding(top = 8.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .clickable(onClick = openSettings)
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                style = MeowType.Meta,
                color = MeowColors.Brand,
                fontWeight = FontWeight.SemiBold,
            )
        }
    }
}

/** 목록은 유지한 채 새로고침 실패 사실과 재시도를 안내하는 배너. */
@Composable
private fun RefreshErrorBanner(failure: LoadFailure, onRetry: () -> Unit, modifier: Modifier = Modifier) {
    // 일반 오류는 원문 메시지를, 토큰 · rate limit 은 해결 안내를 보여준다.
    val (title, detail) = when (failure) {
        is LoadFailure.Other -> "새로고침에 실패했어요" to failure.message
        else -> failure.guide().let { it.title to it.hint }
    }
    Row(
        modifier = modifier
            .glassSurface(corner = 20.dp, borderColor = MeowColors.Error.copy(alpha = 0.45f), elevation = 4.dp)
            .background(MeowColors.Error.copy(alpha = 0.06f))
            .padding(horizontal = 20.dp, vertical = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // #155 실패 원인 문구를 복사할 수 있게 한다.
        SelectionContainer(modifier = Modifier.weight(1f)) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    text = "$title · 마지막으로 불러온 목록을 표시 중이에요",
                    style = MeowType.SectionHeading,
                    color = MeowColors.Error,
                )
                Text(
                    text = detail,
                    style = MeowType.Meta,
                    color = MeowColors.TextSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        RetryButton(onClick = onRetry)
    }
}

/** #189 체크했지만 실시간 알림을 받을 수 없는 레포 안내. */
@Composable
private fun WebhookWarningBanner(message: String, modifier: Modifier = Modifier) {
    Column(
        modifier = modifier
            .glassSurface(corner = 20.dp, borderColor = MeowColors.Warning.copy(alpha = 0.45f), elevation = 4.dp)
            .background(MeowColors.Warning.copy(alpha = 0.06f))
            .padding(horizontal = 20.dp, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(text = "일부 레포는 실시간 알림이 오지 않아요", style = MeowType.SectionHeading, color = MeowColors.TextPrimary)
        SelectionContainer { Text(text = message, style = MeowType.Meta, color = MeowColors.TextSecondary) }
    }
}

@Composable
private fun RetryButton(onClick: () -> Unit, modifier: Modifier = Modifier) {
    Row(
        modifier = modifier
            .clip(RoundedCornerShape(14.dp))
            .background(MeowColors.Brand)
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Default.Refresh, null, tint = MeowColors.Surface, modifier = Modifier.size(14.dp))
        Text(text = "다시 시도", style = MeowType.Meta, color = MeowColors.Surface, fontWeight = FontWeight.SemiBold)
    }
}
