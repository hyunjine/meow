package com.aivn.meow.realtime

import androidx.compose.ui.graphics.Color
import com.aivn.meow.config.SupabaseConfig
import com.aivn.meow.data.isClaudeBot
import com.aivn.meow.model.CiStatus
import com.aivn.meow.model.CommentMeta
import com.aivn.meow.model.CommentSource
import com.aivn.meow.model.ItemKind
import com.aivn.meow.model.Label
import com.aivn.meow.model.PullRequest
import com.aivn.meow.model.SectionItem
import com.aivn.meow.theme.MeowColors
import com.aivn.meow.ui.MeowNotice
import io.github.jan.supabase.createSupabaseClient
import io.github.jan.supabase.realtime.Realtime
import io.github.jan.supabase.realtime.RealtimeChannel
import io.github.jan.supabase.realtime.broadcastFlow
import io.github.jan.supabase.realtime.channel
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlin.math.abs

@Serializable
private data class PrLabelRow(val name: String, val color: String)

@Serializable
private data class PrEventRow(
    val id: String,
    @SerialName("delivery_id") val deliveryId: String? = null,
    @SerialName("requested_reviewer") val requestedReviewer: String,
    @SerialName("pr_url") val prUrl: String,
    @SerialName("pr_number") val prNumber: Int,
    @SerialName("pr_title") val prTitle: String,
    @SerialName("repo_full_name") val repoFullName: String,
    val author: String? = null,
    @SerialName("is_draft") val isDraft: Boolean = false,
    val labels: List<PrLabelRow> = emptyList(),
)

@Serializable
private data class NotifyEventRow(
    val id: String,
    val kind: String,
    @SerialName("target_login") val targetLogin: String,
    @SerialName("repo_full_name") val repoFullName: String,
    val number: Int,
    val title: String,
    val url: String,
    val actor: String? = null,
    val excerpt: String? = null,
    @SerialName("review_state") val reviewState: String? = null,
)

/**
 * #189 내 Broadcast 채널([MeowSubscription.topic])을 구독해 gh-webhook 이 보낸 알림을 [MeowNotice] 로 매핑한다.
 * `review_request` 는 리뷰 요청, `notify` 는 멘션 · 댓글 · 답글 · 할당 · 내 PR 리뷰.
 * 채널 이름은 GitHub 토큰으로 본인을 확인한 뒤에만 받으므로([SubscriptionClient]), 공개 키만으로는 구독할 수 없다.
 */
class RealtimeService(private val config: SupabaseConfig) {

    private val json = Json { ignoreUnknownKeys = true; isLenient = true }

    /** [onReconnected] 는 끊겼던 구독이 다시 붙을 때마다 불린다 (첫 구독은 제외). */
    fun subscribeNotices(topic: String, login: String, onReconnected: () -> Unit): Flow<MeowNotice> = channelFlow {
        val client = createSupabaseClient(config.url, config.anonKey) { install(Realtime) }
        try {
            val channel = client.channel(topic)
            val reviewRequests = channel.broadcastFlow<JsonObject>("review_request").mapNotNull { payload ->
                runCatching { json.decodeFromJsonElement(PrEventRow.serializer(), payload) }
                    .getOrNull()
                    ?.takeIf { it.requestedReviewer.equals(login, ignoreCase = true) }
                    ?.let { MeowNotice.ReviewRequested(it.toDomain()) }
            }
            val others = channel.broadcastFlow<JsonObject>("notify").mapNotNull { payload ->
                runCatching { json.decodeFromJsonElement(NotifyEventRow.serializer(), payload) }
                    .getOrNull()
                    ?.takeIf { it.targetLogin.equals(login, ignoreCase = true) }
                    ?.toNotice()
            }
            launch {
                channel.status
                    .filter { it == RealtimeChannel.Status.SUBSCRIBED }
                    .drop(1)
                    .collect { onReconnected() }
            }
            launch { merge(reviewRequests, others).collect { send(it) } }
            channel.subscribe()
            awaitCancellation()
        } finally {
            withContext(NonCancellable) { runCatching { client.close() } }
        }
    }
}

/**
 * 전체 조회 섹션의 [SectionItem] 과 같은 모양으로 매핑해 #66 알림 문구를 그대로 쓴다.
 * 새 댓글은 detail · body 를 섹션과 같은 형식("@작성자 님의 댓글", 댓글 본문)으로, 멘션은 멘션한 사람을 작성자로 둔다.
 * #84 새 댓글 계열 kind 는 url 이 댓글(리뷰) url 이라 섹션 항목과 같은 url 로 중복이 걸러진다.
 */
