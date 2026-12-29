import Foundation
import Security

/// 토큰 · 키를 두는 곳.
public protocol SecretStore: Sendable {
    func read(_ key: SecretKey) -> String?
    func write(_ value: String, for key: SecretKey) throws
    func delete(_ key: SecretKey) throws
}

/// 키체인 항목 이름. 1.9.0 아이폰 앱과 같아 업데이트해도 다시 넣지 않아도 된다.
public struct SecretKey: Hashable, Sendable {
    public let service: String
    public let account: String

    public static let githubToken = SecretKey(service: "meow-github", account: "token")
    public static let supabaseKey = SecretKey(service: "meow-supabase", account: "anon")
    /// 1.9.0 아이폰 앱은 주소도 키체인에 뒀다. 옮겨 올 때만 읽는다.
    static let legacySupabaseURL = SecretKey(service: "meow-supabase", account: "url")
}

/// 이 기기에서만, 첫 잠금 해제 뒤부터 읽을 수 있는 키체인 항목. 값은 로그에 남기지 않는다.
public struct Keychain: SecretStore {
    private let suffix: String

    /// - Parameter suffix: 개발본이 설치본의 항목을 건드리지 않게 이름 뒤에 붙인다.
    public init(suffix: String = "") { self.suffix = suffix }

    public func read(_ key: SecretKey) -> String? {
        var query = attributes(key)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self).nonBlank
    }

    public func write(_ value: String, for key: SecretKey) throws {
        let data = Data(value.utf8)
        var status = SecItemUpdate(attributes(key) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = attributes(key)
            item[kSecValueData] = data
            #if os(iOS)
            item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            #endif
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw MeowError("키체인에 저장하지 못했어요 (\(status))") }
    }

    public func delete(_ key: SecretKey) throws {
        let status = SecItemDelete(attributes(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw MeowError("키체인에서 지우지 못했어요 (\(status))")
        }
    }

    private func attributes(_ key: SecretKey) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: key.service + suffix, kSecAttrAccount: key.account]
    }
}
