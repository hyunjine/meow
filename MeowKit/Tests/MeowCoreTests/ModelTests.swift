import Foundation
import Testing
@testable import MeowCore

@Suite struct RepoPrefsTests {
    let org = "Team-AIVN"

    @Test func 예전_이름은_org_레포로_옮기고_체크가_없으면_모두_체크한다() {
        let prefs = RepoPrefs.restore(favorites: ["hyunjine/meow", "ChatSea-Android", "Team-AIVN/ChatSea-Android"], checked: nil, org: org)
        #expect(prefs == RepoPrefs(favorites: ["hyunjine/meow", "Team-AIVN/ChatSea-Android"], checked: ["hyunjine/meow", "Team-AIVN/ChatSea-Android"]))
    }

    @Test func 저장된_체크를_되살리고_즐겨찾기에_없는_체크는_버린다() {
        #expect(RepoPrefs.restore(favorites: ["a/1", "b/2"], checked: ["b/2", "c/3"], org: org)?.checked == ["b/2"])
        #expect(RepoPrefs.restore(favorites: ["a/1"], checked: [], org: org)?.checked == [])
        #expect(RepoPrefs.restore(favorites: nil, checked: nil, org: org) == nil)
    }

    @Test func 즐겨찾기_해제는_체크도_지우고_다시_추가해도_돌아오지_않는다() {
        var prefs = RepoPrefs(favorites: ["a/1", "b/2"], checked: ["a/1", "b/2"])
        prefs.toggleFavorite("a/1")
        #expect(prefs == RepoPrefs(favorites: ["b/2"], checked: ["b/2"]))
        prefs.toggleFavorite("a/1")
        #expect(prefs == RepoPrefs(favorites: ["b/2", "a/1"], checked: ["b/2"]))
    }

    @Test func 체크는_즐겨찾기만_되고_순서는_즐겨찾기를_따른다() {
        var prefs = RepoPrefs(favorites: ["b/2", "a/1", "c/3"], checked: ["c/3"])
        prefs.toggleChecked("b/2")
        prefs.toggleChecked("x/9")
        #expect(prefs.checkedFavorites == ["b/2", "c/3"])
        prefs.toggleChecked("b/2")
        #expect(prefs.checkedFavorites == ["c/3"])
    }

    @Test(arguments: [
        ("a/1", 2, ["b/2", "c/3", "a/1", "d/4"]), ("d/4", 0, ["d/4", "a/1", "b/2", "c/3"]),
        ("b/2", 99, ["a/1", "c/3", "d/4", "b/2"]), ("c/3", -1, ["c/3", "a/1", "b/2", "d/4"]),
        ("a/1", 0, ["a/1", "b/2", "c/3", "d/4"]), ("x/9", 1, ["a/1", "b/2", "c/3", "d/4"]),
    ]) func 순서_이동(repo: String, index: Int, expected: [String]) {
        var prefs = RepoPrefs(favorites: ["a/1", "b/2", "c/3", "d/4"], checked: ["b/2"])
        prefs.moveFavorite(repo, to: index)
        #expect(prefs == RepoPrefs(favorites: expected, checked: ["b/2"]))
    }

    @Test func 첫_실행은_겹치지_않게_담고_모두_체크한다() {
        let prefs = RepoPrefs.seeded(["a/1", "b/2", "b/2"])
        #expect(prefs.favorites == ["a/1", "b/2"])
        #expect(prefs.checkedFavorites == prefs.favorites)
    }
}

@Suite struct ItemTests {
    @Test func 브랜치_표기() {
        #expect(PRBranches(headRef: "feat/x", baseRef: "main")?.label == "feat/x → main")
        #expect(PRBranches(headRef: "feat/x", baseRef: "main", isCrossRepository: true, headOwner: "fork")?.head == "fork:feat/x")
        #expect(PRBranches(headRef: "feat/x", baseRef: "main", isCrossRepository: false, headOwner: "me")?.head == "feat/x")
        #expect(PRBranches(headRef: "feat/x", baseRef: "main", isCrossRepository: true)?.head == "feat/x")
        #expect(PRBranches(headRef: "", baseRef: "dev") == nil)
        #expect(PRBranches(headRef: "feat/x", baseRef: nil) == nil)
    }

    @Test(arguments: [("abcde", 5, "abcde"), ("abcdefghij", 7, "abc…hij"), ("abcdefghij", 8, "abcd…hij"), ("abc", 0, ""), ("abc", 1, "…"), ("abc", 2, "a…")])
    func 가운데_줄임(text: String, max: Int, expected: String) {
        #expect(middleEllipsis(text, max: max) == expected)
    }

    @Test func 레포_필터는_owner_까지_보고_대소문자는_무시한다() {
        let repos = ["Team-AIVN/ChatSea-Android", "hyunjine/meow", "Team-AIVN/x", "hyunjine/meow"]
        #expect(repos.only(repos: ["HYUNJINE/meow"], repoOf: \.self) == ["hyunjine/meow", "hyunjine/meow"])
        #expect(repos.only(repos: ["Team-AIVN/meow"], repoOf: \.self).isEmpty)
        #expect(repos.only(repos: [], repoOf: \.self).isEmpty)
    }

    @Test func 이름_나누기와_이니셜() {
        #expect(repoShortName("hyunjine/meow") == "meow")
        #expect(repoOwner("hyunjine/meow") == "hyunjine")
        #expect(repoShortName("meow") == "meow")
        #expect(repoOwner("meow") == "")
        #expect(initials(login: "seung-lee") == "SL")
        #expect(initials(name: "Kim Min Su", login: "x") == "KM")
        #expect(initials(login: "hyunjine") == "HY")
        #expect(initials(login: "") == "?")
    }

