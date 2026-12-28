import SwiftUI

// 아직 옮기지 않은 화면의 임시 모습.

struct ComingSoon: View {
    let screen: Screen
    var body: some View {
        ContentUnavailableView { Label { Text("아직 옮기는 중이에요") } icon: { screen.icon } }
    }
}
