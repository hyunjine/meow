package com.aivn.meow.realtime

import com.aivn.meow.config.SupabaseConfig
import io.ktor.client.HttpClient
import io.ktor.client.engine.HttpClientEngineFactory
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.contentType
import io.ktor.http.isSuccess
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
private data class SubscriptionRequest(val client: String, val repos: List<String>)

/** 체크한 레포 하나의 웹훅 상태. [status] 값은 supabase/functions/meow-subscriptions/webhooks.ts 의 RepoStatus. */
@Serializable
data class RepoWebhook(val repo: String, val status: String)

/** [topic] 은 내 알림이 오는 Realtime 채널 이름. */
@Serializable
data class MeowSubscription(val topic: String, val repos: List<RepoWebhook> = emptyList())

/**
 * #189 사이드바에서 체크한 레포를 서버(meow-subscriptions)에 등록한다. 서버는 이 레포들의 알림만 저장 · 전송하고,
 * 웹훅이 없는 레포는 이 요청의 GitHub 토큰으로 웹훅을 등록한다.
 * [client] 는 기기 종류. 기기마다 체크 목록이 달라 서버가 따로 저장한다.
 */
class SubscriptionClient(
    private val config: SupabaseConfig,
    private val client: String,
    private val tokenProvider: () -> String,
    engineFactory: HttpClientEngineFactory<*>,
) {
    private val json = Json { ignoreUnknownKeys = true }
    private val http = HttpClient(engineFactory) { followRedirects = false }

    suspend fun sync(checked: List<String>): MeowSubscription {
        val response = http.post("${config.url.trimEnd('/')}/functions/v1/meow-subscriptions") {
            header("apikey", config.anonKey)
            header("X-GitHub-Token", tokenProvider())
            contentType(ContentType.Application.Json)
            setBody(json.encodeToString(SubscriptionRequest.serializer(), SubscriptionRequest(client, checked)))
        }
        val text = response.bodyAsText()
        check(response.status.isSuccess()) { "HTTP ${response.status.value}: ${text.take(200)}" }
        return json.decodeFromString(MeowSubscription.serializer(), text)
    }
}

/** 실시간 알림을 받을 수 없는 레포 안내. 모두 정상이면 null. */
fun List<RepoWebhook>.webhookWarning(): String? {
    fun names(vararg statuses: String) = filter { it.status in statuses }.joinToString(", ") { it.repo.substringAfter('/') }
    return listOfNotNull(
        names("no_admin").ifEmpty { null }?.let { "$it: 관리자 권한이 없어 웹훅을 등록하지 못했어요" },
        names("not_found", "error").ifEmpty { null }?.let { "$it: 웹훅을 확인하지 못했어요" },
    ).joinToString("\n").ifEmpty { null }
}
