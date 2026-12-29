import Foundation
import Observation

/// 주간 보고 화면 상태. 문서에 쓰는 일은 `publish()` 뿐이고, 화면에서 확인을 받은 뒤에만 부른다.
@MainActor @Observable
public final class WeeklyModel {
    public struct Sync: Equatable, Sendable {
        public let at: Date
        /// 찾은 이번 주 문서.
        public let doc: ThisWeekDoc?
        public var failed = false
    }

    public enum Content: Equatable, Sendable {
        case idle
        /// 이번 주 메일 · 문서가 아직 없다.
        case notFound
        case failed(String)
        case found(Found)
    }

    /// 이번 주 문서의 내 행과 편집 중인 글. 글 한 줄이 표 칸의 한 문단이다.
    public struct Found: Equatable, Sendable {
        public enum Note: Hashable, Sendable {
            case problem(String)
            /// 요약하지 못해 제목으로 채웠다.
            case fallback(String)
        }

        public enum Message: Equatable, Sendable { case done(String), failed(String) }

        public let thisWeek: ThisWeekDoc
        public internal(set) var row: WeeklyRow
        public internal(set) var resultText: String
        public internal(set) var planText: String
        public internal(set) var resultIsDraft: Bool
        public internal(set) var planIsDraft: Bool
        public internal(set) var resultNote: Note?
        public internal(set) var planNote: Note?
        /// 고친 뒤 아직 반영하지 않았다.
        var edited = false
        var eTag: String?
        public internal(set) var isDrafting = false
        public internal(set) var isSaving = false
        public internal(set) var message: Message?

        public var notes: [Note] { [resultNote, planNote].compactMap(\.self) }
    }

    public enum RowStatus: String, Codable, Sendable { case done = "Done", empty = "Empty" }

    /// 지난 주차 보기.
    public struct Past: Equatable, Sendable {
        public enum State: Equatable, Sendable {
            case loading
            case failed(String)
            case loaded(WeeklyRow)
        }
        public let doc: WeekDoc
        public internal(set) var state: State
    }

    public enum Badge: Sendable { case waiting, done, draft, empty }

    /// 주차 목록 한 줄.
    public struct Week: Identifiable, Sendable {
        public let number: Int
        public let monday: Day
        /// 이번 주 문서를 아직 못 찾았으면 nil.
        public let doc: WeekDoc?
        public let isThisWeek: Bool
        public let isSelected: Bool
        /// 아직 모르면 nil.
        public let badge: Badge?
        public var id: String { doc?.id ?? "this-week" }
    }

    static let listSize = 6

    public private(set) var reportName: String?
    public private(set) var isEditingName = false
    public private(set) var isSyncing = false
    public private(set) var lastSync: Sync?
    public private(set) var content = Content.idle
    public private(set) var past: Past?
    private var docs: [WeekDoc] = []
    private var statuses: [String: RowStatus] = [:]
    private var pastRows: [String: WeeklyRow] = [:]
    private var currentWeek = Day.today.isoWeek

    /// GitHub 를 연결하지 않았으면 nil.
    @ObservationIgnored public var drafts: (any DraftBuilding)?

    @ObservationIgnored private let auth: MicrosoftAuth
    @ObservationIgnored private let documents: any WeeklyDocuments
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let file: WeeklyCacheFile
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var pastTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    public init(auth: MicrosoftAuth, documents: any WeeklyDocuments, settings: AppSettings, file: WeeklyCacheFile) {
        self.auth = auth
        self.documents = documents
        self.settings = settings
        self.file = file
        reportName = settings.reportName
        restore()
    }

    // MARK: - 화면에 보일 것

    public var found: Found? { if case .found(let found) = content { found } else { nil } }

    /// 연결 중이어도 보관한 결과가 있으면 먼저 보여 준다.
    public var showsStoredResult: Bool { auth.state == .connecting && lastSync != nil && reportName != nil }

    public var canSync: Bool { auth.isConnected && reportName != nil && found?.isSaving != true }
    public var canDraft: Bool { auth.isConnected && found.map { $0.row.found && !$0.isDrafting && !$0.isSaving } == true }
    public var canPublish: Bool { canDraft }

    /// 문서를 찾았거나 메일이 없을 때만 나온다. 이번 주는 문서가 없어도 맨 앞에 넣는다.
    public var weeks: [Week] {
        let thisDoc: WeekDoc?
        switch content {
        case .found(let found): thisDoc = found.thisWeek.doc
        case .notFound: thisDoc = nil
        case .idle, .failed: return []
        }
        let today = Day.today
        let current = Week(number: thisDoc?.week ?? currentWeek, monday: thisDoc?.monday(near: today) ?? today.monday, doc: thisDoc,
                           isThisWeek: true, isSelected: past == nil, badge: thisWeekBadge)
        let others = docs.filter { $0.week != current.number && $0.id != thisDoc?.id }.map { doc in
            Week(number: doc.week, monday: doc.monday(near: today), doc: doc, isThisWeek: false, isSelected: past?.doc.id == doc.id,
                 badge: statuses[doc.id].map { $0 == .done ? .done : .empty })
        }
        return Array(([current] + others).prefix(Self.listSize))
    }

