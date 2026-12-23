package com.aivn.meow.realtime

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class WebhookWarningTest {
    @Test
    fun workingReposHaveNoWarning() {
        assertNull(listOf("ok", "created", "updated", "org").map { RepoWebhook("o/$it", it) }.webhookWarning())
    }

    @Test
    fun failedReposAreNamedByReason() {
        val repos = listOf(RepoWebhook("o/a", "no_admin"), RepoWebhook("o/b", "ok"), RepoWebhook("o/c", "error"))
        assertEquals("a: 관리자 권한이 없어 웹훅을 등록하지 못했어요\nc: 웹훅을 확인하지 못했어요", repos.webhookWarning())
    }
}
