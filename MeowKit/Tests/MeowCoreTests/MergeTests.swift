import Testing
@testable import MeowCore

private func pr(
    state: String = "OPEN", isDraft: Bool = false, mergeable: String = "MERGEABLE", status: String = "CLEAN",
    decision: String? = "APPROVED", approvals: Int = 2, ci: String? = "SUCCESS", repo: MergeState.Repo = .init()
) -> MergeState {
    MergeState(
        id: "PR_1", number: 42, title: "PR 제목", state: state, isDraft: isDraft, mergeable: mergeable, mergeStateStatus: status,
        reviewDecision: decision, latestOpinionatedReviews: Nodes(Array(repeating: ReviewStateNode(state: "APPROVED"), count: approvals)),
        commits: Nodes(ci.map { [CommitEdge(commit: .init(statusCheckRollup: .init(state: $0)))] } ?? []), repository: repo,
        body: "PR 본문", headRefName: "feat/#41-thing", headRepositoryOwner: Actor(login: "hyunjine"), author: Actor(login: "someone"))
}

private func only(_ methods: Set<MergeMethod>, default def: String = "MERGE") -> MergeState.Repo {
    MergeState.Repo(viewerDefaultMergeMethod: def, mergeCommitAllowed: methods.contains(.merge),
                    squashMergeAllowed: methods.contains(.squash), rebaseMergeAllowed: methods.contains(.rebase))
}

@Suite struct MergeVerdictTests {
    @Test func 머지_가능() {
        #expect(pr().verdict == MergeVerdict(enabled: true, title: "머지할 수 있어요", subtitle: "승인 2 · CI 통과 · 충돌 없음", tone: .ready))
        #expect(pr(status: "HAS_HOOKS").verdict.enabled)
        #expect(pr(status: "UNSTABLE", ci: "FAILURE").verdict.subtitle == "승인 2 · CI 실패 · 충돌 없음")
        #expect(pr(approvals: 0, ci: nil).verdict.subtitle == "승인됨 · 충돌 없음")
        #expect(pr(decision: nil, approvals: 0, ci: nil).verdict.subtitle == "충돌 없음")
    }

    @Test func 머지_불가_사유() {
        let cases: [(MergeState, String)] = [
            (pr(state: "CLOSED"), "닫힌 PR 이에요"), (pr(isDraft: true), "초안 PR 이에요"), (pr(status: "DRAFT"), "초안 PR 이에요"),
            (pr(mergeable: "CONFLICTING"), "충돌을 해결해야 해요"), (pr(status: "DIRTY"), "충돌을 해결해야 해요"),
            (pr(repo: only([])), "허용된 머지 방식이 없어요"), (pr(status: "BEHIND"), "베이스 브랜치보다 뒤처져 있어요"),
            (pr(status: "BLOCKED", decision: "CHANGES_REQUESTED"), "변경 요청이 있어요"), (pr(status: "BLOCKED", decision: "REVIEW_REQUIRED"), "승인이 필요해요"),
            (pr(status: "BLOCKED", ci: "ERROR"), "CI 가 실패했어요"), (pr(status: "BLOCKED", ci: "PENDING"), "CI 가 진행 중이에요"),
            (pr(status: "BLOCKED"), "브랜치 보호 규칙에 막혀 있어요"),
        ]
        for (state, title) in cases {
            #expect(state.verdict.title == title)
            #expect(!state.verdict.enabled)
            #expect(state.verdict.tone == .blocked)
        }
    }

    @Test func 확인_중과_이미_머지됨() {
        #expect(pr(mergeable: "UNKNOWN").verdict.retry)
        #expect(pr(status: "UNKNOWN").verdict.title == "머지 가능 여부 확인 중…")
        let merged = pr(state: "MERGED").verdict
        #expect(merged.title == "이미 머지됐어요" && !merged.enabled && merged.tone == .ready)
    }

    @Test func 방식_고르기() {
        #expect(pr().allowedMethods == [.merge, .squash, .rebase])
        let squashDefault = pr(repo: only([.merge, .squash, .rebase], default: "SQUASH"))
        #expect(squashDefault.method() == .squash)
        #expect(squashDefault.method(chosen: .rebase) == .rebase)
        let noMerge = pr(repo: only([.squash, .rebase]))
        #expect(noMerge.method() == .squash)
        #expect(noMerge.method(chosen: .merge) == .squash)
        #expect(pr(repo: only([])).method() == nil)
    }
}

@Suite struct MergeMessageTests {
    func merge(_ title: String, _ message: String) -> MergeMessage? {
        pr(repo: .init(mergeCommitTitle: title, mergeCommitMessage: message)).defaultMessage(.merge)
    }

    func squash(_ title: String, _ message: String, _ commits: [MergeState.Message], total: Int? = nil) -> MergeMessage? {
        var state = pr(repo: .init(squashMergeCommitTitle: title, squashMergeCommitMessage: message))
        state.allCommits = Nodes(commits.map { .init(commit: $0) }, totalCount: total ?? commits.count)
        return state.defaultMessage(.squash)
    }

    @Test func 머지_커밋() {
        #expect(merge("MERGE_MESSAGE", "PR_TITLE") == MergeMessage(title: "Merge pull request #42 from hyunjine/feat/#41-thing", body: "PR 제목"))
        #expect(merge("PR_TITLE", "PR_BODY") == MergeMessage(title: "PR 제목", body: "PR 본문"))
        #expect(merge("PR_TITLE", "BLANK")?.body == "")
        var state = pr()
        state.headRepositoryOwner = nil
        #expect(state.defaultMessage(.merge)?.title == "Merge pull request #42 from someone/feat/#41-thing")
        #expect(state.defaultMessage(.rebase) == nil)
    }

    @Test func 스쿼시_제목() {
        let one = [MergeState.Message(messageHeadline: "유일한 커밋")]
        #expect(squash("PR_TITLE", "PR_BODY", one) == MergeMessage(title: "PR 제목 (#42)", body: "PR 본문"))
        #expect(squash("COMMIT_OR_PR_TITLE", "BLANK", one) == MergeMessage(title: "유일한 커밋 (#42)", body: ""))
        #expect(squash("COMMIT_OR_PR_TITLE", "BLANK", one, total: 150)?.title == "PR 제목 (#42)")
        #expect(squash("COMMIT_OR_PR_TITLE", "BLANK", one + one)?.title == "PR 제목 (#42)")
    }

    @Test func 스쿼시_커밋_목록() {
        let commits = [MergeState.Message(messageHeadline: "첫 커밋", messageBody: "자세한 설명\n\n둘째 줄"), .init(messageHeadline: "둘째 커밋")]
        #expect(squash("PR_TITLE", "COMMIT_MESSAGES", commits)?.body == "* 첫 커밋\n  자세한 설명\n\n  둘째 줄\n\n* 둘째 커밋")
    }

    @Test func 잘린_제목을_다시_잇는다() {
        let cut = [MergeState.Message(messageHeadline: "Merge branch 'x' into fe…", messageBody: "…at/y\n\n# Conflicts:")]
        #expect(squash("COMMIT_OR_PR_TITLE", "COMMIT_MESSAGES", cut)
            == MergeMessage(title: "Merge branch 'x' into feat/y (#42)", body: "* Merge branch 'x' into feat/y\n  # Conflicts:"))
    }
}
