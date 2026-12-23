#if os(iOS)
import SwiftUI
import StoreKit
import UIKit
import Darwin
#if canImport(FamilyControls)
import FamilyControls
import ManagedSettings
#endif

private extension View {
    @ViewBuilder
    func compactServiceSpacing() -> some View {
        if #available(iOS 17.0, *) {
            self.listSectionSpacing(.custom(10))
                .contentMargins(.top, 8, for: .scrollContent)
        } else {
            self
        }
    }

    @ViewBuilder
    func serviceFormSpacing(compact: Bool) -> some View {
        if compact { self.compactServiceSpacing() } else { self }
    }

    // iPhone-style bottom-sheet detents only make sense in a compact-width
    // context. On full-screen iPad (regular width) they force an
    // undersized, bottom-anchored sheet instead of the platform's normal
    // centered form-sheet — so only apply them when the size class is compact.
    @ViewBuilder
    func compactSheetDetents(isCompact: Bool, startsCompact: Bool = false) -> some View {
        if isCompact && startsCompact {
            self.presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        } else if #available(iOS 27.1, *) {
            // Let the system move and resize presentations across Duo displays
            // and reserved regions, including while a sheet is already open.
            self
        } else if isCompact {
            self.presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        } else {
            self
        }
    }
}


// Observe above layout branching so folding does not discard capability or UI state.
private struct DuoHingeObserver: ViewModifier {
    @Binding var hasDeviceHinge: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        #if canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, context in
                // A nil update can mean temporary detachment during a display transition.
                if context.hinge != nil { hasDeviceHinge = true }
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}


struct ContentView: View {
    private let openRests: () throws -> [IOSDetectionRest]
    @StateObject private var state = AppState()
    @StateObject private var tipStore = TipStore()
    // Not observed here: Insights updates must not re-render this whole screen.
    private let insights = InsightsModel.shared
    // Nor opening it: redrawing everything at that moment made the slide stutter.
    private let insightsScreen = InsightsScreenState.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("iosWelcomeV1Handled") private var welcomeHandled = false
    @AppStorage("shieldNotificationOfferHandled") private var notificationOfferHandled = false
    @State private var restToShow: IOSDetectionRest?
    @State private var appsScrollTarget: String?
    @State private var appsScrollRequest = UUID()
    @State private var pendingRests: [IOSDetectionRest] = []
    @State private var restPresentation = IOSRestPresentation()
    #if DEBUG && targetEnvironment(simulator)
    @State private var screenshotApps = [
        AppBlockingSettings(token: "Instagram"),
        AppBlockingSettings(token: "YouTube", stories: false, soft: true),
        AppBlockingSettings(token: "TikTok", whole: true)
    ]
    @State private var screenshotExpandedApp: String?
    #endif
    @State private var showWelcome = false
    @State private var welcomeDismissing = false
    @State private var welcomeSession = UUID()
    @State private var pendingWelcomeSafari = false
    @State private var shieldPrompt = IOSShieldPromptPresentation()
    private var pendingRecordingPrompt: Bool { shieldPrompt.isPending }
    @State private var visibleRestID: String?
    @State private var showAppsPrivacy = false
    @ObservedObject private var webAppsRouter = WebAppsRouter.shared
    @State private var selectedSection = 0
    @State private var expandedService: String?
    @State private var expandedSafariService: String?
    @State private var webAppEditMode: EditMode = .inactive
    @State private var webAppSettingsService: WebAppService?
    @State private var hasDeviceHinge = false
    @State private var selectedDuoSection = 0

    @ScaledMetric(relativeTo: .headline) private var duoCardWidth: CGFloat = 230
    private var isDuo: Bool { !isPad && hasDeviceHinge }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    @State private var webHelp: WebAppsHelpTopic?
    @State private var showAbout = false
    @State private var showSupportSheet = false
    @State private var showRealtimeBlockingBeta = false
    @State private var showRealtimeRecordingPrompt = false
    @State private var showPauseOnlyPrompt = false
    @State private var recordingPromptPauseTarget: String?
    @State private var recordingPromptChoice: ShieldNavigationBindings.Choice?
    @State private var showStrictModeConfirmation = false
    #if DEBUG
    @AppStorage(DebugMode.storageKey, store: AppGroup.defaults) private var debugModeEnabled = false
    @State private var versionTapCount = 0
    #endif
    #if canImport(FamilyControls)
    @ObservedObject private var familyControlsAuthorization = AuthorizationCenter.shared
    @State private var isAuthorizingFamilyControls = false
    @State private var showYouTubePicker = false
    #if DEBUG
    @State private var showCategoryProbe = ProcessInfo.processInfo.arguments.contains("--probe-category-selection")
    @State private var showFamilyIconProbe = ProcessInfo.processInfo.arguments.contains("--probe-family-icons")
    #endif
    @State private var showGroupedPicker = false
    @State private var appRemoval: AppRemovalRequest?
    @State private var youtubeSelection = FamilyActivitySelection()
    #endif

