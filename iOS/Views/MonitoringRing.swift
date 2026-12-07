import SwiftUI

struct MonitoringRing<Center: View>: View {
    let size: CGFloat
    let accent: Color
    let active: Bool
    let filled: Bool
    @ViewBuilder var center: () -> Center

    var body: some View {
        ZStack {
            Circle().strokeBorder(accent.opacity(0.09), lineWidth: size * 0.12)
            Circle().strokeBorder(accent.opacity(active ? 0.65 : 0.22), lineWidth: 1.5)
                .padding(size * 0.045)
            Circle().fill(filled ? accent : accent.opacity(0.10)).padding(size * 0.18)
            center()
        }
        .frame(width: size, height: size)
    }
}