    @Test func 라벨_색() {
        #expect(Tint.hex("#ff0000", fallback: .gray) == .rgb(1, 0, 0))
        #expect(Tint.hex("xyz", fallback: .gray) == .gray)
        #expect(Tint.forRepo("ChatSea-Android") == Tint.forRepo("ChatSea-Android"))
    }
}

@Suite struct TimeTests {
    let now = MeowTime.parse("2026-12-28T05:05:00Z")!

    @Test func 초_아래_자릿수가_있어도_읽는다() {
        #expect(MeowTime.parse("2026-12-28T05:05:00Z") != nil)
        #expect(MeowTime.parse("2026-12-28T05:05:00.123Z") != nil)
        #expect(MeowTime.parse("2026-12-28T05:05:00.123456Z") != nil)
        #expect(MeowTime.parse("어제") == nil)
        let date = Date(timeIntervalSince1970: 1_798_000_000.25)
        #expect(abs(MeowTime.parse(MeowTime.iso(date))!.timeIntervalSince(date)) < 0.01)
    }

    @Test func 동기화_시각은_오늘이면_시각만() {
        #expect(MeowTime.syncLabel(now, now: now) == "오늘 14:05")
        #expect(MeowTime.syncLabel(MeowTime.parse("2026-12-23T05:05:00Z")!, now: now) == "12/23 14:05")
        // UTC 로는 같은 날이지만 KST 로는 어제.
        #expect(MeowTime.syncLabel(MeowTime.parse("2026-12-27T14:59:00Z")!, now: now) == "12/27 23:59")
    }

    @Test(arguments: [("2026-12-28T05:04:30Z", "방금"), ("2026-12-28T05:00:00Z", "5분 전"), ("2026-12-28T02:00:00Z", "3시간 전"),
                      ("2026-12-26T05:00:00Z", "2일 전"), ("2026-10-20T05:00:00Z", "2달 전"), ("2024-12-01T05:00:00Z", "2년 전"), ("", "")])
    func 상대_시각(iso: String, expected: String) {
        #expect(MeowTime.relativeAgo(iso, now: now) == expected)
    }

    @Test func 업데이트_문구() {
        #expect(MeowTime.relativeUpdate("2026-12-28T05:04:30Z", now: now) == "방금 업데이트")
        #expect(MeowTime.relativeUpdate("2026-12-27T05:00:00Z", now: now) == "1일 전 업데이트")
    }
}

@Suite struct MarkdownTests {
    @Test(arguments: [
        ("## 작업 내용\n<!-- 안내 -->\n\n- 로그인 수정", "## 작업 내용\n\n- 로그인 수정"),
        ("본문\n\n<!--\n템플릿\n여러 줄\n-->\n\n\n\n끝", "본문\n\n끝"),
        ("본문\n<!-- 닫히지 않은 주석", "본문"),
        ("<img width=\"300\" alt=\"스크린샷\" src=\"https://x.dev/abc\" />", "![스크린샷](https://x.dev/abc)"),
        ("앞 <IMG src='https://x.dev/a.png'> 뒤", "앞 ![](https://x.dev/a.png) 뒤"),
        ("텍스트<img alt=\"x\">", "텍스트"),
        ("<img alt=\"a\" src=\"https://x.dev/a b.png\">", "![a](<https://x.dev/a b.png>)"),
        ("<a href=\"https://x.dev\">문서</a>", "[문서](https://x.dev)"),
        ("<a href=\"https://x.dev\"><img src=\"https://x.dev/l.png\" alt=\"로고\"></a>", "[![로고](https://x.dev/l.png)](https://x.dev)"),
        ("<details>\n<summary>로그 보기</summary>\n\n<span class=\"x\">내용</span>\n</details>", "**로그 보기**\n\n내용"),
        ("<h2 align=\"center\">제목</h2><b>굵게</b> <em>기울임</em> <code>코드</code>", "## 제목\n\n**굵게** *기울임* `코드`"),
        ("가<br>나", "가  \n나"),
        ("| a<br/>b | c |", "| a b | c |"),
        ("설명 <!-- 주석 -->\n\n```html\n<!-- 코드 -->\n<img src=\"a.png\">\n\n\n\n<b>x</b>\n```\n\n<b>밖</b>",
         "설명 \n\n```html\n<!-- 코드 -->\n<img src=\"a.png\">\n\n\n\n<b>x</b>\n```\n\n**밖**"),
        ("태그 `<img src=\"a\">` 와 `<!-- x -->`", "태그 `<img src=\"a\">` 와 `<!-- x -->`"),
        ("- [x] 완료\n- [ ] 남음\n\n> 인용 <https://x.dev> a < b", "- [x] 완료\n- [ ] 남음\n\n> 인용 <https://x.dev> a < b"),
        ("a\r\nb\r\n", "a\nb"),
    ]) func 다듬기(raw: String, expected: String) {
        #expect(GitHubMarkdown.preprocess(raw) == expected)
    }

    @Test func 평문() {
        let raw = "## 제목\n<!-- 안내 -->\n- [x] **완료** [링크](https://x.dev)\n> 인용 `code`\n<img alt=\"그림\" src=\"https://x.dev/a.png\">"
        #expect(GitHubMarkdown.plainText(raw) == "제목\n\n완료 링크\n인용 code\n그림")
    }
}