    init(openRests: @escaping () throws -> [IOSDetectionRest] = IOSPauseCoordinator.openRests) {
        self.openRests = openRests
        #if DEBUG && targetEnvironment(simulator)
        // Presentation-only screenshot arguments; never override settings or authorization.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--preview-rest") {
            var started = IOSPauseCoordinator.restClock()
            if let index = arguments.firstIndex(of: "--preview-rest-remaining"),
               arguments.indices.contains(index + 1), let remaining = Double(arguments[index + 1]),
               remaining.isFinite {
                started.continuous -= IOSDetectionRest.duration - min(IOSDetectionRest.duration, max(1, remaining))
            }
            let rest = IOSDetectionRest(target: "apps", started: started)
            _pendingRests = State(initialValue: [rest])
            _restToShow = State(initialValue: rest)
        }
        _screenshotExpandedApp = State(initialValue: arguments.contains("--screenshot-app-detail") ? "Instagram" : nil)
        _selectedSection = State(initialValue: arguments.contains("--preview-settings") ? 2 : (arguments.contains("--preview-safari") || arguments.contains("--preview-web-apps")) ? 1 : 0)
        _webHelp = State(initialValue: arguments.contains("--preview-safari-help") ? .safariExtension : nil)
        _showAbout = State(initialValue: arguments.contains("--preview-how-it-works"))
        if ScreenshotPresentation.activeProtection && arguments.contains("--screenshot-recording-prompt") {
            _recordingPromptPauseTarget = State(initialValue: "apps")
            _showRealtimeRecordingPrompt = State(initialValue: true)
        }
        if let index = arguments.firstIndex(of: "--preview-service"), arguments.indices.contains(index + 1) {
            let service = arguments[index + 1]
            if service.hasPrefix("safari.") {
                _webAppSettingsService = State(initialValue: WebAppService(rawValue: String(service.dropFirst("safari.".count))))
                _expandedSafariService = State(initialValue: service)
            }
            _expandedService = State(initialValue: service)
        }
        #endif
    }

    var body: some View {
        GeometryReader { geometry in
            adaptiveLayout(in: geometry.size)
        }
        .onChange(of: webAppsRouter.service) { service in
            if service == nil { state.reload() }
        }
        .onChange(of: webAppsRouter.isDismissing) { dismissing in
            #if canImport(FamilyControls)
            if !dismissing {
                presentRealtimeRecordingPromptIfRequested()
                presentRestIfNeeded()
            }
            #endif
        }
        .onChange(of: presentationIsIdle) { ready in webAppsRouter.setPresentationReady(ready) }
        .onChange(of: webAppsRouter.pending) { request in
            if request != nil { dismissPromptsForWebApp() }
        }
        .modifier(DuoHingeObserver(hasDeviceHinge: $hasDeviceHinge))
        .tint(SlowthAppearance.sage)
        .appReviewPrompt(hasEnabledBlocking: state.hasEnabledBlockingForReview, isReady: isReadyForReview)
        .alert(String(localized: "Heads up"),
               isPresented: Binding(
                get: { state.lastError != nil },
                set: { if !$0 { state.lastError = nil } })) {
            Button(String(localized: "OK"), role: .cancel) { state.lastError = nil }
        } message: {
            Text(state.lastError ?? "")
        }
        .alert(String(localized: "Enable Strict mode?"), isPresented: $showStrictModeConfirmation) {
            Button(String(localized: "Enable")) { state.setStrictMode(true) }
            Button(String(localized: "Cancel"), role: .cancel) { }
        } message: {
            (Text(String(localized: "For 24 hours, enabled restrictions cannot be turned off. You can add restrictions, but cannot enable whole-site blocking.")) + Text(verbatim: "\n\n") + Text(AppLocalization.string("You can turn Strict mode off during the first minute.")))
        }
        #if canImport(FamilyControls)
        .sheet(isPresented: Binding(get: { showWelcome }, set: { if !$0 { closeWelcome() } }), onDismiss: {
            welcomeDismissing = false
            finishSheetDismissal()
        }) {
            IOSWelcomeView(
                isCompact: horizontalSizeClass == .compact,
                isDuo: isDuo,
                authorized: FamilyControlsAuth.isAuthorized(familyControlsAuthorization.authorizationStatus),
                requestAuthorization: {
                    isAuthorizingFamilyControls = true
                    let granted = await state.requestFamilyControlsAuthorization()
                    isAuthorizingFamilyControls = false
                    finishSheetDismissal()
                    return granted
                },
                addApps: { selection in
                    state.lastError = nil
                    state.addGroupedApps(selection)
                    defer { state.lastError = nil }
                    return state.lastError
                },
                onAuthorized: {
                    guard showWelcome else { return }
                    selectedSection = 0
                    closeWelcome()
                },
                onSafari: {
                    pendingWelcomeSafari = true
                    closeWelcome()
                },
                onClose: { closeWelcome() }
            )
            .id(welcomeSession)
            .tint(SlowthAppearance.sage)
            .environment(\.horizontalSizeClass, horizontalSizeClass)
        }
        #endif
        .sheet(item: $restToShow, onDismiss: finishSheetDismissal) { rest in
            DetectionRestSheet(rest: rest, isCompact: horizontalSizeClass == .compact)
                .onAppear {
                    visibleRestID = rest.id
                    restPresentation.acknowledge(rest)
                }
                .onDisappear { visibleRestID = nil }
        }
        .sheet(item: $webAppSettingsService, onDismiss: finishSheetDismissal) { service in
            if #available(iOS 18.4, *) {
                WebAppBlockingSettings(service: service)
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(item: $webHelp, onDismiss: finishSheetDismissal) { topic in
            Group {
                switch topic {
                case .safariExtension:
                    SafariHelpSheet(openSettings: { state.openSafariExtensionSettings() })
                case .webApps:
                    WebAppsHowItWorksSheet()
                }
            }
            .compactSheetDetents(isCompact: horizontalSizeClass == .compact)
        }
        .sheet(isPresented: $showAbout, onDismiss: finishSheetDismissal) {
            HowItWorksSheet(feedbackURL: feedbackURL)
                .compactSheetDetents(isCompact: horizontalSizeClass == .compact)
        }
        .sheet(isPresented: $showAppsPrivacy, onDismiss: finishSheetDismissal) {
            ScreenRecordingSafetySheet()
                .compactSheetDetents(isCompact: horizontalSizeClass == .compact)
        }
        .sheet(isPresented: $showSupportSheet, onDismiss: finishSheetDismissal) {
            SupportSheet(tipStore: tipStore)
                .compactSheetDetents(isCompact: horizontalSizeClass == .compact)
        }
        .sheet(isPresented: $showRealtimeBlockingBeta, onDismiss: finishSheetDismissal) {
            RealtimeBlockingBetaSheet(
                feedbackURL: realtimeBlockingFeedbackURL
            )
            .compactSheetDetents(isCompact: horizontalSizeClass == .compact)
        }
        #if canImport(FamilyControls)
        .sheet(isPresented: $showPauseOnlyPrompt, onDismiss: finishSheetDismissal) {
            if let target = recordingPromptPauseTarget {
                PauseOnlyPromptSheet(target: target)
                    .id(target)
                    .tint(SlowthAppearance.sage)
                    .compactSheetDetents(isCompact: horizontalSizeClass == .compact, startsCompact: true)
            }
        }
        .sheet(isPresented: $showRealtimeRecordingPrompt, onDismiss: finishSheetDismissal) {
            if let target = recordingPromptPauseTarget {
                RealtimeRecordingPromptSheet(
                    preferredExtensionBundleID: state.broadcastExtensionBundleID,
                    isRecording: ScreenshotPresentation.activeProtection
                        ? ScreenshotPresentation.recordingActive : state.snapshot.broadcastActive,
                    pauseTarget: target,
                    onOpenWebApps: {
                        selectedSection = 1
                        selectedDuoSection = 1
                        showRealtimeRecordingPrompt = false
                    }
                )
            } else {
                ShieldAppChoiceSheet { target in
                    if let choice = recordingPromptChoice {
                        ShieldNavigationBindings.confirm(choice, target: target,
                            selections: navigationSelections(), defaults: AppGroup.defaults)
                    }
                    recordingPromptChoice = nil
                    recordingPromptPauseTarget = target
                    shieldPrompt.enqueue(target: target)
                    shieldPrompt.beginDismissal()
                    showRealtimeRecordingPrompt = false
                }
                .tint(SlowthAppearance.sage)
                .compactSheetDetents(isCompact: horizontalSizeClass == .compact, startsCompact: true)
            }
        }
        #if DEBUG
        .sheet(isPresented: $showFamilyIconProbe) { FamilyIconProbeSheet() }
        .sheet(isPresented: $showCategoryProbe) { FamilyCategoryProbeSheet() }
        #endif
        .sheet(isPresented: $showGroupedPicker, onDismiss: finishSheetDismissal) {
            AddAppsSheet(state: state) { showGroupedPicker = false }
                .tint(SlowthAppearance.sage)
        }
        .removeAppSheet($appRemoval, state: state, onDismiss: finishSheetDismissal)
        .sheet(isPresented: $showYouTubePicker, onDismiss: finishSheetDismissal) {
            FamilyActivityPickerWrapper(
                selection: youtubeSelection,
                appName: "YouTube",
                selectionLockSeconds: state.groupSelectionRestSeconds,
                onDone: { selection in
                    state.lastError = nil
                    state.saveGroupedYouTube(selection)
                    if state.lastError == nil { showYouTubePicker = false }
                },
                onCancel: { showYouTubePicker = false }
            )
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            presentRealtimeRecordingPromptIfRequested()
            presentRestIfNeeded()
        }
        .onChange(of: state.lastError) { error in
            if error == nil { presentRealtimeRecordingPromptIfRequested() }
        }
        .onChange(of: showStrictModeConfirmation) { showing in
            if !showing { presentRealtimeRecordingPromptIfRequested() }
        }
        .onChange(of: webAppsRouter.broadcastRequested) { _ in openBroadcastIfRequested() }
        .onChange(of: familyControlsAuthorization.authorizationStatus) { _ in
            state.refreshProtectionAuthorization()
        }
        .onAppear {
            openBroadcastIfRequested()
            webAppsRouter.setPresentationReady(presentationIsIdle)
            dismissPromptsForWebApp()
            presentRealtimeRecordingPromptIfRequested()
            presentRestIfNeeded()
            considerAutomaticWelcome()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            presentRealtimeRecordingPromptIfRequested()
            presentRestIfNeeded()
            considerAutomaticWelcome()
        }
        #endif
    }

    private func usesWidePadLayout(width: CGFloat) -> Bool {
        isPad && horizontalSizeClass == .regular && width >= 900 && !dynamicTypeSize.isAccessibilitySize
    }

    private var legacyTabs: some View {
        TabView(selection: $selectedSection) {
            sectionNavigation(0)
                .tabItem { Label(String(localized: "Apps", table: "Interface"), systemImage: "square.grid.2x2") }
                .tag(0)
            sectionNavigation(1)
                .tabItem { Label(String(localized: "Web apps", table: "WebApps"), systemImage: "app.badge") }
                .tag(1)
            sectionNavigation(2)
                .tabItem { Label(String(localized: "Settings", table: "Interface"), systemImage: "gearshape") }
                .tag(2)
        }
        .environment(\.horizontalSizeClass, .compact)
    }

    @ViewBuilder
    private func adaptiveLayout(in size: CGSize) -> some View {
        #if canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *), isDuo, horizontalSizeClass == .regular,
           size.width >= 720, !dynamicTypeSize.isAccessibilitySize {
            wideLayout(in: size, duo: true)
        } else if usesWidePadLayout(width: size.width) {
            wideLayout(in: size, duo: false)
        } else {
            legacyTabs
        }
        #else
        if usesWidePadLayout(width: size.width) {
            wideLayout(in: size, duo: false)
        } else {
            legacyTabs
        }
        #endif
    }

    @ViewBuilder
    private func wideColumns(duo: Bool) -> some View {
        #if canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *), duo {
            // Each section has one owner, even when the system changes the split axis.
            ArrangementView {
                padColumn(0, duo: true).padding(.horizontal, 8)
            } secondary: {
                padColumn(1, duo: true).padding(.horizontal, 8)
            }
            .arrangementViewStyle(.split)
            .padding(.horizontal, -8)
        } else {
            HStack(spacing: 24) { padColumn(0); padColumn(1) }
        }
        #else
        HStack(spacing: 24) { padColumn(0); padColumn(1) }
        #endif
    }

    @ViewBuilder
    private func wideLayout(in size: CGSize, duo: Bool) -> some View {
        if #available(iOS 17.0, *), duo {
            NavigationStack {
                GeometryReader { contentGeometry in
                    duoContent(in: contentGeometry.size)
                }
                    .navigationTitle("Slowth")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            Button { selectedSection = selectedSection == 2 ? 0 : 2 } label: {
                                Label(sectionTitle(2), systemImage: "gearshape")
                            }
                            .accessibilityIdentifier("duo.settings.toggle")
                        }
                    }
            }
            .inspector(isPresented: Binding(
                get: { selectedSection == 2 },
                set: { if !$0 { selectedSection = 0 } }
            )) {
                settingsPanelContent(duo: true)
                    .inspectorColumnWidth(384)
            }
        } else {
            wideContent(in: size, duo: false)
                .disabled(selectedSection == 2)
                .accessibilityHidden(selectedSection == 2)
                .overlay(alignment: .topTrailing) {
                    if selectedSection == 2 {
                        ZStack(alignment: .topTrailing) {
                            Color.black.opacity(0.15)
                                .ignoresSafeArea()
                                .contentShape(Rectangle())
                                .onTapGesture { selectedSection = 0 }
                                .accessibilityHidden(true)
                            settingsPanel(duo: false, availableHeight: size.height)
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private func duoContent(in size: CGSize) -> some View {
        if size.width >= 720 {
            wideContent(in: size, duo: true)
        } else {
            // The native inspector consumes width. Adapt to the remaining content
            // area instead of squeezing two forms into unreadable columns.
            VStack(spacing: 0) {
                duoCardRow
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                Picker("", selection: $selectedDuoSection) {
                    Text(sectionTitle(0)).tag(0)
                    Text(sectionTitle(1)).tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .accessibilityIdentifier("duo.content.sections")
                if selectedDuoSection == 1 {
                    webAppsEditButton.frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 16)
                }
                settingsLayout(in: size, section: selectedDuoSection, hasFeatureHeader: true)
            }
            .background(SlowthAppearance.background)
        }
    }

    private var duoCardRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                featureCards(compact: true)
                safetyFeatureCard(compact: true)
                WebAppsHelpCards(compact: true, showHelp: { webHelp = $0 })
            }
            .environment(\.featureRowCardWidth, duoCardWidth)
            .fixedSize(horizontal: false, vertical: true)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("duo.cards")
    }

    private func wideContent(in size: CGSize, duo: Bool) -> some View {
        VStack(spacing: 0) {
            if !duo {
                HStack {
                    Label("Slowth", systemImage: "leaf.fill").font(.headline)
                    Spacer()
                    Button { selectedSection = 2 } label: {
                        Label(sectionTitle(2), systemImage: "gearshape")
                    }
                    .accessibilityIdentifier(duo ? "duo.settings.toggle" : "ipad.settings.toggle")
                }
                .padding(.horizontal, duo ? 16 : 24)
                .padding(.vertical, 12)
            }
            VStack(spacing: 16) {
                if duo {
                    duoCardRow
                } else {
                    HStack(spacing: 12) { featureCards(compact: true) }
                }
                wideColumns(duo: duo)
            }
            .padding(.horizontal, duo ? 16 : 24)
            .padding(.top, 12)
            .frame(maxWidth: 1440)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(SlowthAppearance.background)
    }

    private func settingsPanelContent(duo: Bool) -> some View {
        NavigationStack {
            settingsLayout(in: CGSize(width: 384, height: 0), section: 2)
                .modifier(InsightsUnderSettings(model: insights, screen: insightsScreen, settingsTitle: sectionTitle(2),
                                                backLabel: sectionTitle(2)) { EmptyView() })
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { selectedSection = 0 } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel(String(localized: "Close", table: "Interface"))
                        .accessibilityIdentifier(duo ? "duo.settings.close" : "ipad.settings.close")
                        .keyboardShortcut(.cancelAction)
                    }
                }
        }
        .tint(.accentColor)
    }

    private func settingsPanel(duo: Bool, availableHeight: CGFloat) -> some View {
        settingsPanelContent(duo: duo)
        .frame(width: 384)
        .frame(maxHeight: duo ? max(0, availableHeight - 80) : 600)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 8)
        .padding(16)
        .padding(.top, 48)
        .accessibilityAddTraits(.isModal)
    }

    private func padColumn(_ section: Int, duo: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                sectionLabel(section)
                Spacer()
                if section == 1 { webAppsEditButton }
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            settingsLayout(in: CGSize(width: 600, height: 0), section: section, hasFeatureHeader: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier((duo ? "duo." : "ipad.") + (section == 0 ? "apps.column" : "safari.column"))
    }

    private func sectionNavigation(_ section: Int) -> some View {
        NavigationStack {
            GeometryReader { geometry in
                if section == 2 {
                    settingsLayout(in: geometry.size, section: section)
                        .modifier(InsightsUnderSettings(model: insights, screen: insightsScreen, settingsTitle: "",
                                                        backLabel: sectionTitle(2)) { sectionLabel(section) })
                } else {
                    settingsLayout(in: geometry.size, section: section)
                        .navigationTitle("")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                sectionToolbar(section)
            }
        }
        .environment(\.horizontalSizeClass, horizontalSizeClass)
    }

    private func sectionTitle(_ section: Int) -> String {
        section == 0 ? String(localized: "Apps", table: "Interface")
            : section == 1 ? String(localized: "Web apps", table: "WebApps") : String(localized: "Settings", table: "Interface")
    }

    private func sectionLabel(_ section: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "leaf.fill").foregroundStyle(SlowthAppearance.sage)
            Text(sectionTitle(section)).foregroundStyle(.primary)
        }
        .font(.headline)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var webAppsEditButton: some View {
        if #available(iOS 18.4, *) {
            EditButton()
                .environment(\.editMode, $webAppEditMode)
                .accessibilityIdentifier("webapps.edit")
        }
    }

    @ToolbarContentBuilder
    private func sectionToolbar(_ section: Int) -> some ToolbarContent {
        if section == 1 {
            ToolbarItem(placement: .navigationBarTrailing) { webAppsEditButton }
        }
        // In Settings `InsightsUnderSettings` shows the label or the back button.
        if section != 2 {
            if #available(iOS 26.0, *) {
                ToolbarItem(placement: .navigationBarLeading) { sectionLabel(section) }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .navigationBarLeading) { sectionLabel(section) }
            }
        }
    }

    private var previewingRest: Bool {
        #if DEBUG && targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--preview-rest")
        #else
        false
        #endif
    }

    @ViewBuilder
    private func settingsLayout(in size: CGSize, section: Int, hasFeatureHeader: Bool = false) -> some View {
        if section == 1 {
            WebAppsLauncher(editMode: $webAppEditMode, showsHelpCards: !(isDuo && hasFeatureHeader), showHelp: { webHelp = $0 },
                            showSettings: { webAppSettingsService = $0 })
                .background(SlowthAppearance.background)
        } else {
            settingsForm(in: size, section: section, hasFeatureHeader: hasFeatureHeader)
        }
    }

    private func settingsForm(in size: CGSize, section: Int, hasFeatureHeader: Bool) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
            Form {
                Group {
                if section == 0 {
                    strictModeBanner
                    if (isPad || isDuo) && !hasFeatureHeader { heroSection }
                    #if canImport(FamilyControls)
                    #if DEBUG && targetEnvironment(simulator)
                    if ScreenshotPresentation.activeProtection {
                        screenshotProtectionSection(showsHelp: !(isDuo && hasFeatureHeader))
                    } else if !needsAppSetup || previewingRest {
                        realtimeShieldSection(showsHelp: !(isDuo && hasFeatureHeader))
                    } else {
                        screenTimeAccessSection
                    }
                    #else
                    if !needsAppSetup || previewingRest {
                        realtimeShieldSection(showsHelp: !(isDuo && hasFeatureHeader))
                    } else {
                        screenTimeAccessSection
                    }
                    #endif
                    #endif
                } else {
                    strictModeBanner
                    if FeatureFlags.insightsEnabled {
                        InsightsSettingsCard(model: insights) { insightsScreen.isOpen = true }
                    }
                    AppIconSection()
                    PauseDurationSettings(strict: disabledByStrict)
                        .disabled(state.groupSelectionRestSeconds > 0)
                    WebLevelSettingsSection()
                    strictModeSection
                        .disabled(state.groupSelectionRestSeconds > 0)
                    #if canImport(FamilyControls)
                    if #unavailable(iOS 26.5) {
                        Section {
                            ShieldNotificationPermissionView()
                        } header: {
                            Text(String(localized: "Notifications", table: "Interface"))
                        }
                    }
                    #endif
                    if #unavailable(iOS 18.4) {
                        // No Web apps here: Safari setup stays in Settings.
                        Section {
                            Button { webHelp = .safariExtension } label: {
                                Label(String(localized: "Enable in Safari"), systemImage: "safari")
                            }
                        } header: {
                            Text(verbatim: "Safari")
                        }
                        SafariSiteSettingsSections(state: state, expandedService: $expandedSafariService)
                    }
                    SettingsAdvancedSection(state: state)
                    aboutSection
                    #if DEBUG
                    if debugModeEnabled {
                        debugSection
                            .disabled(state.groupSelectionRestSeconds > 0)
                    }
                    #endif
                }
                }
                .listRowBackground(SlowthAppearance.card)
            }
            .scrollContentBackground(.hidden)
            .serviceFormSpacing(compact: !((isPad || isDuo) && section == 2))
            .environment(\.defaultMinListRowHeight, 48)
            .accessibilityIdentifier(section == 0 ? "mainSettingsForm" : "appSettingsForm")
            .onChange(of: appsScrollRequest) { _ in
                if section == 0, let target = appsScrollTarget { proxy.scrollTo(target, anchor: .center) }
            }
            .onAppear {
                if section == 0, let target = appsScrollTarget { proxy.scrollTo(target, anchor: .center) }
            }
            #if DEBUG && targetEnvironment(simulator)
            .task {
                let arguments = ProcessInfo.processInfo.arguments
                if section == 2, arguments.contains("--preview-settings-bottom") {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    proxy.scrollTo("settings.about", anchor: .bottom)
                    return
                }
                guard ScreenshotPresentation.activeProtection, section == 0 else { return }
                let target = arguments.contains("--screenshot-app-detail") ? screenshotExpandedApp :
                    (arguments.contains("--screenshot-scroll-service") ? expandedService : nil)
                if let target {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    proxy.scrollTo(target, anchor: .top)
                }
            }
            #endif
            }
        }
        // The same navigation at every window width, including iPad Split View.
        .frame(maxWidth: size.width >= 700 ? 680 : .infinity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SlowthAppearance.background)
    }

    private func serviceCard<Content: View>(
        _ id: String, title: String, summary: String,
        isConfigured: Bool = true, onChoose: (() -> Void)? = nil, selectionHint: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        Section {
            Group {
                if let rest = pendingRests.first(where: { id == "apps." + $0.target }) {
                    Button {
                        // Refresh before opening: an elapsed or superseded cycle must not reappear.
                        guard presentationIsIdle else { return }
                        if previewingRest { restToShow = rest; return }
                        guard let refreshed = try? IOSPauseCoordinator.openRests() else { return }
                        pendingRests = refreshed
                        restToShow = refreshed.first { $0.id == rest.id }
                    } label: {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            let seconds = Int(ceil(rest.remaining(IOSPauseCoordinator.restClock())))
                            let countdown = Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
                            HStack(spacing: 12) {
                                serviceLabel(id, title: title,
                                    summary: String(format: String(localized: "Unavailable for %@", table: "Interface"), countdown),
                                    isConfigured: true)
                                    .monospacedDigit()
                                Spacer(minLength: 0)
                                Image(systemName: "lock.fill")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("rest." + rest.target)
                } else if !isConfigured, let onChoose {
                    Button(action: onChoose) {
                        HStack {
                            serviceLabel(id, title: title,
                                         summary: selectionHint ?? String(localized: "Choose an app", table: "Interface"),
                                         isConfigured: false)
                            Spacer()
                            Image(systemName: "plus.circle")
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    DisclosureGroup(isExpanded: Binding(
                        get: { ((isPad || isDuo) && id.hasPrefix("safari.") ? expandedSafariService : expandedService) == id },
                        set: { value in
                            if (isPad || isDuo) && id.hasPrefix("safari.") { expandedSafariService = value ? id : nil }
                            else { expandedService = value ? id : nil }
                        }
                    )) {
                        content()
                            #if canImport(FamilyControls)
                            .disabled(id.hasPrefix("apps.") && !FamilyControlsAuth.isAuthorized(familyControlsAuthorization.authorizationStatus))
                            #endif
                    } label: {
                        serviceLabel(id, title: title, summary: summary, isConfigured: true)
                    }
                }
            }
            .padding(.vertical, 3)
            .accessibilityIdentifier("service." + id)
            .id(id)
        }
    }

    private func serviceLabel(_ id: String, title: String, summary: String, isConfigured: Bool) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(isConfigured ? .primary : .secondary)
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } icon: {
            Image("Service-" + String(id.split(separator: ".").last ?? ""))
                .resizable()
                .renderingMode(.original)
                .scaledToFit()
                .frame(width: 34, height: 34)
                .saturation(isConfigured ? 1 : 0)
                .opacity(isConfigured ? 1 : 0.45)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    private func restrictionSummary(_ labels: [String]) -> String {
        labels.isEmpty ? String(localized: "Off") : labels.joined(separator: " · ")
    }

    private var disabledByStrict: Bool { state.snapshot.isStrictModeActive }

    private var isReadyForReview: Bool {
        guard webAppsRouter.service == nil, selectedSection != 1, restToShow == nil, welcomeHandled, !showWelcome, !welcomeDismissing, !pendingWelcomeSafari, !pendingRecordingPrompt,
              state.lastError == nil, !state.refreshing,
              webAppSettingsService == nil, webHelp == nil, !showAbout, !showAppsPrivacy, !showSupportSheet, !showRealtimeBlockingBeta,
              !showRealtimeRecordingPrompt, !showPauseOnlyPrompt, !showStrictModeConfirmation else { return false }
        #if canImport(FamilyControls)
        guard !isAuthorizingFamilyControls, !showGroupedPicker, !showYouTubePicker, appRemoval == nil else { return false }
        #endif
        return true
    }

    #if canImport(FamilyControls)
    private func navigationSelections() -> [String: Data] {
        let state = SharedStore.snapshot()
        return Dictionary(uniqueKeysWithValues: IOSPauseCoordinator.apps.compactMap { target in
            IOSPauseCoordinator.selection(target, state: state).map { (target, $0) }
        })
    }

    private func presentRealtimeRecordingPromptIfRequested() {
        let active = UIApplication.shared.applicationState == .active
        if shieldPrompt.receive(isActive: active, consume: {
            var token: Data?
            guard SharedStore.consumeRealtimeRecordingPromptRequest(target: &$0,
                navigationToken: &token) else { return false }
            if GroupedApps.isEnabled { $0 = "apps"; recordingPromptChoice = nil; return true }
            recordingPromptChoice = nil
            var routeSource = "token"
            if $0 == nil, let token {
                let selections = navigationSelections()
                $0 = ShieldNavigationBindings.target(for: token, selections: selections, defaults: AppGroup.defaults)
                routeSource = $0 == nil ? "unknown" : "manual"
                if $0 == nil {
                    recordingPromptChoice = .init(token: token, selections: selections)
                }
            }
            let callback = token.flatMap { try? JSONDecoder().decode(ApplicationToken.self, from: $0) }
            PauseOnlyApps.recordRouting("handoff", token: callback, target: $0, source: routeSource)
            return true
        }) {
            state.reload()
            selectedSection = 0
            dismissSheetsForIncomingRoute()
            webAppsRouter.dismissForNativePrompt()
        }
        guard active, webAppsRouter.service == nil, webAppsRouter.pending == nil,
              presentationIsIdle, pendingRecordingPrompt else { return }
        let rests = try? openRests()
        guard let destination = shieldPrompt.take(isActive: active, isIdle: presentationIsIdle,
                                                   rests: rests, isPauseOnly: PauseOnlyApps.contains) else { return }
        switch destination {
        case .rest(let rest): restToShow = rest
        case .pause(let target):
            recordingPromptPauseTarget = target
            showPauseOnlyPrompt = true
        case .recording(let target):
            recordingPromptPauseTarget = target
            showRealtimeRecordingPrompt = true
        }
    }

    private func openBroadcastIfRequested() {
        guard webAppsRouter.takeBroadcastRequest() else { return }
        state.reload()
        selectedSection = 0
        selectedDuoSection = 0
        dismissSheetsForIncomingRoute()
        state.lastError = nil
        appsScrollTarget = "broadcast"
        appsScrollRequest = UUID()
        BroadcastAutoLaunch.request()
    }

    private func dismissSheetsForIncomingRoute() {
        pendingWelcomeSafari = false
        let hasSheet = restToShow != nil || showWelcome || showRealtimeRecordingPrompt ||
            showPauseOnlyPrompt || webAppSettingsService != nil || webHelp != nil || showAbout || showAppsPrivacy ||
            showSupportSheet || showRealtimeBlockingBeta || showGroupedPicker || showYouTubePicker || appRemoval != nil
        if hasSheet { shieldPrompt.beginDismissal() }
        restToShow = nil
        closeWelcome()
        showRealtimeRecordingPrompt = false
        showPauseOnlyPrompt = false
        webAppSettingsService = nil
        webHelp = nil
        showAbout = false
        showAppsPrivacy = false
        showSupportSheet = false
        showRealtimeBlockingBeta = false
        showGroupedPicker = false
        showYouTubePicker = false
        appRemoval = nil
        showStrictModeConfirmation = false
    }

    private func considerAutomaticWelcome() {
        guard appsScrollTarget != "broadcast", webAppsRouter.service == nil, webAppsRouter.pending == nil, selectedSection != 1, !welcomeHandled, !ScreenshotPresentation.activeProtection else { return }
        if IOSWelcomeEligibility.isConfigured() {
            welcomeHandled = true
        } else if !pendingRecordingPrompt && !showRealtimeRecordingPrompt && presentationIsIdle {
            openWelcome()
        }
    }

    private func openWelcome() {
        guard presentationIsIdle, !pendingRecordingPrompt else { return }
        welcomeHandled = true
        welcomeSession = UUID()
        webAppsRouter.setPresentationReady(false)
        showWelcome = true
    }
    #endif

    private func closeWelcome() {
        guard showWelcome else { return }
        welcomeDismissing = true
        showWelcome = false
    }

    private func dismissPromptsForWebApp() {
        guard webAppsRouter.pending != nil else { return }
        let hasPrompt = showWelcome || restToShow != nil || showRealtimeRecordingPrompt ||
            showPauseOnlyPrompt || showRealtimeBlockingBeta || webAppSettingsService != nil || webHelp != nil
        guard hasPrompt else { return }
        // Keep the browser queued until onDismiss, not just until the bindings
        // become false: UIKit is still dismissing the current presentation.
        webAppsRouter.setPresentationReady(false)
        shieldPrompt.beginDismissal()
        webAppSettingsService = nil
        webHelp = nil
        pendingWelcomeSafari = false
        closeWelcome()
        restToShow = nil
        showRealtimeRecordingPrompt = false
        showPauseOnlyPrompt = false
        showRealtimeBlockingBeta = false
    }

    private var presentationIsIdle: Bool {
        guard !webAppsRouter.isDismissing, !shieldPrompt.waitingForDismissal, restToShow == nil, !showWelcome, !welcomeDismissing, webAppSettingsService == nil, webHelp == nil, !showAbout, !showAppsPrivacy,
              !showSupportSheet, !showRealtimeBlockingBeta, !showRealtimeRecordingPrompt, !showPauseOnlyPrompt,
              !showStrictModeConfirmation, state.lastError == nil else { return false }
        #if canImport(FamilyControls)
        guard !isAuthorizingFamilyControls, !showGroupedPicker, !showYouTubePicker, appRemoval == nil else { return false }
        #endif
        return true
    }

    private func presentRestIfNeeded() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview-rest") { return }
        #endif
        guard UIApplication.shared.applicationState == .active else { return }
        let rests = (try? openRests()) ?? []
        pendingRests = rests
        if let shown = restToShow {
            restToShow = restPresentation.refreshedRest(shown, activeRests: rests)
            if let current = restToShow, visibleRestID == current.id { restPresentation.acknowledge(current) }
        } else if webAppsRouter.service == nil, webAppsRouter.pending == nil,
                  !pendingRecordingPrompt, presentationIsIdle, let rest = rests.first(where: { restPresentation.shouldPresent($0) }) {
            restToShow = rest
            if rest.requestedOrder != nil { selectedSection = 0 }
            expandedService = nil
            appsScrollTarget = "apps." + rest.target
            appsScrollRequest = UUID()
        }
    }

    private func finishSheetDismissal() {
        shieldPrompt.finishDismissal()
        webAppsRouter.setPresentationReady(presentationIsIdle)
        guard webAppsRouter.service == nil, webAppsRouter.pending == nil else { return }
        #if canImport(FamilyControls)
        presentRealtimeRecordingPromptIfRequested()
        #endif
        guard UIApplication.shared.applicationState == .active, presentationIsIdle, !pendingRecordingPrompt else { return }
        if let rest = (try? openRests())?.first(where: { restPresentation.shouldPresent($0) }) {
            restToShow = rest
        } else if pendingWelcomeSafari {
            pendingWelcomeSafari = false
            selectedSection = 1
            webHelp = .safariExtension
        }
    }

    #if canImport(FamilyControls)
    private func chooseSoftYouTube() {
        guard !isAuthorizingFamilyControls else { return }
        Task { @MainActor in
            if !FamilyControlsAuth.isAuthorized(familyControlsAuthorization.authorizationStatus) {
                isAuthorizingFamilyControls = true
                let authorized = await state.requestFamilyControlsAuthorization()
                isAuthorizingFamilyControls = false
                guard authorized else { return }
            }
            youtubeSelection = decodedSelection(state.snapshot.youtubeSelectionData)
            showYouTubePicker = true
        }
    }

    private func openIconProbe() {
        #if DEBUG
        showFamilyIconProbe = true
        #endif
    }

    /// One empty state until protection is set up: no Screen Time access yet,
    /// or access without a single app (and no recording to stop).
    private var needsAppSetup: Bool {
        guard FamilyControlsAuth.isAuthorized(familyControlsAuthorization.authorizationStatus) else { return true }
        return !(GroupedApps.isEnabled && GroupedApps.selection != nil) && !state.snapshot.broadcastActive
    }

    private var screenTimeAccessSection: some View {
        Section {
            VStack(spacing: 10) {
                // The icon the user picked in Settings, original by default.
                Image((UIApplication.shared.alternateIconName ?? "AppIcon") + "Preview")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .accessibilityHidden(true)
                Text(String(localized: "Block Shorts and Reels in apps", table: "Interface"))
                    .font(.title2.bold())
                    .padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
                Text(String(localized: "Slowth keeps YouTube and Instagram open, and blocks only short videos and Stories.", table: "Interface"))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: openWelcome) {
                    Text(String(localized: "Set up app protection", table: "Interface"))
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .padding(.top, 10)
                .accessibilityIdentifier("welcome.setup")
                Button(action: openSafariInstead) {
                    Text(String(localized: "Use Safari instead", table: "Interface"))
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("apps.useSafari")
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 16)
            .padding(.bottom, 4)
            .id("broadcast")
        } footer: {
            if !FamilyControlsAuth.isAuthorized(familyControlsAuthorization.authorizationStatus) {
                Text(String(localized: "Needs Screen Time access. Nothing leaves your device.", table: "Interface"))
            }
        }
    }

    /// Same destination as the welcome sheet's Safari button, without the sheet.
    private func openSafariInstead() {
        if #available(iOS 18.4, *) {
            selectedSection = 1
            selectedDuoSection = 1
        }
        webHelp = .safariExtension
    }

    #if DEBUG && targetEnvironment(simulator)
    @ViewBuilder
    private func screenshotProtectionSection(showsHelp: Bool) -> some View {
        if !ProcessInfo.processInfo.arguments.contains("--screenshot-empty-apps") {
            if showsHelp { appsHelpSection }
            Section {
                RecordingPauseCard {
                    AppRecordingCard(
                        preferredExtensionBundleID: state.broadcastExtensionBundleID,
                        isRecording: ScreenshotPresentation.recordingActive,
                        showsPause: true,
                        detectionRestSeconds: ProcessInfo.processInfo.arguments.contains("--screenshot-detection-rest") ? 12 : 0
                    )
                }
                .allowsHitTesting(false)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--screenshot-empty-apps") {
            GroupedAppSelectionSection(state: state, tokens: [], removal: .constant(nil), onChoose: {})
        } else {
            Section {
                ForEach($screenshotApps, id: \.token) { $app in
                    AppBlockingDisclosure(settings: $app, expandedToken: $screenshotExpandedApp,
                        strict: state.snapshot.isStrictModeActive, restSeconds: state.groupSelectionRestSeconds) { rules in
                        HStack(spacing: 12) {
                            // Simulator screenshot rows cannot resolve Family Controls tokens.
                            Image("Service-" + app.token.lowercased())
                                .resizable()
                                .renderingMode(.original)
                                .scaledToFit()
                                .frame(width: 34, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .accessibilityHidden(true)
                            AppBlockingSummaryRow(title: Text(app.token), rules: rules)
                        }
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    }
                    .id(app.token)
                }
                Text(String(localized: "Edit apps", table: "Interface"))
                    .foregroundStyle(SlowthAppearance.sage)
            } header: { Text(String(localized: "Selected apps", table: "Interface")) }
        }
    }
    #endif

    private var selectedAppTokens: [ApplicationToken] { GroupedApps.orderedTokens }

    @ViewBuilder
    private func realtimeShieldSection(showsHelp: Bool) -> some View {
        let tokens = selectedAppTokens
        let configured = GroupedApps.isEnabled && GroupedApps.selection != nil
        if configured && showsHelp { appsHelpSection }
        if configured && !notificationOfferHandled {
            if #unavailable(iOS 26.5) {
                Section { ShieldNotificationPermissionView(isInitialOffer: true) }
            }
        }
        // A running recording can always be stopped, even after the last binding
        // is removed. All other recording/pause UI belongs after app selection.
        if configured || state.snapshot.broadcastActive {
            Section {
                RecordingPauseCard {
                    AppRecordingCard(
                        preferredExtensionBundleID: state.broadcastExtensionBundleID,
                        isRecording: state.snapshot.broadcastActive,
                        showsPause: configured && !IOSPauseCoordinator.strictModeBlocksPauses(state.snapshot),
                        detectionRestSeconds: state.groupSelectionRestSeconds
                    )
                }
                .id("broadcast")
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        GroupedAppSelectionSection(state: state, tokens: tokens, removal: $appRemoval) {
            state.lastError = nil
            showGroupedPicker = true
        }
        .id(configured || state.snapshot.broadcastActive ? "selectedApps" : "broadcast")
    }

    private func decodedSelection(_ data: Data?) -> FamilyActivitySelection {
        guard let data, let decoded = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else {
            return FamilyActivitySelection()
        }
        return decoded
    }

    #endif

    private var strictModeSection: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Toggle(isOn: Binding(
                    get: { state.snapshot.isStrictModeActive },
                    set: { newValue in
                        if newValue { showStrictModeConfirmation = true }
                        else { state.setStrictMode(false) }
                    }
                )) {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(localized: "Strict mode", table: "Interface"))
                            if state.snapshot.canCancelStrictMode(at: context.date),
                               let deadline = state.snapshot.strictModeCancellationUntil {
                                HStack {
                                    Text(String(localized: "Cancel"))
                                    Text(deadline, style: .timer).monospacedDigit()
                                }.font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: "lock")
                            .foregroundStyle(SlowthAppearance.pause)
                    }
                }
                .tint(isPad ? .green : SlowthAppearance.sage)
                .disabled(disabledByStrict && !state.snapshot.canCancelStrictMode(at: context.date))
            }
            Toggle(String(localized: "Allow pauses", table: "Interface"), isOn: Binding(
                get: { SharedStore.pausesAllowedInStrictMode },
                set: { state.setPausesAllowedInStrictMode($0) }
            ))
            .tint(isPad ? .green : SlowthAppearance.sage)
            .disabled(disabledByStrict && !SharedStore.pausesAllowedInStrictMode)
        } header: {
            Text(String(localized: "Strict mode", table: "Interface"))
        } footer: {
            Text(String(localized: "Locks your restrictions for 24 hours. You can undo it in the first minute.", table: "Interface"))
        }
    }

    /// Shown on Apps and Settings while Strict mode holds the lock.
    @ViewBuilder
    private var strictModeBanner: some View {
        if disabledByStrict, let until = state.snapshot.strictModeUntil {
            Section {
                StrictModeBanner(until: until)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }
    }

    private var heroSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                Group {
                    if isDuo {
                        HStack(spacing: 12) { featureCards(compact: true) }
                            .frame(width: 720)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        HStack(spacing: 12) { featureCards(compact: false) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private func featureCards(compact: Bool, flexible: Bool = false, includeSupport: Bool = true) -> some View {
        howItWorksFeatureCard(compact: compact, flexible: flexible)
        if includeSupport && FeatureFlags.tipsEnabled {
            IOSFeatureCard(
                title: String(localized: "Support"),
                subtitle: String(localized: "Tip the developer"),
                icon: "heart.fill",
                gradient: [Color(red: 0.95, green: 0.42, blue: 0.55),
                           Color(red: 0.85, green: 0.20, blue: 0.45)],
                action: { showSupportSheet = true }, compact: compact
            )
            .accessibilityIdentifier("support.card")
        }
    }


    private func howItWorksFeatureCard(compact: Bool = false, flexible: Bool = true) -> some View {
        IOSFeatureCard(
            title: String(localized: "How it works"),
            subtitle: String(localized: "What Slowth does for you"),
            icon: "sparkles",
            gradient: [Color(red: 0.36, green: 0.46, blue: 0.95),
                       Color(red: 0.55, green: 0.32, blue: 0.86)],
            action: { showAbout = true }, compact: compact, flexible: flexible
        )
    }

    private func safetyFeatureCard(compact: Bool = false) -> some View {
        IOSFeatureCard(
            title: String(localized: "Safety", table: "Interface"),
            subtitle: String(localized: "What happens to screen images"),
            icon: "hand.raised.fill",
            gradient: [Color(red: 0.12, green: 0.65, blue: 0.57),
                       Color(red: 0.08, green: 0.43, blue: 0.49)],
            action: { showAppsPrivacy = true }, compact: compact, flexible: true
        )
        .accessibilityIdentifier("apps.help.privacy")
    }

    private var appsHelpSection: some View {
        Section {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            layout {
                howItWorksFeatureCard()
                    .accessibilityIdentifier("apps.help.guide")
                safetyFeatureCard()
            }
            .padding(.vertical, 12)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    private var aboutSection: some View {
        Section {
            Button { showAppsPrivacy = true } label: {
                settingsLinkRow(String(localized: "Privacy & screen recording", table: "Interface"))
            }
            .tint(.primary)
            .accessibilityIdentifier("settings.privacy")
            Link(destination: feedbackURL) {
                settingsLinkRow(String(localized: "Send feedback"))
            }
            .tint(.primary)
            .accessibilityIdentifier("settings.feedback")
            if FeatureFlags.tipsEnabled {
                Button { showSupportSheet = true } label: {
                    settingsLinkRow(String(localized: "Support Slowth"), accent: "heart.fill")
                }
                .tint(.primary)
                .accessibilityIdentifier("support.card")
            }
        } header: {
            Text(String(localized: "About", table: "Interface"))
        } footer: {
            VStack(spacing: 4) {
                #if DEBUG
                Button(action: appVersionTapped) {
                    Text(verbatim: "Slowth " + appVersion)
                }
                .buttonStyle(.plain)
                if let evidence = BuildProvenance.current {
                    Link(destination: evidence.runURL) {
                        Text(verbatim: "CI · \(evidence.shortCommit)")
                    }
                }
                #else
                Text(verbatim: "Slowth " + appVersion)
                #endif
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
        }
        .id("settings.about")
    }

    private func settingsLinkRow(_ title: String, accent: String? = nil) -> some View {
        HStack {
            Text(title).foregroundStyle(.primary)
            Spacer()
            if let accent {
                Image(systemName: accent)
                    .foregroundStyle(Color(red: 0.85, green: 0.20, blue: 0.45))
                    .accessibilityHidden(true)
            }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    #if DEBUG
    private var debugSection: some View {
        DebugIOSSection(state: state, debugModeEnabled: $debugModeEnabled, isReadyForReview: isReadyForReview)
    }

    private func appVersionTapped() {
        guard !debugModeEnabled else { return }
        versionTapCount += 1
        guard versionTapCount >= DebugMode.requiredVersionTapCount else { return }
        versionTapCount = 0
        debugModeEnabled = true
    }

    #endif
    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        return "v\(v) (\(b))"
    }

    private var deviceInfo: String {
        DeviceModel.feedbackLine(hasHinge: hasDeviceHinge)
    }

    private var feedbackURL: URL {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = "denis@malina.page"
        components.queryItems = [
            URLQueryItem(name: "subject", value: String(localized: "Slowth feedback")),
            URLQueryItem(name: "body", value: String(localized: "\n\n(Helps me debug — delete if you'd rather not share.)\n\(appVersion)\n\(deviceInfo)"))
        ]
        return components.url!
    }

    private var realtimeBlockingFeedbackURL: URL {
        Self.mailURL(
            subject: String(localized: "Slowth — In-app blocking feedback"),
            body: String(localized: """
            Tell me what happened:


            App and device details (you can delete these if you'd rather not share):
            \(appVersion)
            \(deviceInfo)
            """)
        )
    }

    private static func mailURL(subject: String, body: String) -> URL {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = "denis@malina.page"
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body)
        ]
        return components.url!
    }


}

private struct SupportSheet: View {
    @ObservedObject var tipStore: TipStore
    @Environment(\.dismiss) private var dismiss
    @State private var showThanks = false
    @State private var failedAttempts = 0
    @State private var isRetrying = false

    private static let maxAttempts = 5
    private static let retryCooldown: Duration = .seconds(2)

    private func loadProducts() async {
        await tipStore.loadProducts()
        if tipStore.products.isEmpty {
            failedAttempts += 1
        }
    }

    private func retryTapped() {
        guard !isRetrying, failedAttempts < Self.maxAttempts else { return }
        isRetrying = true
        Task {
            await loadProducts()
            try? await Task.sleep(for: Self.retryCooldown)
            isRetrying = false
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !tipStore.products.isEmpty {
                        HStack(spacing: 12) {
                            Image(systemName: "heart.fill")
                                .font(.title)
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(
                                    LinearGradient(
                                        colors: [Color(red: 0.95, green: 0.42, blue: 0.55),
                                                 Color(red: 0.85, green: 0.20, blue: 0.45)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing
                                    ),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                            VStack(alignment: .leading) {
                                Text(String(localized: "Support Slowth"))
                                    .font(.title3.weight(.semibold))
                                Text(String(localized: "Doesn't unlock anything. Just a way to say thanks."))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if tipStore.isLoadingProducts && tipStore.products.isEmpty {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    } else if tipStore.products.isEmpty {
                        VStack(spacing: 10) {
                            if failedAttempts >= Self.maxAttempts {
                                Text(String(localized: "Looks like this is broken for now"))
                                    .font(.subheadline.weight(.semibold))
                                Text(String(localized: "We'll fix it soon — come back later."))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            } else {
                                Text(String(localized: "Oops... try again later"))
                                    .font(.subheadline.weight(.semibold))
                                Text(String(localized: "Something broke. Even for a sloth, this is slow."))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                Button {
                                    retryTapped()
                                } label: {
                                    if isRetrying {
                                        ProgressView()
                                    } else {
                                        Text(String(localized: "Reload"))
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(isRetrying)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        VStack(spacing: 12) {
                            ForEach(tipStore.products) { product in
                                TipRow(
                                    product: product,
                                    isPurchasing: tipStore.purchasingProductID == product.id,
                                    action: { Task { await tipStore.purchase(product) } }
                                )
                            }
                        }
                    }

                    if showThanks {
                        Label(String(localized: "Thanks! It really helps."), systemImage: "heart.fill")
                            .foregroundStyle(.pink)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }

                    if !tipStore.history.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(String(localized: "Your support"))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                            VStack(spacing: 8) {
                                ForEach(tipStore.history) { entry in
                                    TipHistoryRow(
                                        productID: entry.productID,
                                        displayName: tipStore.displayName(for: entry.productID),
                                        date: entry.date
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle(String(localized: "Support"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Done")) { dismiss() }
                }
            }
        }
        .task {
            await loadProducts()
        }
        .onChange(of: tipStore.lastPurchasedProductID) { newValue in
            guard newValue != nil else { return }
            withAnimation { showThanks = true }
            tipStore.lastPurchasedProductID = nil
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                withAnimation { showThanks = false }
            }
        }
        .alert(String(localized: "Heads up"),
               isPresented: Binding(
                get: { tipStore.lastError != nil },
                set: { if !$0 { tipStore.lastError = nil } })) {
            Button(String(localized: "OK"), role: .cancel) { tipStore.lastError = nil }
        } message: {
            Text(tipStore.lastError ?? "")
        }
    }
}

private func tipEmoji(for productID: String) -> String {
    switch productID {
    case TipStore.TipProductID.coffee.rawValue: return "☕️"
    case TipStore.TipProductID.beans.rawValue: return "🫘"
    default: return "🏔️"
    }
}

private struct TipRow: View {
    let product: Product
    let isPurchasing: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(tipEmoji(for: product.id))
                .font(.system(size: 32))
            VStack(alignment: .leading, spacing: 2) {
                Text(product.displayName)
                    .font(.subheadline.weight(.semibold))
                Text(product.description)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: action) {
                if isPurchasing {
                    ProgressView().controlSize(.small)
                } else {
                    Text(product.displayPrice)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isPurchasing)
        }
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct TipHistoryRow: View {
    let productID: String
    let displayName: String
    let date: Date

    var body: some View {
        HStack(spacing: 10) {
            Text(tipEmoji(for: productID))
                .font(.body)
            Text(displayName)
                .font(.footnote)
            Spacer()
            Text(date.formatted(.dateTime.year().month(.abbreviated).day().locale(L10n.locale)))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}


#endif

#if os(iOS)
private struct DetectionRestSheet: View {
    let rest: IOSDetectionRest
    var isCompact = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var compactDetent: PresentationDetent = .height(560)
    @State private var selectedDetent: PresentationDetent = .height(560)
    @State private var contentAllowed = false

    var body: some View {
        sheetContent
            .tint(SlowthAppearance.sage)
            .presentationDragIndicator(.visible)
            .accessibilityAction(.escape) { dismiss() }
    }

    @ViewBuilder
    private var sheetContent: some View {
        if isCompact {
            if dynamicTypeSize.isAccessibilitySize {
                scrollContent.presentationDetents([.large])
            } else {
                scrollContent.presentationDetents([compactDetent, .large], selection: $selectedDetent)
            }
        } else {
            scrollContent
        }
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack {
                    Text(String(localized: "Pause", table: "Interface"))
                        .font(.headline)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .background(.quaternary, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(String(localized: "Close", table: "Interface"))
                    .accessibilityIdentifier("rest.close")
                }

                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    VStack(spacing: 20) {
                        if !contentAllowed {
                            DetectionRestCountdown(target: rest.target,
                                remaining: rest.remaining(IOSPauseCoordinator.restClock()), duration: rest.effectiveDuration)
                        }

                        if !contentAllowed && !(ScreenshotPresentation.activeProtection
                             ? ScreenshotPresentation.recordingActive : SharedStore.snapshot().broadcastActive) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(String(localized: "Screen recording is off", table: "Interface"))
                                    .font(.headline)
                                Text(String(localized: "During recording, content rules apply separately to each app. Without recording, apps are blocked unless soft blocking is enabled. Allow content temporarily opens the whole group.", table: "Interface"))
                                    .font(.footnote).foregroundStyle(.secondary)
                                HStack {
                                    Text(AppLocalization.string("Start monitoring"))
                                    Spacer()
                                    RecordingToolbarButton(preferredExtensionBundleID: (Bundle.main.bundleIdentifier ?? "") + ".Broadcast")
                                }
                            }
                            .padding(16)
                            .background(SlowthAppearance.card, in: RoundedRectangle(cornerRadius: 18))
                        }
                    }
                }

                PausePanel(safari: false, preferredTarget: rest.target, embedded: true,
                           restContext: true)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .onPreferenceChange(MonitoringPausePresentationKey.self) { contentAllowed = $0 }
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 28)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                let followsContent = selectedDetent == compactDetent
                let next = PresentationDetent.height(max(280, height))
                compactDetent = next
                if followsContent { selectedDetent = next }
            }
        }
        .background(SlowthAppearance.background)
    }
}

#endif

#if DEBUG && os(iOS)
private extension ContentView {
    init(previewSection: Int) {
        openRests = { [] }
        _state = StateObject(wrappedValue: AppState(previewSnapshot: .defaultState))
        _selectedSection = State(initialValue: previewSection)
        _selectedDuoSection = State(initialValue: previewSection)
    }

    // Render the real layout without the host's automatic onboarding and shield prompts.
    var previewLayout: some View {
        GeometryReader { geometry in
            adaptiveLayout(in: geometry.size)
        }
        .tint(SlowthAppearance.sage)
        .allowsHitTesting(false)
    }

}

#Preview("Apps · iPhone") {
    ContentView(previewSection: 0).previewLayout
}
#Preview("Safari · iPhone") {
    ContentView(previewSection: 1).previewLayout
}
#Preview("Settings · iPhone") {
    ContentView(previewSection: 2).previewLayout
}
#Preview("Settings · dark · large text") {
    ContentView(previewSection: 2).previewLayout
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility1)
}
@available(iOS 17.0, macOS 14.0, *)
#Preview("Main · iPad", traits: .fixedLayout(width: 1194, height: 834)) {
    ContentView(previewSection: 0).previewLayout
        .environment(\.horizontalSizeClass, .regular)
}
#Preview("Support · iOS") {
    SupportSheet(tipStore: TipStore())
}
#Preview("Detection rest") {
    DetectionRestSheet(rest: IOSDetectionRest(target: "youtube", started: IOSPauseCoordinator.restClock()))
        .tint(SlowthAppearance.sage)
}
#endif

#if os(iOS) && canImport(FamilyControls)
private struct AppBlockingDisclosure<Token: Hashable & Codable, RowLabel: View>: View {
    @Binding var settings: AppBlockingSettings<Token>
    @Binding var expandedToken: Token?
    let strict: Bool
    let restSeconds: Int
    /// Soft blocking needs one app's usage events; categories can't have it.
    var allowsSoft = true
    /// Only single apps can stay closed as a whole during recording.
    var allowsWhole = true
    var onRemove: (() -> Void)? = nil
    @ViewBuilder let label: (AppBlockingRuleSummary) -> RowLabel

    var body: some View {
        DisclosureGroup(isExpanded: Binding(
            get: { expandedToken == settings.token },
            set: { expandedToken = $0 ? settings.token : nil }
        )) {
            if restSeconds > 0 {
                HStack {
                    Text(String(localized: "Take a short pause", table: "Interface"))
                    Spacer()
                    Text(Duration.seconds(restSeconds).formatted(.time(pattern: .minuteSecond)))
                        .monospacedDigit()
                }
            }
            if allowsWhole {
                Toggle(isOn: Binding(get: { settings.isWhole }, set: { settings.whole = $0 ? true : nil })) {
                    explained(String(localized: "Block the whole app", table: "Interface"),
                              String(localized: "Keep this app closed during recording too. Only a pause opens it.", table: "Interface"))
                }
                .disabled(strict && settings.isWhole)
                .accessibilityIdentifier("apps.rule.whole")
            }
            // The rest only matters while the app can open; saved choices come back with it.
            if !(allowsWhole && settings.isWhole) {
                Toggle(String(localized: "Short videos (Shorts / Reels)", table: "Interface"), isOn: $settings.shortVideos)
                    .disabled(strict && settings.shortVideos)
                    .accessibilityIdentifier("apps.rule.short-videos")
                Toggle(String(localized: "Stories", table: "Interface"), isOn: $settings.stories)
                    .disabled(strict && settings.stories)
                    .accessibilityIdentifier("apps.rule.stories")
                if allowsSoft {
                    Toggle(isOn: $settings.soft) {
                        explained(String(localized: "Soft blocking", table: "Interface"),
                                  String(localized: "Without recording, briefly allow this app after leaving Slowth, then block it again when used.", table: "Interface"))
                    }
                    .disabled(strict && !settings.soft)
                    .accessibilityIdentifier("apps.rule.soft")
                }
            }
            if let onRemove {
                VStack(alignment: .leading, spacing: 4) {
                    // Deliberately quiet: small grey text, and only the text itself is tappable, not the row.
                    Button(String(localized: "Remove…", table: "Interface"), action: onRemove)
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .buttonStyle(.borderless)
                        .disabled(strict)
                        .accessibilityIdentifier("apps.rule.remove")
                    if strict {
                        Text(String(localized: "In Strict mode apps can't be removed.", table: "Interface"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } label: {
            label(AppBlockingRuleSummary(settings: settings))
        }
        .disabled(restSeconds > 0)
    }

    private func explained(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }
}

/// App name with its blocked content as tags; tags move under the name when they don't fit.
private struct AppBlockingSummaryRow<Title: View>: View {
    let title: Title
    let rules: AppBlockingRuleSummary
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                title.lineLimit(1)
                Spacer(minLength: 8)
                rules
            }
            VStack(alignment: .leading, spacing: 6) {
                title
                rules
            }
        }
        .padding(.vertical, 4)
    }
}

private struct AppBlockingRuleSummary: View {
    let shortVideos: Bool
    let stories: Bool
    let soft: Bool
    let whole: Bool
    init<Token>(settings: AppBlockingSettings<Token>) {
        shortVideos = settings.shortVideos; stories = settings.stories; soft = settings.soft
        whole = settings.isWhole
    }
    var body: some View {
        HStack(spacing: 6) {
            if whole {
                RuleTag(String(localized: "Whole app", table: "Interface"), color: SlowthAppearance.blocked)
            } else {
                // A brand-like word everyone recognises; deliberately not translated.
                if shortVideos { RuleTag("Reels", color: SlowthAppearance.sage) }
                if stories { RuleTag(String(localized: "Stories", table: "Interface"), color: SlowthAppearance.sage) }
                if !shortVideos && !stories { RuleTag(String(localized: "Off"), color: .secondary) }
                // Soft lets the app open briefly, so it reads as a mode, not as something blocked.
                if soft { RuleTag(String(localized: "Soft", table: "Interface"), color: SlowthAppearance.pause) }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

private struct RuleTag: View {
    let text: String
    let color: Color
    init(_ text: String, color: Color) { self.text = text; self.color = color }
    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }
}

#endif

#if os(iOS) && canImport(FamilyControls)
struct GroupedAppSelectionSection: View {
    @ObservedObject var state: AppState
    let tokens: [ApplicationToken]
    @Binding var removal: AppRemovalRequest?
    let onChoose: () -> Void
    @State private var expandedToken: ApplicationToken?
    @State private var expandedCategory: ActivityCategoryToken?

    /// Adding tightens protection, so only an unfinished detection rest blocks it.
    private var addDisabled: Bool { state.groupSelectionRestSeconds > 0 }

    var body: some View {
        selectionSection
            .onChange(of: tokens) { selection in
                if let expandedToken, !selection.contains(expandedToken) { self.expandedToken = nil }
            }
    }

    private func requestRemoval(_ token: ApplicationToken) {
        guard !state.snapshot.isStrictModeActive, state.groupSelectionRestSeconds == 0 else { return }
        removal = AppRemovalRequest(token: token)
    }

    /// A plain row that opens Slowth's own Choose apps screen; Screen Time's
    /// picker is one more tap away there.
    private var editAppsButton: some View {
        Button(action: onChoose) {
            HStack {
                Text(String(localized: "Edit apps", table: "Interface"))
                    .foregroundStyle(addDisabled ? Color.secondary : SlowthAppearance.sage)
                Spacer()
                if addDisabled {
                    Text(String(localized: "Pause", table: "Interface"))
                    Text(Duration.seconds(state.groupSelectionRestSeconds).formatted(.time(pattern: .minuteSecond)))
                        .monospacedDigit()
                }
            }
        }
        .disabled(addDisabled)
        .accessibilityIdentifier("apps.group.choose")
    }

    /// Whole categories, shielded as categories: no 50-app limit, and apps
    /// installed later are covered too.
    private var categories: [ActivityCategoryToken] { GroupedApps.orderedCategories }

    private func requestCategoryRemoval(_ token: ActivityCategoryToken) {
        guard !state.snapshot.isStrictModeActive, state.groupSelectionRestSeconds == 0 else { return }
        removal = AppRemovalRequest(category: token)
    }

    @ViewBuilder
    private var selectionSection: some View {
        if GroupedApps.exceedsLimit {
            Section {
                // iOS shields nothing past 50 single apps, so this list protects nothing
                // until it's shorter or replaced by categories in the picker.
                ApplicationLimitBanner(count: tokens.count)
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                editAppsButton
                ForEach(tokens, id: \.self) { token in
                    Label(token).labelStyle(.titleAndIcon)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !state.snapshot.isStrictModeActive {
                                Button(String(localized: "Remove…", table: "Interface")) { requestRemoval(token) }
                                    .tint(.gray)
                            }
                        }
                }
            } header: {
                Text(String(localized: "Selected apps", table: "Interface"))
            } footer: {
                Text(String(localized: "Choosing apps now replaces this list.", table: "Interface"))
            }
        } else if tokens.isEmpty && categories.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text(String(localized: "Choose at least one app to enable blocking.", table: "Interface"))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
                editAppsButton
            } header: {
                Text(String(localized: "Selected apps", table: "Interface"))
            }
        } else {
            if !categories.isEmpty {
                Section {
                    ForEach(categories, id: \.self) { token in
                        AppBlockingDisclosure(settings: Binding(
                            get: { GroupedApps.categorySettings(for: token) },
                            set: { state.setCategoryBlockingSettings($0) }
                        ), expandedToken: $expandedCategory, strict: state.snapshot.isStrictModeActive,
                           restSeconds: state.groupSelectionRestSeconds, allowsSoft: false, allowsWhole: false,
                           onRemove: { requestCategoryRemoval(token) }) { rules in
                            HStack(spacing: 12) {
                                Label(token).labelStyle(.iconOnly)
                                AppBlockingSummaryRow(title: VStack(alignment: .leading, spacing: 2) {
                                    Label(token).labelStyle(.titleOnly)
                                    Text(String(localized: "All apps, new ones too", table: "Interface"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }, rules: rules)
                            }
                            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !state.snapshot.isStrictModeActive && state.groupSelectionRestSeconds == 0 {
                                Button(String(localized: "Remove…", table: "Interface")) { requestCategoryRemoval(token) }
                                    .tint(.gray)
                                    .accessibilityIdentifier("apps.category.remove")
                            }
                        }
                    }
                    if tokens.isEmpty { editAppsButton }
                } header: {
                    Text(String(localized: "Categories", table: "Interface"))
                } footer: {
                    if tokens.isEmpty { categoriesFooter }
                }
            }
            if !tokens.isEmpty {
                Section {
                    ForEach(tokens, id: \.self) { token in
                        AppBlockingDisclosure(settings: Binding(
                            get: { GroupedApps.settings(for: token) },
                            set: { state.setAppBlockingSettings($0) }
                        ), expandedToken: $expandedToken, strict: state.snapshot.isStrictModeActive,
                           restSeconds: state.groupSelectionRestSeconds,
                           onRemove: { requestRemoval(token) }) { rules in
                            HStack(spacing: 12) {
                                Label(token).labelStyle(.iconOnly)
                                AppBlockingSummaryRow(title: Label(token).labelStyle(.titleOnly), rules: rules)
                            }
                            // Full-width separator, under the icon too (iOS would start it at the first text: a tag).
                            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                        }
                        // Grey, not destructive red: removal is a considered step, not a gesture.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !state.snapshot.isStrictModeActive && state.groupSelectionRestSeconds == 0 {
                                Button(String(localized: "Remove…", table: "Interface")) { requestRemoval(token) }
                                    .tint(.gray)
                                    .accessibilityIdentifier("apps.row.remove")
                            }
                        }
                    }
                    editAppsButton
                } header: {
                    Text(String(localized: "Selected apps", table: "Interface"))
                } footer: {
                    categoriesFooter
                }
            }
        }
    }

    private var categoriesFooter: some View {
        Text(String(localized: "A category covers every app in it, including apps you install later.", table: "Interface"))
            + Text(verbatim: " ")
            + Text(String(localized: "Adding is instant. Removing takes a moment on purpose.", table: "Interface"))
    }
}

#endif
