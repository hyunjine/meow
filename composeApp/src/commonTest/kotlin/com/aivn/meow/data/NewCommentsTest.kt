package com.aivn.meow.data

import com.aivn.meow.github.Author
import com.aivn.meow.github.CommentAuthor
import com.aivn.meow.github.CommentThreadNode
import com.aivn.meow.github.LabelConnection
import com.aivn.meow.github.LineThreadConnection
import com.aivn.meow.github.LineThreadNode
import com.aivn.meow.github.RepositoryNode
import com.aivn.meow.github.ThreadCommentConnection
import com.aivn.meow.github.ThreadCommentNode
import com.aivn.meow.model.CommentSource
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.time.Instant

/** #189 코드 줄 댓글 · 답글 고르기. */
class NewCommentsTest {
    private val since = Instant.parse("2026-12-20T00:00:00Z")

    private fun line(login: String, day: Int, published: Int = day, type: String = "User") = ThreadCommentNode(
        author = CommentAuthor(login, type),
        body = "b",
        createdAt = "2026-12-${day}T00:00:00Z",
        submittedAt = "2026-12-${published}T00:00:00Z",
        url = "$login-$day",
    )

    private fun pr(author: String, vararg threads: List<ThreadCommentNode>) = CommentThreadNode(
        typename = "PullRequest",
        number = 1,
        title = "t",
        url = "u",
        updatedAt = "2026-12-23T00:00:00Z",
        author = Author(login = author, avatarUrl = ""),
        repository = RepositoryNode("o/r"),
        labels = LabelConnection(emptyList()),
        reviewThreads = LineThreadConnection(threads.map { LineThreadNode(ThreadCommentConnection(it)) }),
    )

    private fun CommentThreadNode.picked() = newCommentsFor("me", since).map { it.source to it.node.url }

    @Test
    fun replyAfterMyLineCommentIsPicked() {
        assertEquals(
            listOf(CommentSource.LineReply to "a-22"),
            pr("a", listOf(line("me", 21), line("a", 22))).picked(),
        )
    }

    @Test
    fun repliesBeforeMyLastAndOtherThreadsAreIgnored() {
        assertEquals(emptyList(), pr("a", listOf(line("me", 21), line("a", 22), line("me", 23)), listOf(line("b", 22))).picked())
    }

    @Test
    fun allLineCommentsOnMyPrExceptClaudeAndOld() {
        assertEquals(
            listOf(CommentSource.LineComment to "b-22"),
            pr("me", listOf(line("b", 19), line("claude", 21, type = "Bot"), line("b", 22), line("me", 23))).picked(),
        )
    }

    @Test
    fun publishedTimeDecidesOrder() {
        // 내 답글보다 먼저 쓰기 시작했지만 리뷰 제출로 나중에 공개된 답글.
        assertEquals(
            listOf(CommentSource.LineReply to "a-21"),
            pr("a", listOf(line("me", 22), line("a", 21, published = 23))).picked(),
        )
    }
}
