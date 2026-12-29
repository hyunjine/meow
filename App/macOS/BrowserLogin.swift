import AppKit
import MeowCore

/// 기본 브라우저에서 로그인하고 로컬 주소로 돌아온 결과를 받는다.
struct BrowserLogin: MicrosoftLoginPresenter {
    func authorize(_ makeURL: @escaping @Sendable (String) -> URL) async throws -> LoginRedirect {
        let port = OneShot<UInt16>()
        let parameters = try await LoopbackServer().run { opened in
            await port.set(opened)
            let url = makeURL("http://localhost:\(opened)")
            guard await MainActor.run(body: { NSWorkspace.shared.open(url) }) else { throw MeowError("브라우저를 열지 못했어요") }
        }
        NSApp.activate()
        return LoginRedirect(redirectURI: "http://localhost:\(await port.value ?? 0)", parameters: parameters)
    }
}

private actor OneShot<T: Sendable> {
    private(set) var value: T?
    func set(_ value: T) { self.value = value }
}
