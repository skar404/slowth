import SwiftUI
import UserNotifications
#if canImport(FamilyControls)
import FamilyControls
#endif

/// Onboarding for app protection: Screen Time, apps, monitoring and, before
/// iOS 26.5, optional notifications. Each step happens here, in this sheet.
struct IOSWelcomeView: View {
    let isCompact: Bool
    var isDuo: Bool = false
    var authorized: Bool = false
    @AppStorage("iosWelcomeNotificationsHandled") private var notificationsHandled = false
    let requestAuthorization: () async -> Bool
    #if canImport(FamilyControls)
    /// Saves the picked apps; returns an error message when nothing was saved.
    var addApps: (FamilyActivitySelection) -> String? = { _ in nil }
    #endif
    let onAuthorized: () -> Void
    let onSafari: () -> Void
    let onClose: () -> Void
    @State private var authorizationGranted = false
    @State private var requesting = false
    @State private var denied = false
    @State private var hasApps = GroupedApps.isConfigured
    @State private var recording = SharedStore.snapshot().broadcastActive
    @State private var showPicker = false
    @State private var appsError: String?
    @State private var notificationStatus: UNAuthorizationStatus?
    @State private var finished = false
    @State private var fittedHeight: CGFloat = 460
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var stepSize = 32

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34

    private enum Phase: Int { case screenTime = 1, apps, monitoring, notifications }

    private var hasAuthorization: Bool { authorized || authorizationGranted }

    // App Review 5.1.1(iv): a custom message shown before a permission request
    // must always lead to that request. Until the system Screen Time prompt has
    // been answered, offer no way to close or skip this screen — only Continue.
    // The notifications step follows the same rule.
    private var mustRequestFirst: Bool { (!hasAuthorization && !denied) || phase == .notifications }

    /// Optional 4th step: only before iOS 26.5 and only while iOS has not asked yet.
    private var offersNotifications: Bool {
        if #available(iOS 26.5, *) { return false }
        return !notificationsHandled && notificationStatus != .authorized
            && notificationStatus != .denied && notificationStatus != .provisional
    }

    private var phase: Phase {
        if !hasAuthorization { return .screenTime }
        if !hasApps { return .apps }
        if !recording { return .monitoring }
        return .notifications
    }

    private var isDone: Bool { hasAuthorization && hasApps && recording && !offersNotifications }

    private var compactDuo: Bool { isDuo && !isCompact && !dynamicTypeSize.isAccessibilitySize }

