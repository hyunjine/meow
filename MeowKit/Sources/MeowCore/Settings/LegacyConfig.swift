import Foundation

/// 1.9.0 설정 파일. 처음 한 번만 읽어 새 자리로 옮기고, 파일은 지우지 않는다 (1.9.0 으로 돌아갈 수 있게).
public struct LegacyConfig: Sendable {
    /// 앞쪽 폴더에 있는 값이 우선이다.
    let directories: [URL]

    public init(directories: [URL]) { self.directories = directories }

    /// macOS 는 `~/.config/meow` → `~/.meow`, iOS 는 앱 `Documents/meow`.
    public static var standard: LegacyConfig {
        #if os(macOS)
        let home = FileManager.default.homeDirectoryForCurrentUser
        return LegacyConfig(directories: [home.appending(path: ".config/meow"), home.appending(path: ".meow")])
        #else
        return LegacyConfig(directories: [URL.documentsDirectory.appending(path: "meow")])
        #endif
    }

    func value(_ name: String) -> String? { text(name)?.nonBlank }

    /// 한 줄에 하나씩 적힌 목록. 파일이 없으면 nil, 비어 있으면 빈 목록.
    func list(_ name: String) -> [String]? { text(name)?.normalizedLines.compactMap(\.nonBlank) }

    private func text(_ name: String) -> String? {
        directories.lazy.compactMap { try? String(contentsOf: $0.appending(path: name), encoding: .utf8) }.first
    }

    /// 새 자리에 이미 값이 있으면 덮어쓰지 않는다. 키체인에 넣지 못했으면 완료 표시를 하지 않아 다음 실행 때 다시 한다.
    func importOnce(into defaults: UserDefaults, secrets: any SecretStore) {
        typealias Key = AppSettings.Key
        guard !defaults.bool(forKey: Key.legacyImported) else { return }

        func set(_ value: Any?, _ key: String) {
            if let value, defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
        }
        set(list("favorite_repos"), Key.favorites)
        set(list("sidebar_repos"), Key.checked)
        set(value("comments_last_seen"), Key.commentsLastSeen)
        set(value("report_name"), Key.reportName)
        set(value("weekly_folder"), Key.weeklyFolder)
        set(value("ms_client_id"), Key.msClientID)
        set(value("ms_tenant_id"), Key.msTenantID)
        set(secrets.read(.legacySupabaseURL) ?? value("supabase_url"), Key.supabaseURL)

        do {
            for (key, name) in [(SecretKey.githubToken, "token"), (.supabaseKey, "supabase_anon")] {
                if secrets.read(key) == nil, let value = value(name) { try secrets.write(value, for: key) }
            }
            defaults.set(true, forKey: Key.legacyImported)
        } catch {
            // 다음 실행 때 다시 시도한다. 그동안은 설정 화면에서 직접 넣을 수 있다.
        }
    }
}
