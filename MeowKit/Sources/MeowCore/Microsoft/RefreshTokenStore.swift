import Foundation
import Security

public struct StoredRefreshToken: Equatable, Sendable {
    public let account: String
    public let refreshToken: String
    public init(account: String, refreshToken: String) {
        self.account = account
        self.refreshToken = refreshToken
    }
}

public protocol RefreshTokenStore: Sendable {
    func load() async -> StoredRefreshToken?
    func save(_ token: StoredRefreshToken) async throws
    func clear() async
}

/// 1.9.0 과 같은 키체인 항목(서비스 `meow-ms-graph`, 계정 = 회사 메일). 업데이트해도 다시 로그인하지 않아도 된다.
public struct MicrosoftKeychain: RefreshTokenStore {
    private static let service = "meow-ms-graph"
    private let suffix: String

    /// - Parameter suffix: 개발본이 쓰는 항목을 나눈다. 개발본은 설치본의 로그인을 읽기만 하고, 쓰거나 지우지 않는다.
    public init(suffix: String = "") { self.suffix = suffix }

    public func load() async -> StoredRefreshToken? {
        if let own = await read(Self.service + suffix) { return own }
        return suffix.isEmpty ? nil : await read(Self.service)
    }

    #if os(macOS)
    // 1.9.0 이 `security` 명령으로 만든 항목이라 앱이 직접 읽으면 매번 허용을 묻는다. 그래서 같은 명령으로 다룬다.
    private func read(_ service: String) async -> StoredRefreshToken? {
        guard let attributes = await security("find-generic-password", "-s", service),
              let account = Pattern(#""acct"<blob>="([^"]*)""#).firstGroups(attributes)?[1],
              let secret = await security("find-generic-password", "-s", service, "-w")?.nonBlank else { return nil }
        return StoredRefreshToken(account: account, refreshToken: secret)
    }

    public func save(_ token: StoredRefreshToken) async throws {
        await clear()
        func quote(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        // 토큰이 프로세스 목록에 보이지 않게 명령을 표준 입력으로 넘긴다.
        let command = "add-generic-password -U -s \(quote(Self.service + suffix)) -a \(quote(token.account)) -w \(quote(token.refreshToken))\n"
        _ = try? await Subprocess.run("/usr/bin/security", ["-i"], input: Data(command.utf8), timeout: .seconds(10))
        // `security -i` 는 실패해도 0 으로 끝날 수 있어 다시 읽어 확인한다.
        guard await read(Self.service + suffix)?.refreshToken == token.refreshToken else { throw MeowError("키체인에 저장하지 못했어요") }
    }

    public func clear() async {
        // 계정이 다른 항목이 여러 개 남아 있을 수 있다.
        for _ in 0..<5 where await security("delete-generic-password", "-s", Self.service + suffix) == nil { return }
    }

    private func security(_ arguments: String...) async -> String? {
        guard let result = try? await Subprocess.run("/usr/bin/security", arguments, timeout: .seconds(10)), result.status == 0 else { return nil }
        return result.output
    }
    #else
    private func read(_ service: String) async -> StoredRefreshToken? {
        var query = Self.query(service)
        query[kSecReturnData] = true
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let item = result as? [CFString: Any],
              let data = item[kSecValueData] as? Data, let secret = String(decoding: data, as: UTF8.self).nonBlank else { return nil }
        return StoredRefreshToken(account: item[kSecAttrAccount] as? String ?? "", refreshToken: secret)
    }

    public func save(_ token: StoredRefreshToken) async throws {
        await clear()
        var item = Self.query(Self.service + suffix)
        item[kSecAttrAccount] = token.account
        item[kSecValueData] = Data(token.refreshToken.utf8)
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw MeowError("키체인에 저장하지 못했어요 (\(status))") }
    }

    public func clear() async { SecItemDelete(Self.query(Self.service + suffix) as CFDictionary) }

    private static func query(_ service: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service] }
    #endif
}
