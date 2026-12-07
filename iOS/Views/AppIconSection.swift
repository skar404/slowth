import SwiftUI
import UIKit

private enum AppIconChoice: String, CaseIterable {
    case original = "AppIcon"
    case phone = "SlothPhone"
    case feed = "SlothFeed"
    case video = "SlothVideo"

    var alternateName: String? { self == .original ? nil : rawValue }

    var requiredLeaves: Int {
        switch self {
        case .original: return 0
        case .phone: return 20
        case .feed: return 60
        case .video: return 120
        }
    }

    func isUnlocked(with savedLeaves: Int?) -> Bool {
        self == .original || (savedLeaves ?? 0) >= requiredLeaves
    }

    var title: String {
        switch self {
        case .original: return String(localized: "Original", table: "Interface")
        case .phone: return String(localized: "Phone", table: "Interface")
        case .feed: return String(localized: "Feed", table: "Interface")
        case .video: return String(localized: "Video", table: "Interface")
        }
    }
}

private struct AppIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct AppIconSection: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedName = UIApplication.shared.alternateIconName
    @State private var savedLeaves: Int?
    @State private var refreshID = 0
    @State private var changing = false
    @State private var errorMessage: String?

    var body: some View {
        if UIApplication.shared.supportsAlternateIcons {
            Section {
                let columns = Array(repeating: GridItem(.flexible(), alignment: .top),
                                    count: dynamicTypeSize.isAccessibilitySize ? 2 : 4)
                LazyVGrid(columns: columns) {
                    ForEach(AppIconChoice.allCases, id: \.self) { choice in
                        iconButton(choice)
                    }
                }
                .disabled(changing)
            } header: {
                Text(String(localized: "App icon", table: "Interface"))
            } footer: {
                LabeledContent(String(localized: "Saved leaves", table: "Interface"),
                               value: savedLeaves?.formatted() ?? "—")
            }
            .task(id: refreshID) {
                guard scenePhase == .active else { return }
                selectedName = UIApplication.shared.alternateIconName
                let balance = await Self.currentBalance()
                if !Task.isCancelled { savedLeaves = balance }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active { refreshID += 1 }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
                .receive(on: RunLoop.main)) { _ in refreshID += 1 }
            .onReceive(NotificationCenter.default.publisher(for: IOSPauseDatabase.savedLeavesDidChange)
                .receive(on: RunLoop.main)) { _ in refreshID += 1 }
            .alert(String(localized: "App icon", table: "Interface"), isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button(String(localized: "OK")) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func iconButton(_ choice: AppIconChoice) -> some View {
        let selected = choice.alternateName == selectedName
        let locked = !selected && !choice.isUnlocked(with: savedLeaves)
        return Button {
            changeIcon(to: choice)
        } label: {
            VStack(spacing: 5) {
                Image(choice.rawValue + "Preview")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    .opacity(locked ? 0.55 : 1)
                    .overlay(alignment: .bottomTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18, weight: .bold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, SlowthAppearance.sage)
                                .background(.white, in: Circle())
                        }
                    }
                if locked {
                    HStack(spacing: 3) {
                        Image(systemName: "lock.fill")
                        Text(choice.requiredLeaves.formatted())
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppIconButtonStyle())
        .disabled(locked)
        .accessibilityLabel(choice.title)
        .accessibilityValue(locked ? String(format: String(localized: "Unlocks at %lld saved leaves", table: "Interface"),
                                            locale: .current, choice.requiredLeaves) : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("appIcon." + choice.rawValue)
    }

    private static func currentBalance() async -> Int? {
        try? await Task.detached(priority: .userInitiated) {
            // Include completed days even if the pause panel hasn't refreshed yet.
            var ledger = try IOSPauseCoordinator.presentationSnapshot()
            try ledger.accrueLeaves(IOSPauseCoordinator.clock(), currentZone: TimeZone.current.identifier)
            return ledger.savedLeaves
        }.value
    }

    private func changeIcon(to choice: AppIconChoice) {
        let app = UIApplication.shared
        guard !changing, choice.alternateName != app.alternateIconName else { return }
        changing = true
        Task { @MainActor in
            defer {
                selectedName = app.alternateIconName
                changing = false
            }
            if choice != .original {
                savedLeaves = await Self.currentBalance()
                guard choice.isUnlocked(with: savedLeaves) else { return }
            }
            do {
                try await app.setAlternateIconName(choice.alternateName)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
