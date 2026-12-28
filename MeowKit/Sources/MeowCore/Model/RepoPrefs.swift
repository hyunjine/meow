/// 레포 즐겨찾기 · 체크 상태. 레포는 모두 `owner/name`.
///
/// `favorites` 는 알림 · 웹훅 대상이자 사이드바 표시 순서, `checked` 는 목록을 거르는 데만 쓴다 (1.9.0 은 체크가 알림 대상이었다).
public struct RepoPrefs: Equatable, Sendable {
    public var favorites: [String]
    public var checked: Set<String>

    public init(favorites: [String] = [], checked: Set<String> = []) {
        self.favorites = favorites
        self.checked = checked
    }

    /// 첫 실행: `repos` 를 즐겨찾기하고 모두 체크한다.
    public static func seeded(_ repos: [String]) -> RepoPrefs {
        RepoPrefs(favorites: repos.uniqued(), checked: Set(repos))
    }

    public var checkedFavorites: [String] { favorites.filter(checked.contains) }

    /// 추가는 맨 뒤에(체크하지 않음), 해제는 체크도 함께 지운다.
    public mutating func toggleFavorite(_ repo: String) {
        if favorites.contains(repo) {
            favorites.removeAll { $0 == repo }
            checked.remove(repo)
        } else {
            favorites.append(repo)
        }
    }

    /// 즐겨찾기 레포만 체크할 수 있다.
    public mutating func toggleChecked(_ repo: String) {
        if checked.remove(repo) == nil, favorites.contains(repo) { checked.insert(repo) }
    }

    /// `repo` 를 `index` 자리로 옮긴다 (범위 밖이면 양 끝으로).
    public mutating func moveFavorite(_ repo: String, to index: Int) {
        guard let from = favorites.firstIndex(of: repo) else { return }
        favorites.remove(at: from)
        favorites.insert(repo, at: min(max(index, 0), favorites.count))
    }

    /// 저장된 목록으로 되살린다. 즐겨찾기가 저장된 적 없으면 nil — 첫 조회 뒤 채운다.
    /// - `/` 없는 예전 이름은 `org/이름` 으로 옮긴다.
    /// - 체크가 저장된 적 없으면 즐겨찾기를 모두 체크하고, 즐겨찾기에 없는 체크는 버린다.
    public static func restore(favorites: [String]?, checked: [String]?, org: String) -> RepoPrefs? {
        guard let favorites else { return nil }
        func full(_ name: String) -> String {
            let name = name.trimmed
            return name.contains("/") ? name : "\(org)/\(name)"
        }
        let restored = favorites.map(full).uniqued()
        return RepoPrefs(favorites: restored, checked: Set((checked ?? favorites).map(full)).intersection(restored))
    }
}
