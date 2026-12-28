import Foundation
import Testing
@testable import MeowCore

private let documentXML = """
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" xmlns:wps="urn:x-wps"><w:body>
<w:p><w:r><w:t xml:space="preserve">  </w:t></w:r></w:p>
<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:t>2026 주간 업무 &amp; 계획 (Week 53-1)</w:t></w:r></w:p>
<w:tbl><w:tblPr/>
<w:tr><w:tc><w:tcPr><w:tcW w:w="1000"/></w:tcPr><w:p><w:r><w:t>이름</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>실적(Week 53, 12.28~1.1)</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>계획(Week 1, 1.4~1.8)</w:t></w:r></w:p></w:tc></w:tr>
<w:tr><w:tc><w:tcPr><w:tcW w:w='1000'/></w:tcPr><w:p><w:r><w:t>양 현진</w:t></w:r></w:p></w:tc>
<w:tc><w:tcPr><w:vAlign w:val="top"/></w:tcPr><w:p><w:pPr><w:ind w:left="200"/><w:rPr><w:ins w:id="1" w:author="a"/><w:sz w:val="18"/></w:rPr></w:pPr><w:r><w:rPr><w:b/><w:rPrChange w:id="2" w:author="b"><w:rPr/></w:rPrChange></w:rPr><w:t>예전</w:t><w:tab/><w:t>실적</w:t></w:r><w:del w:id="3"><w:r><w:delText>지운 글</w:delText></w:r></w:del></w:p><w:p><w:r><w:t>둘째</w:t><w:br/><w:t>줄</w:t></w:r></w:p></w:tc>
<w:tc><w:p><w:pPr><w:rPr><w:i/></w:rPr></w:pPr></w:p><w:tbl><w:tr><w:tc><w:p><w:r><w:t>중첩</w:t></w:r></w:p></w:tc></w:tr></w:tbl><w:p><mc:AlternateContent><mc:Choice Requires="wps"><w:r><w:t>선택</w:t></w:r></mc:Choice><mc:Fallback><w:r><w:t>대체</w:t></w:r></mc:Fallback></mc:AlternateContent><w:r><w:t>&lt;끝&gt; &#xAC00;&#44032;</w:t></w:r></w:p></w:tc></w:tr>
<w:tr><w:tc><w:p><w:r><w:t>김다혜</w:t></w:r></w:p></w:tc><w:tc/><w:tc><w:p><w:r><w:t>•</w:t></w:r></w:p></w:tc></w:tr>
</w:tbl><w:sectPr/></w:body></w:document>
"""

@Suite struct DocxTableTests {
    private let xml = Array(documentXML.utf8)

    private func replaced(_ row: Int, _ cells: [Int: [String]]) throws -> String {
        String(decoding: try DocxTable.replacing(xml: xml, row: row, cells: cells), as: UTF8.self)
    }

    @Test func reads() throws {
        let table = try DocxTable(xml: xml)
        #expect(table.title == "2026 주간 업무 & 계획 (Week 53-1)")
        #expect(table.rows.count == 3)
        #expect(table.rows[1][1] == ["예전\t실적", "둘째\n줄"])
        #expect(table.rows[1][2] == ["", "중첩", "선택<끝> 가가"])
        #expect(table.rows[2][1] == [])
    }

    @Test func replacesOnlyThatCell() throws {
        let out = try replaced(1, [1: ["새 실적"]])
        #expect(out.contains(#"<w:tcPr><w:vAlign w:val="top"/></w:tcPr>"#))
        // 문단 서식은 그대로, 글자 서식은 변경 추적 표시만 뺀다.
        #expect(out.contains(#"<w:p><w:pPr><w:ind w:left="200"/><w:rPr><w:ins w:id="1" w:author="a"/><w:sz w:val="18"/></w:rPr></w:pPr>"#
            + #"<w:r><w:rPr><w:b/></w:rPr><w:t xml:space="preserve">새 실적</w:t></w:r></w:p></w:tc>"#))
        // 칸 밖은 바이트까지 같다.
        let start = documentXML.range(of: "<w:tc><w:tcPr><w:vAlign")!.lowerBound
        let end = documentXML.range(of: "<w:tc><w:p><w:pPr><w:rPr><w:i/>")!.lowerBound
        #expect(out.hasPrefix(documentXML[..<start]) && out.hasSuffix(documentXML[end...]))
    }

