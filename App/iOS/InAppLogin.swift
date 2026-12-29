import AuthenticationServices
import MeowCore
import UIKit

/// 앱 안 로그인 창. 사파리 로그인을 이어서 쓰도록 쿠키를 나눠 쓴다.
final class InAppLogin: NSObject, MicrosoftLoginPresenter, ASWebAuthenticationPresentationContextProviding {
    // Entra 에 등록된 아이폰 앱의 돌아올 주소.
    private static let scheme = "msauth.com.aivn.meow"

    private var session: ASWebAuthenticationSession?

    func authorize(_ makeURL: @escaping @Sendable (String) -> URL) async throws -> LoginRedirect {
        let redirect = "\(Self.scheme)://auth"
        defer { session = nil }
        let callback = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, any Error>) in
                let session = ASWebAuthenticationSession(url: makeURL(redirect), callback: .customScheme(Self.scheme)) { @Sendable url, error in
                    if let url { return continuation.resume(returning: url) }
                    let isCancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
                    continuation.resume(throwing: MeowError(isCancelled ? "로그인을 취소했어요" : "로그인 창을 열지 못했어요: \(error?.localizedDescription ?? "")"))
                }
                session.presentationContextProvider = self
                self.session = session
                // 실패해도 위 완료 처리가 오류와 함께 불린다.
                session.start()
            }
        } onCancel: {
            Task { @MainActor in self.session?.cancel() }
        }
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return LoginRedirect(redirectURI: redirect, parameters: Dictionary(items.map { ($0.name, $0.value ?? "") }) { first, _ in first })
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.lazy.compactMap(\.keyWindow).first ?? ASPresentationAnchor(windowScene: scenes[0])
    }
}
