import MeowCore
import SwiftUI

/// N-03 동기화 상태 줄: 점 + "{라벨} · {값}".
struct SyncStatus: View {
    let dashboard: DashboardModel

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(dashboard.failure == nil ? .green : .orange).frame(width: 7, height: 7)
            Text(text).foregroundStyle(.secondary)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        if dashboard.isLoading { return "동기화 중…" }
        guard let fetchedAt = dashboard.snapshot?.fetchedAt else { return "동기화 전" }
        return "마지막 동기화 · \(MeowTime.syncLabel(fetchedAt))"
    }
}