    @Test func keepsOtherCellsAndEscapes() throws {
        let before = try DocxTable(xml: xml)
        let lines = ["PR #1 머지 & 배포", "", "<태그> \"확인\"", "이모지 😆"]
        let out = try DocxTable.replacing(xml: xml, row: 1, cells: [1: lines, 2: ["다음 주 계획"]])
        let after = try DocxTable(xml: out)
        #expect(after.rows[1][1] == lines && after.rows[1][2] == ["다음 주 계획"])
        #expect(after.rows[0] == before.rows[0] && after.rows[1][0] == before.rows[1][0] && after.rows[2] == before.rows[2])
        #expect(XMLParser(data: Data(out)).parse())
    }

    @Test func fillsSelfClosingCellAndEmptyText() throws {
        let filled = try DocxTable(xml: DocxTable.replacing(xml: xml, row: 2, cells: [1: ["채움"]]))
        #expect(filled.rows[2][1] == ["채움"])
        let emptied = try DocxTable(xml: DocxTable.replacing(xml: xml, row: 1, cells: [1: []]))
        #expect(emptied.rows[1][1] == [""])
    }

    @Test(arguments: ["", "<a>", "<a></b>", "<!DOCTYPE a><a/>", "<a>&unknown;</a>", "<a b></a>"])
    func rejectsBrokenXML(text: String) { #expect(throws: MeowError.self) { try DocxTable(xml: Array(text.utf8)) } }
}

@Suite struct WeeklyLayoutTests {
    private func layout(_ labels: [String], title: String? = nil, doc: String = "Week40-41.docx") throws -> WeeklyLayout {
        let cells = labels.map { "<w:tc><w:p><w:r><w:t>\($0)</w:t></w:r></w:p></w:tc>" }.joined()
        let paragraph = title.map { "<w:p><w:r><w:t>\($0)</w:t></w:r></w:p>" } ?? ""
        let xml = #"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>\#(paragraph)<w:tbl><w:tr>\#(cells)</w:tr></w:tbl></w:body></w:document>"#
        return try WeeklyLayout(DocxTable(xml: Array(xml.utf8)), docName: doc, today: Day(2026, 9, 28)!)
    }

    @Test func readsPeriods() throws {
        let header = try layout(["구분", "이름", "실적(Week 40, 9.28~10.2)", "계획(Week 41, 10.5~9)"]).header
        #expect(header.result.period == DateRange(Day(2026, 9, 28)!, Day(2026, 10, 2)!))
        #expect(header.plan.period == DateRange(Day(2026, 10, 5)!, Day(2026, 10, 9)!))
        #expect(header.result.week == 40 && header.result.periodText == "9.28~10.2")
    }

    @Test func crossesYear() throws {
        let over = try layout(["이름", "실적(12.28~1.1)", "계획(1.4~1.8)"], title: "2026 주간").header
        #expect(over.result.period == DateRange(Day(2026, 12, 28)!, Day(2027, 1, 1)!))
        #expect(over.plan.period == DateRange(Day(2027, 1, 4)!, Day(2027, 1, 8)!))
    }