    private var thisWeekBadge: Badge? {
        guard let found else { return .waiting }
        guard found.row.found else { return nil }
        if found.resultIsDraft { return .draft }
        return found.row.results.isEmpty ? .empty : .done
    }

    // MARK: - 이름

    public func startEditingName() { isEditingName = true }
    public func cancelEditingName() { if reportName != nil { isEditingName = false } }

    /// 이름이 바뀌면 이전 이름으로 읽은 결과를 버린다.
    public func saveName(_ name: String) {
        guard let name = name.nonBlank else { return }
        isEditingName = false
        guard name != reportName else { return }
        settings.reportName = name
        reset()
        reportName = name
    }

    /// 로그아웃 · 이름 바꾸기.
    public func reset() {
        syncTask?.cancel()
        pastTask?.cancel()
        (isSyncing, lastSync, content, past, docs, statuses, pastRows) = (false, nil, .idle, nil, [], [:], [:])
        store()
    }

    // MARK: - 동기화

    /// 동기화 중 · 반영 중 · 미연결 · 이름 없음이면 건너뛴다.
    public func syncIfIdle() {
        guard canSync, !isSyncing, let name = reportName else { return }
        pastTask?.cancel()
        past = nil
        currentWeek = Day.today.isoWeek
        isSyncing = true
        syncTask?.cancel()
        syncTask = Task { [weak self] in await self?.sync(name) }
    }

    public func waitForSync() async {
        while isSyncing { try? await Task.sleep(for: .milliseconds(100)) }
    }

    private func sync(_ name: String) async {
        do {
            let thisWeek = try await documents.thisWeek(.today)
            let docs = Array(((try? await documents.docs()) ?? []).prefix(Self.listSize))
            let next: Content = if let thisWeek { .found(try await load(thisWeek, name)) } else { .notFound }
            try Task.checkCancellation()
            if case .found(let fresh) = next { content = .found(Self.keepingEdits(of: found, in: fresh)) } else { content = next }
            self.docs = docs
            let ids = Set(docs.map(\.id))
            statuses = statuses.filter { ids.contains($0.key) }
            pastRows = pastRows.filter { ids.contains($0.key) }
            lastSync = Sync(at: .now, doc: thisWeek)
            isSyncing = false
            store()
            await checkPastWeeks(except: thisWeek?.doc.id, name)
        } catch {
            guard !Task.isCancelled else { return }
            isSyncing = false
            lastSync = Sync(at: .now, doc: lastSync?.doc, failed: true)
            // 보이던 내 행은 그대로 두고 실패만 알린다.
            if found != nil {
                update { $0.message = .failed("동기화하지 못했어요: \(error.localizedDescription)") }
            } else {
                content = .failed(error.localizedDescription)
            }
            scheduleStore()
        }
    }

    /// 내 행을 읽고, 빈 칸은 GitHub 초안으로 채운다.
    private func load(_ thisWeek: ThisWeekDoc, _ name: String) async throws -> Found {
        let row = try await documents.row(thisWeek.doc, name: name)
        var found = Found(thisWeek: thisWeek, row: row, resultText: row.results.joined(separator: "\n"), planText: row.plans.joined(separator: "\n"),
                          resultIsDraft: false, planIsDraft: false, eTag: row.eTag.nonBlank)
        guard row.found else { return found }
        let drafts = drafts
        async let result = row.results.isEmpty ? Self.draft(.result, row, drafts, refresh: false) : nil
        async let plan = row.plans.isEmpty ? Self.draft(.plan, row, drafts, refresh: false) : nil
        // 칸이 비어 있던 채로 두는 것은 오류가 아니라서, 재료가 없다는 안내는 '다시 생성' 때만 한다.
        await Self.fill(&found, result: result, plan: plan, notesEmpty: false)
        return found
    }

    private func checkPastWeeks(except current: String?, _ name: String) async {
        for doc in docs where doc.id != current {
            guard let row = try? await documents.row(doc, name: name), !Task.isCancelled else { continue }
            remember(row)
        }
        if !Task.isCancelled { scheduleStore() }
    }

    private func remember(_ row: WeeklyRow) {
        pastRows[row.doc.id] = row
        if row.found { statuses[row.doc.id] = row.results.isEmpty ? .empty : .done }
    }

    // MARK: - 지난 주차