    private var canvas: Color {
        if compactDuo { return Color(uiColor: .systemBackground) }
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 0.065, alpha: 1)
                : UIColor(red: 0.975, green: 0.971, blue: 0.961, alpha: 1)
        })
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(alignment: .leading, spacing: compactDuo ? 12 : 20) {
                        let headerLayout = compactDuo
                            ? AnyLayout(HStackLayout(alignment: .center, spacing: 16))
                            : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                        headerLayout {
                            Image(systemName: "leaf.fill")
                                .font(.system(size: compactDuo ? 24 : 30))
                                .foregroundStyle(SlowthAppearance.sage)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 8) {
                                Text(String(localized: "Set up app protection", table: "Interface"))
                                    .font(.system(size: compactDuo ? 24 : titleSize, weight: .bold))
                                    .tracking(-0.8)
                                    .frame(maxWidth: compactDuo ? nil : 300, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityAddTraits(.isHeader)
                                if !compactDuo {
                                    Text(String(localized: "Three steps. Everything stays on your device.", table: "Interface"))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if compactDuo {
                                Spacer(minLength: 0)
                                if !mustRequestFirst { closeButton }
                            }
                        }

                        protectionSteps

                        if !compactDuo { Spacer(minLength: 0) }
                        actions
                    }
                    .frame(minHeight: max(0, compactDuo ? 0 : geometry.size.height - 32), alignment: .topLeading)
                    .padding(.horizontal, 24)
                    .padding(.top, compactDuo ? 20 : 8)
                    .padding(.bottom, compactDuo ? 16 : 24)
                    .frame(maxWidth: compactDuo ? 500 : 480)
                    .frame(maxWidth: .infinity)
                    .background {
                        if compactDuo {
                            GeometryReader { content in
                                Color.clear.preference(key: WelcomeHeightKey.self, value: content.size.height)
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            .background(canvas)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(compactDuo ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if !mustRequestFirst { closeButton }
                }
            }
        }
        .onPreferenceChange(WelcomeHeightKey.self) { height in
            if compactDuo { fittedHeight = min(620, max(460, ceil(height) + 8)) }
        }
        .modifier(WelcomePresentation(isCompact: isCompact, compactDuo: compactDuo, fittedHeight: fittedHeight))
        .interactiveDismissDisabled(mustRequestFirst)
        .task {
            await refreshNotificationStatus()
            // Apps and recording change outside this view: the picker saves
            // through AppState, and ReplayKit starts in the broadcast extension.
            while !Task.isCancelled {
                hasApps = GroupedApps.isConfigured
                recording = SharedStore.snapshot().broadcastActive
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        .onChange(of: isDone) { done in
            if done { finish() }
        }
        #if canImport(FamilyControls)
        .sheet(isPresented: $showPicker) {
            FamilyActivityPickerWrapper(selection: Self.initialSelection, allowsMultiple: true,
                onDone: { selection in
                    appsError = addApps(selection)
                    hasApps = GroupedApps.isConfigured
                    showPicker = false
                },
                onCancel: { showPicker = false })
        }
        #endif
    }

    #if canImport(FamilyControls)
    /// Apps from the older settings are kept anyway; show them as already chosen.
    private static var initialSelection: FamilyActivitySelection {
        var value = GroupedApps.pickerSelection
        value.applicationTokens.formUnion(IOSPauseCoordinator.legacyApplications(SharedStore.snapshot()).map(\.token))
        return value
    }
    #endif

    private func finish() {
        guard !finished else { return }
        finished = true
        onAuthorized()
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(String(localized: "Close", table: "Interface"))
        .accessibilityIdentifier("welcome.close")
    }

    private var protectionSteps: some View {
        VStack(alignment: .leading, spacing: compactDuo ? 12 : 22) {
            step(.screenTime, title: String(localized: "Allow Screen Time", table: "Interface"),
                 detail: String(localized: "So Slowth can block an app.", table: "Interface"))
            step(.apps, title: String(localized: "Choose apps", table: "Interface"),
                 detail: String(localized: "YouTube, Instagram and others.", table: "Interface"))
            step(.monitoring, title: String(localized: "Start monitoring", table: "Interface"),
                 detail: String(localized: "Screen recording spots Shorts, Reels and Stories.", table: "Interface"))
            if offersNotifications {
                step(.notifications, title: String(localized: "Notifications", table: "Interface"),
                     detail: String(localized: "A banner brings you back to Slowth after a block. Blocking works without it.", table: "Interface"),
                     optional: true)
            }
        }
        .padding(.vertical, compactDuo ? 0 : 8)
    }

    private func step(_ step: Phase, title: String, detail: String, optional: Bool = false) -> some View {
        let done = step.rawValue < phase.rawValue
        let active = step == phase && !isDone
        let size = compactDuo ? 28 : stepSize
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        return layout {
            ZStack {
                if optional && !active {
                    Circle().strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                } else {
                    Circle().fill(active ? SlowthAppearance.sage : SlowthAppearance.sage.opacity(0.28))
                }
                if done {
                    Image(systemName: "checkmark").font(.subheadline.weight(.bold))
                } else {
                    Text(step.rawValue.formatted()).font(.body.weight(.semibold))
                }
            }
            .foregroundStyle(active ? Color.white : optional ? Color.secondary : SlowthAppearance.sage)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(done ? .secondary : .primary)
                    if optional {
                        Text(String(localized: "Optional", table: "Interface"))
                            .font(.caption2.weight(.semibold))
                            .textCase(.uppercase)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .frame(minHeight: size, alignment: .leading)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? String(localized: "Done") : "")
    }

    private func primaryLabel(_ title: String, busy: Bool = false) -> some View {
        HStack {
            Text(title).fontWeight(.semibold)
            if busy { ProgressView().tint(.white) }
        }
        .frame(maxWidth: .infinity, minHeight: 42)
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 10) {
            switch phase {
            case .screenTime:
                screenTimeAction
            case .apps:
                appsAction
            case .monitoring:
                monitoringAction
            case .notifications:
                notificationsAction
            }
            // No "Not now" / "Set up Safari" before a system prompt (5.1.1(iv)).
            if !mustRequestFirst {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 4) { secondaryActions }
                } else {
                    HStack(spacing: 24) { secondaryActions }
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var screenTimeAction: some View {
        if denied {
            Text(String(localized: "Screen Time access was not granted. You can try again or continue without app protection.", table: "Interface"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("welcome.denied")
        }
        Button {
            guard !requesting else { return }
            requesting = true
            Task { @MainActor in
                let granted = await requestAuthorization()
                requesting = false
                if granted { authorizationGranted = true; denied = false } else { denied = true }
            }
        } label: {
            primaryLabel(denied ? String(localized: "Try again", table: "Interface")
                         : String(localized: "Continue", table: "Interface"), busy: requesting)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .disabled(requesting)
        .accessibilityIdentifier("welcome.continue")
        caption(String(localized: "iOS will ask for Screen Time access.", table: "Interface"))
    }

    @ViewBuilder
    private var appsAction: some View {
        if let appsError {
            Text(appsError)
                .font(.subheadline)
                .foregroundStyle(.red)
                .accessibilityIdentifier("welcome.appsError")
        }
        Button {
            appsError = nil
            showPicker = true
        } label: {
            primaryLabel(String(localized: "Choose apps", table: "Interface"))
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .accessibilityIdentifier("welcome.chooseApps")
        caption(String(localized: "Choose at least one app to start recording.", table: "Interface"))
    }

    @ViewBuilder
    private var monitoringAction: some View {
        #if canImport(FamilyControls)
        // Only ReplayKit's own picker can start a broadcast: it covers the
        // button and takes the tap; the capsule underneath is the look.
        primaryLabel(String(localized: "Start monitoring", table: "Interface"))
            .foregroundStyle(.white)
            .padding(.vertical, 7)
            .background(SlowthAppearance.sage, in: Capsule())
            .accessibilityHidden(true)
            .overlay {
                BroadcastPickerView(
                    preferredExtensionBundleID: (Bundle.main.bundleIdentifier ?? "") + ".Broadcast",
                    showsSystemControl: false,
                    accessibilityLabel: String(localized: "Start monitoring", table: "Interface"))
                .accessibilityIdentifier("welcome.startMonitoring")
            }
        #endif
        caption(String(localized: "iOS will ask to start screen recording.", table: "Interface"))
    }

    @ViewBuilder
    private var notificationsAction: some View {
        Button {
            guard !requesting else { return }
            requesting = true
            Task { @MainActor in
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                await refreshNotificationStatus()
                requesting = false
                notificationsHandled = true
            }
        } label: {
            primaryLabel(String(localized: "Enable notifications", table: "Interface"), busy: requesting)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .disabled(requesting)
        .accessibilityIdentifier("welcome.notifications")
        caption(String(localized: "iOS will ask to allow notifications.", table: "Interface"))
    }

    @MainActor private func refreshNotificationStatus() async {
        notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    @ViewBuilder
    private var secondaryActions: some View {
        Button(action: onClose) {
            Text(String(localized: "Not now", table: "Interface"))
                .fontWeight(.semibold)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("welcome.skip")
        if phase != .monitoring {
            Button(action: onSafari) {
                Text(String(localized: "Set up Safari", table: "Interface"))
                    .font(.subheadline)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("welcome.safari")
        }
    }
}

private struct WelcomeHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

@available(iOS 18.0, *)
private struct DuoWelcomeSizing: PresentationSizing {
    let height: CGFloat
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: 500, height: height)
    }
}

private struct WelcomePresentation: ViewModifier {
    let isCompact: Bool
    let compactDuo: Bool
    let fittedHeight: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
        if compactDuo, #available(iOS 18.0, *) {
            content.presentationSizing(DuoWelcomeSizing(height: fittedHeight))
                .presentationDetents([.height(fittedHeight)])
                .presentationBackground(Color(uiColor: .systemBackground))
        } else if isCompact {
            content.presentationDetents([.large]).presentationDragIndicator(.visible)
        } else {
            content // Native centered, adaptive iPad sheet.
        }
    }
}

#if DEBUG
#Preview("Welcome · iPhone") {
    IOSWelcomeView(isCompact: true, requestAuthorization: { true },
        onAuthorized: {}, onSafari: {}, onClose: {})
}
#Preview("Welcome · iPad · dark") {
    IOSWelcomeView(isCompact: false, requestAuthorization: { true },
        onAuthorized: {}, onSafari: {}, onClose: {})
        .frame(width: 620, height: 760)
        .preferredColorScheme(.dark)
}
#Preview("Welcome · large text · RTL") {
    IOSWelcomeView(isCompact: true, requestAuthorization: { false },
        onAuthorized: {}, onSafari: {}, onClose: {})
        .environment(\.dynamicTypeSize, .accessibility3)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar"))
}
#endif