    @Test func missingColumn() { #expect(throws: MeowError("표 머리글에서 '계획' 열을 찾지 못했어요")) { try layout(["이름", "실적"]) } }

    @Test func findsRowIgnoringSpaces() throws {
        let table = try DocxTable(xml: Array(documentXML.utf8))
        let layout = try WeeklyLayout(table, docName: "", today: .today)
        #expect(layout.row(of: "양현진", in: table) == 1)
        #expect(layout.row(of: "없는 사람", in: table) == nil)
    }

    @Test func cleansTemplateBullets() {
        #expect(WeeklyLayout.clean(["•", " - ", ""]) == [])
        #expect(WeeklyLayout.clean(["• meow  ", "", "- a", ""]) == ["• meow", "", "- a"])
        #expect("• a  \r\n\n- b\n".cellLines == ["• a", "- b"])
    }

    @Test func findsSharePointLinks() {
        let html = #"<a href="https://corp.sharepoint.com/:w:/g/abc?e=1&amp;x=2">문서</a> <a href='https://nam.safelinks.protection.outlook.com/?url=https%3A%2F%2Fcorp.sharepoint.com%2F%3Af%3A%2Fg%2Ffolder&amp;data=1'>"#
        #expect(SharePointLinks.links(in: html, kind: "w") == ["https://corp.sharepoint.com/:w:/g/abc?e=1&x=2"])
        #expect(SharePointLinks.links(in: html, kind: "f") == ["https://corp.sharepoint.com/:f:/g/folder"])
    }
}

#if os(macOS)
/// 시스템 zip · unzip 과 서로 읽히는지 본다.
@Suite struct ZipArchiveTests {
    private func docx() async throws -> (URL, Data) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "meow-zip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appending(path: "word"), withIntermediateDirectories: true)
        try Data(documentXML.utf8).write(to: folder.appending(path: "word/document.xml"))
        try Data("<w:styles/>".utf8).write(to: folder.appending(path: "word/styles.xml"))
        let file = folder.appending(path: "a.docx")
        let result = try await Subprocess.run("/usr/bin/zip", ["-q", "-X", "a.docx", "word/document.xml", "word/styles.xml"], directory: folder, timeout: .seconds(10))
        #expect(result.status == 0)
        return (folder, try Data(contentsOf: file))
    }

    @Test func updatesRealArchive() async throws {
        let (folder, original) = try await docx()
        defer { try? FileManager.default.removeItem(at: folder) }
        let updated = try WeeklyClient.updated(original, docName: "Week53-1.docx", name: "양현진", results: ["• meow", "- 요약"], plans: ["- 다음"])
        let file = folder.appending(path: "b.docx")
        try updated.write(to: file)
        #expect(try await Subprocess.run("/usr/bin/unzip", ["-t", file.path], timeout: .seconds(10)).status == 0)
        let styles = try await Subprocess.run("/usr/bin/unzip", ["-p", file.path, "word/styles.xml"], timeout: .seconds(10))
        #expect(styles.output == "<w:styles/>")
        let table = try DocxTable(docx: updated)
        #expect(table.rows[1][1] == ["• meow", "- 요약"] && table.rows[1][2] == ["- 다음"])
        #expect(table.rows[2] == (try DocxTable(docx: original)).rows[2])
    }

    @Test func refusesUnknownName() async throws {
        let (folder, original) = try await docx()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: MeowError("표에서 '아무개' 행을 찾지 못했어요")) {
            try WeeklyClient.updated(original, docName: "", name: "아무개", results: [], plans: [])
        }
    }

    @Test func rejectsDamage() async throws {
        let (folder, original) = try await docx()
        defer { try? FileManager.default.removeItem(at: folder) }
        var broken = original
        broken[70] ^= 0xFF
        #expect(throws: MeowError.self) { try DocxTable(docx: broken) }
        #expect(throws: MeowError.self) { try DocxTable(docx: original.prefix(100)) }
        #expect(throws: MeowError.self) { try DocxTable(docx: Data()) }
    }

    @Test func subprocessStopsOnTimeout() async {
        let start = ContinuousClock.now
        await #expect(throws: TimedOut.self) { try await Subprocess.run("/bin/sleep", ["30"], timeout: .milliseconds(100)) }
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func subprocessReadsLargeOutput() async throws {
        let result = try await Subprocess.run("/usr/bin/seq", ["1", "60000"], timeout: .seconds(20))
        #expect(result.status == 0 && result.output.hasSuffix("60000\n"))
        #expect(try await Subprocess.run("/bin/cat", [], input: Data("안녕".utf8), timeout: .seconds(10)).output == "안녕")
    }
}
#endif

@Suite struct WeeklyDraftTests {
    private func item(_ repo: String, _ n: Int, _ title: String, _ date: String, labels: [String] = [], milestone: String? = nil, pr: Bool = false) -> DraftItem {
        DraftItem(repo: repo, number: n, title: title, date: date, labels: labels, milestone: milestone, isPullRequest: pr)
    }