    public func select(_ week: Week) {
        guard !week.isThisWeek, let doc = week.doc else { return showThisWeek() }
        pastTask?.cancel()
        if let row = pastRows[doc.id] {
            past = Past(doc: doc, state: .loaded(row))
        } else {
            loadPast(doc)
        }
    }

    public func retryPast() { if let past { loadPast(past.doc) } }

    public func showThisWeek() {
        pastTask?.cancel()
        past = nil
    }

    private func loadPast(_ doc: WeekDoc) {
        guard let name = reportName else { return }
        past = Past(doc: doc, state: .loading)
        pastTask = Task { [documents, weak self] in
            let state: Past.State
            do { state = .loaded(try await documents.row(doc, name: name)) } catch { state = .failed(error.localizedDescription) }
            guard !Task.isCancelled, let self else { return }
            if case .loaded(let row) = state { remember(row) }
            past = Past(doc: doc, state: state)
            scheduleStore()
        }
    }

    // MARK: - 편집 · 초안 · 반영

    public func editResult(_ text: String) {
        guard text != found?.resultText else { return }
        update { ($0.resultText, $0.edited, $0.message) = (text, true, nil) }
        scheduleStore()
    }

    public func editPlan(_ text: String) {
        guard text != found?.planText else { return }
        update { ($0.planText, $0.edited, $0.message) = (text, true, nil) }
        scheduleStore()
    }

    /// 두 칸을 새 초안으로 덮어쓴다. 한쪽이 실패하면 그 칸은 그대로 둔다.
    public func regenerateDraft() {
        guard canDraft, let row = found?.row else { return }
        update { ($0.isDrafting, $0.resultNote, $0.planNote, $0.message) = (true, nil, nil, nil) }
        Task { [drafts] in
            async let result = Self.draft(.result, row, drafts, refresh: true)
            async let plan = Self.draft(.plan, row, drafts, refresh: true)
            let made = await (result, plan)
            update { found in
                found.isDrafting = false
                // 그 사이 다른 주 문서로 바뀌었으면 채우지 않는다.
                guard found.row.doc.id == row.doc.id else { return }
                Self.fill(&found, result: made.0, plan: made.1, notesEmpty: true)
                found.edited = found.edited || found.resultIsDraft || found.planIsDraft
            }
            scheduleStore()
        }
    }

    /// 공용 문서의 내 두 칸만 바꾼다. 화면에서 확인을 받은 뒤에만 부른다.
    public func publish() {
        guard canPublish, let found, let name = reportName else { return }
        // 동기화가 끝나며 화면을 덮지 않게 멈춘다.
        if isSyncing {
            syncTask?.cancel()
            isSyncing = false
        }
        update { ($0.isSaving, $0.message) = (true, nil) }
        Task { [documents] in
            let results = found.resultText.cellLines, plans = found.planText.cellLines
            do {
                let eTag = try await documents.write(found.thisWeek.doc, name: name, results: results, plans: plans, eTag: found.eTag)
                update {
                    ($0.isSaving, $0.row.results, $0.row.plans, $0.eTag) = (false, results, plans, eTag?.nonBlank)
                    ($0.resultIsDraft, $0.planIsDraft, $0.resultNote, $0.planNote, $0.edited) = (false, false, nil, nil, false)
                    $0.message = .done("반영 완료 · \(MeowTime.syncLabel(.now))")
                }
            } catch {
                #if os(macOS)
                let again = "다시 동기화해 주세요"
                #else
                let again = "아래로 당겨 새로고침해 주세요"
                #endif
                let text = switch error {
                case is DocumentChanged: "그사이 문서가 바뀌었어요. \(again)"
                case is DocumentLocked: "다른 사람이 편집 중이라 지금은 저장할 수 없어요"
                default: "반영하지 못했어요: \(error.localizedDescription)"
                }
                update { ($0.isSaving, $0.message) = (false, .failed(text)) }
            }
            store()
        }
    }

    private func update(_ change: (inout Found) -> Void) {
        guard var found else { return }
        change(&found)
        content = .found(found)
    }

    private nonisolated static func draft(_ kind: DraftKind, _ row: WeeklyRow, _ drafts: (any DraftBuilding)?,
                                          refresh: Bool) async -> Result<WeeklyDraft, any Error> {
        guard let drafts else { return .failure(MeowError("GitHub 계정이 연결되지 않았어요")) }
        // 머리글에서 기간을 못 읽으면 그 주차의 월~금으로 본다.
        let monday = row.doc.monday(near: .today)
        let resultPeriod = row.header.result.period ?? DateRange(monday, monday.adding(4))
        do {
            switch kind {
            case .result:
                let items = try await drafts.mergedPRs(resultPeriod)
                return .success(await drafts.draft(kind, period: resultPeriod, items: items, refresh: refresh))
            case .plan:
                let items = try await drafts.planItems()
                return .success(await drafts.draft(kind, period: row.header.plan.period ?? resultPeriod, items: items, refresh: refresh))
            }
        } catch { return .failure(error) }
    }

