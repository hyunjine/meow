import Foundation

/// 마지막 동기화 결과와 아직 반영하지 않은 편집. 1.9.0 의 `weekly_cache.json` 과 같은 모양이라 그대로 이어 쓴다.
struct WeeklyCache: Codable, Equatable {
    static let version = 1

    struct Found: Codable, Equatable {
        let thisWeek: ThisWeekDoc
        let row: WeeklyRow
        let resultText: String
        let planText: String
        let resultIsDraft: Bool
        var planIsDraft: Bool?
        var edited: Bool?
        var eTag: String?
    }

    var version = Self.version
    let reportName: String
    let lastSyncAt: String
    var lastSyncFailed: Bool?
    var lastSyncDoc: ThisWeekDoc?
    let currentWeek: Int
    let weeks: [WeekDoc]
    var notFound: Bool?
    var found: Found?
    let weekStatus: [String: WeeklyModel.RowStatus]
    let pastRows: [String: WeeklyRow]

    /// 깨졌거나 버전이 다르면 nil.
    static func decode(_ data: Data?) -> WeeklyCache? {
        guard let data, let cache = try? JSONDecoder().decode(WeeklyCache.self, from: data), cache.version == version else { return nil }
        return cache
    }
}

/// 보관 파일.
public struct WeeklyCacheFile: Sendable {
    let load: @Sendable () -> Data?
    /// nil 이면 지운다.
    let save: @Sendable (Data?) -> Void

    init(load: @escaping @Sendable () -> Data?, save: @escaping @Sendable (Data?) -> Void) {
        self.load = load
        self.save = save
    }

    /// 앱 전용 폴더에 둔다. 아직 없으면 1.9.0 파일을 읽어 반영하지 않은 편집을 이어받는다.
    public static func standard(legacy: LegacyConfig = .standard) -> WeeklyCacheFile {
        let folder = URL.applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "Meow")
        let file = folder.appending(path: "weekly_cache.json")
        return WeeklyCacheFile(
            load: { (try? Data(contentsOf: file)) ?? legacy.value("weekly_cache.json").map { Data($0.utf8) } },
            save: { data in
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                // 지울 때도 빈 파일을 남긴다. 파일이 없으면 1.9.0 결과가 다시 살아난다.
                try? (data ?? Data()).write(to: file, options: .atomic)
            })
    }
}