private fun NotifyEventRow.toNotice(): MeowNotice? {
    // #104 claude[bot] 의 댓글 · 리뷰(와 그 안의 멘션)는 알리지 않는다. 이미 배포된 gh-webhook 이 보낸 행도 여기서 거른다.
    if (isClaudeBot(actor)) return null
    val repoShort = repoFullName.substringAfter('/', repoFullName)
    val color = colorForRepo(repoShort)
    val authorLogin = actor ?: "unknown"
    val commentSource = when (kind) {
        "new_comment" -> CommentSource.MyIssue
        "pr_comment" -> CommentSource.MyPr
        "pr_review_comment" -> CommentSource.PrReview
        "thread_comment" -> CommentSource.Thread
        "line_comment" -> CommentSource.LineComment
        "line_reply" -> CommentSource.LineReply
        else -> null
    }
    val item = SectionItem(
        kind = if ("/pull/" in url) ItemKind.PullRequest else ItemKind.Issue,
        repo = repoShort,
        repoColor = color,
        number = number,
        title = title,
        author = authorLogin,
        authorInitials = initialsFrom(authorLogin),
        updatedAtIso = "",
        labels = emptyList(),
        url = url,
        detail = when (commentSource) {
            null -> null
            CommentSource.PrReview -> "@$authorLogin 님의 리뷰 의견"
            else -> "@$authorLogin 님의 댓글"
        },
        body = excerpt,
        comment = commentSource?.let {
            CommentMeta(source = it, commenter = authorLogin, threadUrl = url.substringBefore('#'))
        },
        repoFullName = repoFullName,
    )
    if (commentSource != null) return MeowNotice.NewComment(item)
    return when (kind) {
        "mentioned" -> MeowNotice.Mentioned(item)
        "assigned" -> MeowNotice.Assigned(item)
        "pr_review" -> when (reviewState) {
            "approved" -> MeowNotice.MyPrReviewed(item.copy(reviewState = "APPROVED"), approved = true)
            "changes_requested" -> MeowNotice.MyPrReviewed(item.copy(reviewState = "CHANGES_REQUESTED"), approved = false)
            else -> null
        }
        else -> null
    }
}

private fun PrEventRow.toDomain(): PullRequest {
    val repoShort = repoFullName.substringAfter('/', repoFullName)
    val color = colorForRepo(repoShort)
    val authorLogin = author ?: "unknown"
    return PullRequest(
        repo = repoShort,
        repoColor = color,
        number = prNumber,
        title = prTitle,
        author = authorLogin,
        authorInitials = initialsFrom(authorLogin),
        relativeTime = "방금 업데이트",
        updatedAtIso = "", // Realtime 이벤트엔 GitHub updated_at 이 없음 — 대시보드 카드는 이어지는 전체 조회에서 정확해짐
        isDraft = isDraft,
        ci = CiStatus.Pending,
        labels = labels.take(4).map { Label(text = it.name, color = hexColorOrFallback(it.color, color)) },
        url = prUrl,
        repoFullName = repoFullName,
    )
}

private val palette = listOf(
    MeowColors.Brand,
    MeowColors.Violet,
    MeowColors.Teal,
    MeowColors.Warning,
    MeowColors.Success,
    MeowColors.Grey,
    MeowColors.Error,
)

private fun colorForRepo(repo: String): Color {
    val hash = repo.fold(0) { acc, c -> acc * 31 + c.code }
    return palette[abs(hash) % palette.size]
}

private fun hexColorOrFallback(hex: String, fallback: Color): Color {
    val v = hex.trim().removePrefix("#")
    if (v.length != 6) return fallback
    val r = v.substring(0, 2).toIntOrNull(16) ?: return fallback
    val g = v.substring(2, 4).toIntOrNull(16) ?: return fallback
    val b = v.substring(4, 6).toIntOrNull(16) ?: return fallback
    return Color(r / 255f, g / 255f, b / 255f)
}

private fun initialsFrom(login: String): String {
    val parts = login.split(Regex("[._-]+")).filter { it.isNotBlank() }
    return when {
        parts.size >= 2 -> (parts[0].take(1) + parts[1].take(1)).uppercase()
        login.length >= 2 -> login.take(2).uppercase()
        login.isNotEmpty() -> login.take(1).uppercase()
        else -> "?"
    }
}
