import Foundation

/// 주간회의 폴더 · 메일에서 주차 문서를 찾고, 표의 내 행을 읽고 쓴다.
public protocol WeeklyDocuments: Sendable {
    func docs() async throws -> [WeekDoc]
    func thisWeek(_ today: Day) async throws -> ThisWeekDoc?
    func row(_ doc: WeekDoc, name: String) async throws -> WeeklyRow
    /// 읽은 뒤(`eTag`) 바뀌지 않았을 때만 저장하고 새 버전을 돌려준다.
    func write(_ doc: WeekDoc, name: String, results: [String], plans: [String], eTag: String?) async throws -> String?
}

public actor WeeklyClient: WeeklyDocuments {
    struct Folder: Equatable, Sendable {
        let driveId, itemId: String

        init(driveId: String, itemId: String) { (self.driveId, self.itemId) = (driveId, itemId) }

        /// 1.9.0 파일과 같은 두 줄.
        init?(_ text: String?) {
            let lines = text?.normalizedLines.compactMap(\.nonBlank) ?? []
            guard lines.count >= 2 else { return nil }
            self.init(driveId: lines[0], itemId: lines[1])
        }

        var text: String { "\(driveId)\n\(itemId)" }
    }

    private static let fields = "$select=id,name,createdDateTime,lastModifiedDateTime,webUrl,file,folder,parentReference"
    private static let folderName = "주간회의 자료"

    private let graph: GraphClient
    private let saveFolder: @Sendable (String?) async -> Void
    private var folder: Folder?

    /// - Parameter folder: 지난번에 찾은 폴더. 옮겨졌으면 다시 찾아 `saveFolder` 로 알린다.
    public init(graph: GraphClient, folder: String?, saveFolder: @escaping @Sendable (String?) async -> Void) {
        self.graph = graph
        self.folder = Folder(folder)
        self.saveFolder = saveFolder
    }

    public func docs() async throws -> [WeekDoc] {
        let known = folder
        guard let target = try await findFolder() else { return [] }
        do {
            return try await children(target)
        } catch let error as GraphError where known != nil && (error.status == 404 || error.status == 403) {
            // 기억해 둔 폴더가 옮겨졌거나 권한이 바뀌었다. 한 번만 다시 찾는다.
            folder = nil
            await saveFolder(nil)
            guard let found = try await findFolder() else { return [] }
            return try await children(found)
        }
    }

    public func thisWeek(_ today: Day) async throws -> ThisWeekDoc? {
        var folderError: (any Error)?
        do {
            if let doc = try await docs().first(where: { $0.monday(near: today) == today.monday }) { return ThisWeekDoc(doc: doc, source: .folder) }
        } catch { folderError = error }
        if let found = try await weekDocFromMail(today) { return found }
        // 폴더를 못 읽었는데 '메일 없음' 이라고 하면 잘못된 안내가 된다.
        if let folderError { throw folderError }
        return nil
    }

    public func row(_ doc: WeekDoc, name: String) async throws -> WeeklyRow {
        let file = try await graph.download(drive: doc.driveId, item: doc.itemId)
        let table = try DocxTable(docx: file.data)
        let layout = try WeeklyLayout(table, docName: doc.name, today: .today)
        let cells = layout.row(of: name, in: table).map { table.rows[$0] }
        func lines(_ column: Int) -> [String] { cells.flatMap { $0.indices.contains(column) ? WeeklyLayout.clean($0[column]) : nil } ?? [] }
        return WeeklyRow(doc: doc, header: layout.header, myName: name, found: cells != nil,
                         results: lines(layout.resultColumn), plans: lines(layout.planColumn), eTag: file.eTag)
    }

    public func write(_ doc: WeekDoc, name: String, results: [String], plans: [String], eTag: String?) async throws -> String? {
        let file = try await graph.download(drive: doc.driveId, item: doc.itemId)
        if let eTag, eTag != file.eTag { throw DocumentChanged() }
        let updated = try Self.updated(file.data, docName: doc.name, name: name, results: results, plans: plans)
        return try await graph.upload(drive: doc.driveId, item: doc.itemId, data: updated, ifMatch: file.eTag)
    }

    static func updated(_ docx: Data, docName: String, name: String, results: [String], plans: [String]) throws -> Data {
        let table = try DocxTable(docx: docx)
        let layout = try WeeklyLayout(table, docName: docName, today: .today)
        guard let row = layout.row(of: name, in: table) else { throw MeowError("표에서 '\(name)' 행을 찾지 못했어요") }
        return try DocxTable.replacing(docx: docx, row: row, cells: [layout.resultColumn: results, layout.planColumn: plans])
    }

    // MARK: - 찾기

    private func findFolder() async throws -> Folder? {
        if let folder { return folder }
        var found = try await folderFromMail()
        if found == nil { found = try await folderFromShares() }
        if let found {
            folder = found
            await saveFolder(found.text)
        }
        return found
    }

    /// "폴더를 공유했습니다" 메일의 링크.
    private func folderFromMail() async throws -> Folder? {
        for message in try await messages("폴더를 사용자와 공유했습니다 주간회의") {
            for link in SharePointLinks.links(in: message.html, kind: "f") {
                guard let item = try await resolve(link), item.folder != nil, item.name?.contains(Self.folderName) == true,
                      let drive = item.parentReference?.driveId else { continue }
                return Folder(driveId: drive, itemId: item.id)
            }
        }
        return nil
    }

    private func folderFromShares() async throws -> Folder? {
        let items = try await graph.all("/me/drive/sharedWithMe?$top=200", maxPages: 5, of: DriveItem.self)
        let year = String(Day.today.year)
        let folders = items.filter { ($0.folder ?? $0.remoteItem?.folder) != nil && $0.sharedName.contains(Self.folderName) }
        // `2026 주간회의 자료` 처럼 올해가 든 폴더가 먼저다.
        if let best = folders.first(where: { $0.sharedName.contains(year) }) ?? folders.first,
           let drive = best.remoteItem?.parentReference?.driveId ?? best.parentReference?.driveId {
            return Folder(driveId: drive, itemId: best.remoteItem?.id ?? best.id)
        }
        // 폴더 대신 문서만 공유받았으면 그 문서가 든 폴더.
        guard let file = items.first(where: { WeeklyLayout.weekRange.matches($0.sharedName) }),
              let parent = file.remoteItem?.parentReference ?? file.parentReference,
              let drive = parent.driveId, let item = parent.id else { return nil }
        return Folder(driveId: drive, itemId: item)
    }

    /// 새 주차부터.
    private func children(_ folder: Folder) async throws -> [WeekDoc] {
        let today = Day.today
        return try await graph.all("/drives/\(folder.driveId)/items/\(folder.itemId)/children?\(Self.fields)&$top=200", of: DriveItem.self)
            .compactMap(\.weekDoc)
            .sorted { ($0.monday(near: today), $0.modifiedAt ?? "") > ($1.monday(near: today), $1.modifiedAt ?? "") }
    }

    /// 최근 7일의 주간회의 메일에서 이번 주 문서 링크를 찾는다.
    private func weekDocFromMail(_ today: Day) async throws -> ThisWeekDoc? {
        let since = today.adding(-7).start
        for message in try await messages("주간회의") where message.subject?.contains("주간회의") == true {
            guard let received = message.receivedDateTime.flatMap(MeowTime.parse), received >= since else { continue }
            for link in SharePointLinks.links(in: message.html, kind: "w") {
                // 지난주 문서를 다시 보낸 메일일 수 있어 주차를 확인한다.
                guard let doc = try await resolve(link)?.weekDoc, doc.monday(near: today) == today.monday else { continue }
                return ThisWeekDoc(doc: doc, source: .mail, mailReceivedAt: message.receivedDateTime)
            }
        }
        return nil
    }

    private func messages(_ search: String) async throws -> [Message] {
        struct List: Decodable { let value: [Message] }
        let path = "/me/messages?$search=\("\"\(search)\"".formEncoded)&$select=subject,receivedDateTime,body&$top=25"
        return try await graph.get(path, as: List.self).value.sorted { ($0.receivedDateTime ?? "") > ($1.receivedDateTime ?? "") }
    }

    /// 만료됐거나 볼 수 없는 링크면 nil.
    private func resolve(_ link: String) async throws -> DriveItem? {
        do {
            return try await graph.get("/shares/u!\(Data(link.utf8).base64URL)/driveItem?\(Self.fields)")
        } catch is GraphError { return nil }
    }

    private struct Message: Decodable {
        struct Body: Decodable { let content: String? }
        let subject: String?
        let receivedDateTime: String?
        let body: Body?
        var html: String { body?.content ?? "" }
    }

    private struct DriveItem: Decodable {
        struct Parent: Decodable { let driveId, id: String? }
        struct Facet: Decodable {}
        struct Remote: Decodable {
            let id: String
            let name: String?
            let folder: Facet?
            let parentReference: Parent?
        }

        let id: String
        let name, createdDateTime, lastModifiedDateTime, webUrl: String?
        let file, folder: Facet?
        let parentReference: Parent?
        let remoteItem: Remote?

        var sharedName: String { remoteItem?.name ?? name ?? "" }

        var weekDoc: WeekDoc? {
            guard file != nil, let name, name.lowercased().hasSuffix(".docx"), let groups = WeeklyLayout.weekRange.firstGroups(name),
                  let week = Int(groups[1]), let next = Int(groups[2]), let drive = parentReference?.driveId else { return nil }
            return WeekDoc(week: week, nextWeek: next, driveId: drive, itemId: id, name: name,
                           createdAt: createdDateTime, modifiedAt: lastModifiedDateTime, webUrl: webUrl)
        }
    }
}

/// 메일 본문의 SharePoint 공유 링크.
enum SharePointLinks {
    private static let link = Pattern(#"https://[A-Za-z0-9.-]+\.sharepoint\.com/:([a-z]):/[^\s"'<>]+"#)
    private static let safeLink = Pattern(#"https://[A-Za-z0-9.-]*safelinks\.protection\.outlook\.com/\?[^\s"'<>]*"#)

    /// - Parameter kind: `f` 폴더, `w` Word 문서. Outlook 이 감싼 Safe Links 도 푼다.
    static func links(in html: String, kind: String) -> [String] {
        let text = html.replacingOccurrences(of: "&amp;", with: "&")
        let wrapped = safeLink.allGroups(text).compactMap { groups in
            URLComponents(string: groups[0])?.queryItems?.first { $0.name == "url" }?.value
        }
        return (link.allGroups(text) + wrapped.compactMap(link.firstGroups)).filter { $0[1] == kind }.map { $0[0] }.uniqued()
    }
}
