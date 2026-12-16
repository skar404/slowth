#if DEBUG && os(iOS)
import SwiftUI

struct DebugBlockingOverrideToggle: View {
    @State private var isOn = DebugBlockingOverride.isActive
    @State private var failed = false

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { enabled in
            do {
                if enabled { try DebugBlockingOverride.begin() } else { try DebugBlockingOverride.end() }
                failed = false
            } catch { failed = true }
            isOn = DebugBlockingOverride.isActive
        })) { Text(verbatim: "Turn off all blocking") }
            .accessibilityIdentifier("debug.blockingOverride")
            .onReceive(NotificationCenter.default.publisher(for: .slowthWebSettingsChanged).receive(on: RunLoop.main)) { _ in
                isOn = DebugBlockingOverride.isActive
            }
        if failed { Text(verbatim: "Could not change blocking. Try again.").foregroundStyle(.red) }
    }
}

struct DebugBlockingOverrideSection: View {
    var body: some View {
        Section {
            DebugBlockingOverrideToggle()
        } footer: {
            Text(verbatim: "Opens every app and site for 3 hours, even in Strict mode. Your settings stay saved and blocking returns by itself.")
        }
    }
}

/// Above both iOS layouts on every tab, so an unprotected phone is never a surprise.
struct DebugBlockingOverrideBanner: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var until = DebugBlockingOverride.activeUntil

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            if let until {
                HStack(spacing: 12) {
                    Image(systemName: "lock.open.fill").accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "DEBUG: all blocking is off").font(.subheadline.bold())
                        HStack(spacing: 4) {
                            Text(verbatim: "Returns in")
                            Text(until, style: .timer).monospacedDigit()
                        }
                        .font(.caption)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("debug.blockingOverride.banner")
                    Spacer(minLength: 0)
                    Button {
                        try? DebugBlockingOverride.end()
                        refresh()
                    } label: { Text(verbatim: "Turn on").font(.subheadline.bold()) }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .accessibilityIdentifier("debug.blockingOverride.end")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(red: 0.72, green: 0.11, blue: 0.11).ignoresSafeArea(edges: .top))
            }
            content
        }
        .onReceive(NotificationCenter.default.publisher(for: .slowthWebSettingsChanged).receive(on: RunLoop.main)) { _ in refresh() }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            DebugBlockingOverride.finishIfEnded()
            refresh()
        }
        .task(id: until) {
            guard let until else { return }
            try? await Task.sleep(nanoseconds: UInt64(max(0, until.timeIntervalSinceNow) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            DebugBlockingOverride.finishIfEnded()
            refresh()
        }
    }

    private func refresh() { until = DebugBlockingOverride.activeUntil }
}
#endif
