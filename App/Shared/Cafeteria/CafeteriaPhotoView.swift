import MeowCore
import SwiftUI

extension EnvironmentValues {
    /// 구내 식당 사진. 기기에 보관해 다시 켜도 바로 보인다.
    @Entry var cafeteriaPhotos = ImageLoader(token: nil)
}

enum PhotoPhase {
    /// 받아 둔 작은 사진이 있으면 함께 준다.
    case loading(Image?)
    case loaded(Image)
    case failed
}

/// 사진 한 장. 받아 둔 저해상도를 먼저 보여 주고 `url` 을 받는다.
struct PhotoLoader<Content: View>: View {
    let url: String
    var previews: [String] = []
    /// 값이 바뀌면 실패한 사진을 다시 받는다.
    var attempt: AnyHashable = 0
    @ViewBuilder let content: (PhotoPhase) -> Content
    @State private var phase = PhotoPhase.loading(nil)
    @State private var loaded: String?
    @Environment(\.cafeteriaPhotos) private var loader

    private struct Request: Hashable {
        let url: String
        let attempt: AnyHashable
    }

    var body: some View {
        content(phase).task(id: Request(url: url, attempt: attempt)) {
            if loaded == url { return }
            var preview: Image?
            for small in previews where preview == nil {
                if let data = await loader.cached(small), case .loaded(let image, _) = ImagePhase(data) { preview = image }
            }
            if Task.isCancelled { return }
            phase = .loading(preview)
            let data = await loader.data(url)
            if Task.isCancelled { return }
            if let data, case .loaded(let image, _) = ImagePhase(data) {
                phase = .loaded(image)
                loaded = url
            } else {
                phase = .failed
            }
        }
    }
}

/// 카드 안의 사진. 자리는 부모가 정한다.
struct CardPhoto: View {
    let url: String
    var previews: [String] = []
    let label: String
    let attempt: AnyHashable

    var body: some View {
        PhotoLoader(url: url, previews: previews, attempt: attempt) { phase in
            Rectangle().fill(Color.black.opacity(0.05)).overlay {
                switch phase {
                case .loading(let image?), .loaded(let image): image.resizable().scaledToFill()
                case .loading(nil): EmptyView()
                case .failed: Text("이미지를 불러오지 못했어요").font(Metric.meta).foregroundStyle(.secondary)
                }
            }
            .clipped()
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }
}