    private nonisolated static func fill(_ found: inout Found, result: Result<WeeklyDraft, any Error>?, plan: Result<WeeklyDraft, any Error>?,
                                         notesEmpty: Bool) {
        func apply(_ draft: Result<WeeklyDraft, any Error>?, _ text: WritableKeyPath<Found, String>, _ isDraft: WritableKeyPath<Found, Bool>,
                   _ note: WritableKeyPath<Found, Found.Note?>, empty: String, failure: String, fallback: String) {
            switch draft {
            case nil: break
            case .failure(let error): found[keyPath: note] = .problem("\(failure): \(error.localizedDescription)")
            case .success(let draft) where draft.lines.isEmpty: found[keyPath: note] = notesEmpty ? .problem(empty) : nil
            case .success(let draft):
                found[keyPath: text] = draft.lines.joined(separator: "\n")
                found[keyPath: isDraft] = true
                found[keyPath: note] = draft.isSummarized ? nil : .fallback(fallback)
            }
        }
        apply(result, \.resultText, \.resultIsDraft, \.resultNote, empty: "실적 기간에 머지한 PR 이 없어요",
              failure: "PR 초안을 만들지 못했어요", fallback: "요약을 만들지 못해 PR 제목으로 채웠어요")
        apply(plan, \.planText, \.planIsDraft, \.planNote, empty: "나에게 할당된 열린 이슈 · PR 이 없어요",
              failure: "계획 초안을 만들지 못했어요", fallback: "계획 요약을 만들지 못해 이슈 제목으로 채웠어요")
    }

    /// 반영하지 않은 편집을 새로 읽은 결과로 옮긴다. 같은 문서이고 내 칸이 그대로일 때만 (다른 사람 행만 바뀐 것은 괜찮다).
    nonisolated static func keepingEdits(of previous: Found?, in fresh: Found) -> Found {
        guard let previous, previous.thisWeek.doc.id == fresh.thisWeek.doc.id else { return fresh }
        var merged = fresh
        merged.isDrafting = previous.isDrafting
        let sameVersion = previous.eTag != nil && previous.eTag == fresh.eTag
        let sameCells = previous.row.found == fresh.row.found && previous.row.results == fresh.row.results && previous.row.plans == fresh.row.plans
        guard previous.edited, sameVersion || sameCells else { return merged }
        (merged.resultText, merged.planText, merged.edited) = (previous.resultText, previous.planText, true)
        (merged.resultIsDraft, merged.planIsDraft) = (previous.resultIsDraft, previous.planIsDraft)
        (merged.resultNote, merged.planNote) = (previous.resultNote, previous.planNote)
        return merged
    }

    // MARK: - 보관

    /// 타자를 칠 때마다 쓰지 않게 1초 모은다.
    private func scheduleStore() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.store() }
        }
    }

    /// 앱을 끄기 직전에도 부른다.
    public func store() {
        saveTask?.cancel()
        file.save(cache.flatMap { try? JSONEncoder().encode($0) })
    }

    var cache: WeeklyCache? {
        guard let reportName, let lastSync else { return nil }
        return WeeklyCache(
            reportName: reportName, lastSyncAt: MeowTime.iso(lastSync.at), lastSyncFailed: lastSync.failed, lastSyncDoc: lastSync.doc,
            currentWeek: currentWeek, weeks: docs, notFound: content == .notFound,
            found: found.map {
                .init(thisWeek: $0.thisWeek, row: $0.row, resultText: $0.resultText, planText: $0.planText, resultIsDraft: $0.resultIsDraft,
                      planIsDraft: $0.planIsDraft, edited: $0.edited, eTag: $0.eTag)
            },
            weekStatus: statuses, pastRows: pastRows)
    }

    private func restore() {
        guard let cache = WeeklyCache.decode(file.load()), cache.reportName == reportName, let at = MeowTime.parse(cache.lastSyncAt) else { return }
        lastSync = Sync(at: at, doc: cache.lastSyncDoc, failed: cache.lastSyncFailed ?? false)
        (docs, statuses, pastRows, currentWeek) = (cache.weeks, cache.weekStatus, cache.pastRows, cache.currentWeek)
        if let found = cache.found {
            content = .found(Found(
                thisWeek: found.thisWeek, row: found.row, resultText: found.resultText, planText: found.planText,
                resultIsDraft: found.resultIsDraft, planIsDraft: found.planIsDraft ?? false, edited: found.edited ?? false, eTag: found.eTag))
        } else if cache.notFound == true {
            content = .notFound
        }
    }
}
