import SwiftUI

extension View {
    /// HDS ToolBar 처럼 가운데 제목을 유리 캡슐에 담는다.
    func titleCapsule(_ title: String) -> some View {
        navigationBarTitleDisplayMode(.inline).toolbar {
            ToolbarItem(placement: .principal) {
                Text(title).font(.headline).padding(.horizontal, 16).frame(height: 44).glassEffect().fixedSize()
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }
}

/// N-03 동기화 상태 줄. 콘텐츠 맨 위에 두어 함께 스크롤된다.
struct SyncStatusLine: View {
    let state: SyncState

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(state.isHealthy ? .green : .orange).frame(width: 7, height: 7)
            Text(state.isLoading ? "동기화 중…" : "\(state.label) · \(state.value)").foregroundStyle(.secondary)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }
}