    @Test(arguments: [("[Feat] 로그인 추가 (#12)", "로그인 추가"), ("[#78] feat: 로그인 추가", "로그인 추가"), ("fix(ui)!: 색", "색"), ("(#3)", "(#3)")])
    func cleansTitle(title: String, expected: String) { #expect(item("r", 1, title, "").cleanTitle == expected) }

    @Test func parsesOnlyBullets() {
        #expect(DraftKind.parse("요약입니다:\n  •meow \n  -   세부  \n* 무시\n• web\n- 추가\n끝.") == ["• meow", "- 세부", "• web", "- 추가"])
        let long = "• a\n- a1\n- a2\n- a3\n- a4\n• b\n- b1\n- b2\n• c\n- c1"
        #expect(DraftKind.parse(long) == ["• a", "- a1", "- a2", "- a3", "- a4", "• b", "- b1"])
    }

    @Test(arguments: [nil, "  ", "• meow\n설명만", "- 레포 없음\n• meow\n- 세부"]) func rejectsBadSummary(raw: String?) { #expect(DraftKind.parse(raw) == nil) }

    @Test func fallbacksKeepRecentFive() {
        let prs = [item("a", 1, "One", "05T01"), item("b", 2, "Two", "05T02"), item("a", 3, "Three", "06"), item("c", 4, "Four", "07"),
                   item("b", 5, "Five", "08"), item("a", 6, "fix: Six (#6)", "09T01"), item("c", 7, "Seven", "09T02")]
        #expect(DraftKind.result.fallback(prs.shuffled()) == ["• a", "- Three", "- Six", "• c", "- Four", "- Seven", "• b", "- Five"])
        #expect(DraftKind.plan.fallback(prs.shuffled()) == ["• c", "- Seven", "- Four", "• a", "- Six", "- Three", "• b", "- Five"])
        #expect(DraftKind.plan.fallback([]).isEmpty)
    }

    @Test func planPrompt() {
        let prompt = DraftKind.plan.prompt([
            item("meow", 1, "[#1] feat: 계획 초안", "07", labels: ["💻 Feat"], milestone: "v1.2.0"), item("web", 2, "[Fix] 로그인 오류 (#2)", "08T01", labels: ["🐞 Fix"]),
            item("meow", 3, "드로워 정리", "08T02", pr: true),
        ])
        #expect(prompt.contains("• meow\n- 드로워 정리 (진행 중 PR)\n- 계획 초안 [💻 Feat] (마일스톤: v1.2.0)\n• web\n- 로그인 오류 [🐞 Fix]"))
        let many = DraftKind.plan.prompt((1...40).map { item("r", $0, "T\($0)", String(format: "%03d", $0)) })
        #expect(many.normalizedLines.count { $0.hasPrefix("- T") } == 30)
    }

    @Test func reusesSummaryUntilRefreshed() async {
        let calls = Counter()
        let builder = DraftBuilder(github: GitHubClient(token: "t", transport: StubTransport { _ in HTTPResult(status: 500, data: Data()) }), org: "o") { _ in
            "• a\n- 요약 \(await calls.next())"
        }
        let period = DateRange(Day(2026, 12, 21)!, Day(2026, 12, 25)!), items = [item("a", 1, "One", "1")]
        for _ in 0..<2 { #expect(await builder.draft(.result, period: period, items: items, refresh: false).lines == ["• a", "- 요약 1"]) }
        #expect(await builder.draft(.result, period: period, items: items, refresh: true).lines == ["• a", "- 요약 2"])
        #expect(await builder.draft(.plan, period: period, items: items, refresh: false).lines == ["• a", "- 요약 3"])
    }

    @Test func searchesInKoreanTime() async throws {
        let builder = DraftBuilder(github: GitHubClient(token: "t", transport: StubTransport { request in
            #expect(String(decoding: request.httpBody!, as: UTF8.self).contains("merged:2026-12-21T00:00:00+09:00..2026-12-25T23:59:59+09:00"))
            return HTTPResult(status: 200, data: Data(#"{"data":{"search":{"pageInfo":{"hasNextPage":false},"nodes":[{"number":1,"title":"a","mergedAt":"m","repository":{"name":"r"}},{}]}}}"#.utf8))
        }), org: "o") { _ in nil }
        #expect(try await builder.mergedPRs(DateRange(Day(2026, 12, 21)!, Day(2026, 12, 25)!)).map(\.repo) == ["r"])
    }
}

// MARK: - 화면 상태

private struct Signed: MicrosoftLoginPresenter {
    func authorize(_ makeURL: @escaping @Sendable (String) -> URL) async throws -> LoginRedirect { throw CancellationError() }
}

private struct Token: RefreshTokenStore {
    func load() async -> StoredRefreshToken? { StoredRefreshToken(account: "me", refreshToken: "r") }
    func save(_ token: StoredRefreshToken) async throws {}
    func clear() async {}
}

private final class Documents: WeeklyDocuments, @unchecked Sendable {
    var list: [WeekDoc] = []
    var this: WeekDoc?
    var rows: [String: WeeklyRow] = [:]
    var error: (any Error)?
    private(set) var written: [(results: [String], plans: [String], eTag: String?)] = []

    func docs() async throws -> [WeekDoc] { list }
    func thisWeek(_ today: Day) async throws -> ThisWeekDoc? {
        if let error { throw error }
        return this.map { ThisWeekDoc(doc: $0, source: .folder) }
    }
    func row(_ doc: WeekDoc, name: String) async throws -> WeeklyRow {
        guard let row = rows[doc.id] else { throw MeowError("못 읽음") }
        return row
    }
    func write(_ doc: WeekDoc, name: String, results: [String], plans: [String], eTag: String?) async throws -> String? {
        if let error { throw error }
        written.append((results, plans, eTag))
        return "v2"
    }
}

private struct Drafts: DraftBuilding {
    var items = [DraftItem(repo: "meow", number: 1, title: "제목", date: "1")]
    func mergedPRs(_ period: DateRange) async throws -> [DraftItem] { items }
    func planItems() async throws -> [DraftItem] { items }
    func draft(_ kind: DraftKind, period: DateRange, items: [DraftItem], refresh: Bool) async -> WeeklyDraft {
        WeeklyDraft(lines: items.isEmpty ? [] : ["• \(kind.rawValue)"], isSummarized: refresh)
    }
}

private final class Storage: @unchecked Sendable {
    var data: Data?
    var file: WeeklyCacheFile { WeeklyCacheFile(load: { self.data }, save: { self.data = $0 }) }
}

@MainActor @Suite struct WeeklyModelTests {
    private let documents = Documents()
    private let storage = Storage()
    private let settings = AppSettings(defaults: freshDefaults(), secrets: MemorySecrets(), legacy: nil)

    private func doc(_ week: Int) -> WeekDoc {
        WeekDoc(week: week, nextWeek: week + 1, driveId: "d", itemId: "w\(week)", name: "Week\(week).docx", createdAt: nil, modifiedAt: nil, webUrl: nil)
    }

    private func row(_ doc: WeekDoc, results: [String] = [], plans: [String] = ["• 계획"], eTag: String = "v1", found: Bool = true) -> WeeklyRow {
        let column = WeeklyColumn(label: "실적", period: nil)
        return WeeklyRow(doc: doc, header: WeeklyHeader(title: nil, result: column, plan: column), myName: "양현진", found: found,
                         results: found ? results : [], plans: found ? plans : [], eTag: eTag)
    }

    private func model(name: String? = "양현진", drafts: Drafts = Drafts()) async -> WeeklyModel {
        if let name { settings.reportName = name }
        let auth = MicrosoftAuth(store: Token(), presenter: Signed(), transport: StubTransport { _ in
            HTTPResult(status: 200, data: Data(#"{"access_token":"a","userPrincipalName":"me"}"#.utf8))
        })
        await auth.restore()
        let model = WeeklyModel(auth: auth, documents: documents, settings: settings, file: storage.file)
        model.drafts = drafts
        return model
    }

    private func sync(_ model: WeeklyModel) async {
        model.syncIfIdle()
        await model.waitForSync()
    }

    private func until(_ condition: () -> Bool) async { while !condition() { await Task.yield() } }

    private var week: Int { Day.today.isoWeek }

    @Test func fillsEmptyCellWithDraft() async {
        documents.this = doc(week)
        documents.rows["w\(week)"] = row(doc(week))
        let model = await model()
        await sync(model)
        #expect(model.found?.resultText == "• result" && model.found?.resultIsDraft == true)
        #expect(model.found?.planText == "• 계획" && model.found?.planIsDraft == false)
        #expect(model.found?.notes == [.fallback("요약을 만들지 못해 PR 제목으로 채웠어요")])
        #expect(model.weeks.first?.badge == .draft)
    }

    @Test func waitsForMail() async {
        documents.list = [doc(week - 1)]
        let model = await model()
        await sync(model)
        #expect(model.content == .notFound)
        #expect(model.weeks.map(\.badge) == [.waiting, nil] && model.weeks[0].doc == nil)
    }

    @Test func missingRowDisablesPublishing() async {
        documents.this = doc(week)
        documents.rows["w\(week)"] = row(doc(week), found: false)
        let model = await model()
        await sync(model)
        #expect(!model.canPublish && model.weeks.first?.badge == nil && model.found?.resultText == "")
        model.publish()
        #expect(documents.written.isEmpty)
    }

    @Test func editsSurviveSyncAndRestart() async {
        documents.this = doc(week)
        documents.rows["w\(week)"] = row(doc(week))
        let first = await model()
        await sync(first)
        first.editResult("• 고침")
        // 다른 사람 행만 바뀌었다.
        documents.rows["w\(week)"] = row(doc(week), eTag: "v9")
        await sync(first)
        #expect(first.found?.resultText == "• 고침" && first.found?.eTag == "v9")
        let second = await model()
        #expect(second.found?.resultText == "• 고침" && second.lastSync != nil)
        // 내 칸이 바뀌었으면 새 내용이 이긴다.
        documents.rows["w\(week)"] = row(doc(week), results: ["• 다른 곳"], eTag: "v10")
        await sync(second)
        #expect(second.found?.resultText == "• 다른 곳" && second.weeks.first?.badge == .done)
    }

    @Test func publishes() async {
        documents.this = doc(week)
        documents.rows["w\(week)"] = row(doc(week))
        let model = await model()
        await sync(model)
        model.editResult("• 고침  \n\n- 하나\n")
        model.publish()
        #expect(model.found?.isSaving == true && !model.canPublish && !model.canSync)
        await until { model.found?.isSaving == false }
        #expect(documents.written.count == 1)
        #expect(documents.written[0].results == ["• 고침", "- 하나"] && documents.written[0].plans == ["• 계획"] && documents.written[0].eTag == "v1")
        guard case .done = model.found?.message else { Issue.record("반영 완료가 아니에요"); return }
        #expect(model.weeks.first?.badge == .done && model.found?.eTag == "v2")
        model.editPlan("• 새 계획")
        #expect(model.found?.message == nil)
    }

    @Test func conflictKeepsEdits() async {
        documents.this = doc(week)
        documents.rows["w\(week)"] = row(doc(week))
        let model = await model()
        await sync(model)
        model.editResult("• 고침")
        documents.error = DocumentChanged()
        model.publish()
        await until { model.found?.isSaving == false }
        #expect(model.found?.message == .failed("그사이 문서가 바뀌었어요. 다시 동기화해 주세요") && model.found?.resultText == "• 고침")
    }

    @Test func failureKeepsShownRow() async {
        documents.this = doc(week)
        documents.rows["w\(week)"] = row(doc(week))
        let model = await model()
        await sync(model)
        documents.error = MeowError("끊김")
        await sync(model)
        #expect(model.found?.message == .failed("동기화하지 못했어요: 끊김") && model.lastSync?.failed == true)
    }

    @Test func regeneratesBothCells() async {
        documents.this = doc(week)
        documents.rows["w\(week)"] = row(doc(week), results: ["• 이미 씀"])
        let model = await model()
        await sync(model)
        #expect(model.found?.resultText == "• 이미 씀")
        model.regenerateDraft()
        await until { model.found?.isDrafting == false }
        #expect(model.found?.resultText == "• result" && model.found?.planText == "• plan" && model.found?.notes == [])
    }

    @Test func explainsEmptyDraft() async {
        documents.this = doc(week)
        documents.rows["w\(week)"] = row(doc(week), results: ["• 이미 씀"])
        let model = await model(drafts: Drafts(items: []))
        await sync(model)
        model.regenerateDraft()
        await until { model.found?.isDrafting == false }
        #expect(model.found?.resultText == "• 이미 씀")
        #expect(model.found?.notes == [.problem("실적 기간에 머지한 PR 이 없어요"), .problem("나에게 할당된 열린 이슈 · PR 이 없어요")])
    }

    @Test func showsPastWeek() async {
        documents.this = doc(week)
        documents.list = [doc(week), doc(week - 1), doc(week - 2)]
        documents.rows = ["w\(week)": row(doc(week)), "w\(week - 1)": row(doc(week - 1), results: ["• 지난"])]
        let model = await model()
        await sync(model)
        await until { model.weeks[1].badge != nil }
        #expect(model.weeks.map(\.badge) == [.draft, .done, nil])
        model.select(model.weeks[1])
        #expect(model.past?.state == .loaded(documents.rows["w\(week - 1)"]!) && model.weeks[1].isSelected)
        model.select(model.weeks[2])
        await until { model.past?.state != .loading }
        #expect(model.past?.state == .failed("못 읽음"))
        model.select(model.weeks[0])
        #expect(model.past == nil)
    }

    @Test func renamingDropsResult() async {
        documents.this = doc(week)
        documents.rows["w\(week)"] = row(doc(week))
        let model = await model()
        await sync(model)
        model.startEditingName()
        model.saveName("양현진")
        #expect(model.found != nil && !model.isEditingName)
        model.saveName(" 다른 사람 ")
        #expect(model.content == .idle && model.reportName == "다른 사람" && storage.data == nil)
    }

    /// 1.9.0 이 남긴 파일에서 편집 중이던 글을 이어받는다.
    @Test func readsKotlinCache() async {
        let doc = #"{"week":41,"nextWeek":42,"driveId":"d","itemId":"i","name":"Week41-42.docx","createdAt":"2026-10-05T00:00:00Z","modifiedAt":null,"webUrl":"https://example.com"}"#
        let column = #"{"label":"실적(Week 41)","week":41,"periodText":"10.5~10.9","period":{"start":"2026-10-05","endInclusive":"2026-10-09"}}"#
        let this = #"{"doc":\#(doc),"source":"Mail","mailReceivedAt":"2026-10-05T01:00:00Z"}"#
        let row = #"{"doc":\#(doc),"header":{"title":null,"result":\#(column),"plan":\#(column)},"myName":"양현진","found":true,"results":[],"plans":["• 계획"],"eTag":"v1"}"#
        storage.data = Data(#"""
        {"version":1,"reportName":"양현진","lastSyncAt":"2026-10-07T02:30:00.123456Z","lastSyncFailed":false,"lastSyncDoc":\#(this),"currentWeek":41,"weeks":[\#(doc)],"notFound":false,
        "found":{"thisWeek":\#(this),"row":\#(row),"resultText":"• 내가 고침","planText":"• 계획","resultIsDraft":true,"eTag":"v1","draftLines":["• 초안"],"edited":true,"differsFromDoc":true,"planIsDraft":false,"planDraftLines":null},
        "weekStatus":{"i":"Done"},"pastRows":{"i":\#(row)}}
        """#.utf8)
        let model = await model()
        #expect(model.found?.resultText == "• 내가 고침" && model.found?.edited == true)
        #expect(model.lastSync?.doc?.source == .mail)
        // 이름이 다르면 쓰지 않는다.
        #expect(await self.model(name: "다른 사람").content == .idle)
    }
}

actor Counter {
    private(set) var value = 0
    func next() -> Int {
        value += 1
        return value
    }
}
