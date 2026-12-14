import SwiftUI

enum WebAppsHelpTopic: String, Identifiable {
    case safariExtension, webApps
    var id: Self { self }
}

struct WebAppsLauncher: View {
    @Binding var editMode: EditMode
    var showsHelpCards = true
    let showHelp: (WebAppsHelpTopic) -> Void
    let showSettings: (WebAppService) -> Void
    @AppStorage("webapps.hidden-services") private var hiddenServices = ""
    @AppStorage("webapps.levels-seen") private var levelsSeen = false
    /// Set once the person has seen the one-level-for-all choice.
    @AppStorage("webapps.shared-level-chosen") private var sharedLevelChosen = false
    @State private var showLevelChoice = false
    @State private var toggles = SharedStore.snapshot().toggles
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.openURL) private var openURL
    @ObservedObject private var router = WebAppsRouter.shared

    private var hidden: Set<String> {
        Set(hiddenServices.split(separator: ",").map(String.init))
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                ScrollView {
                    if showsHelpCards {
                        intro
                    }
                    if #available(iOS 18.4, *) {
                        let services = WebAppService.allCases.filter { editMode.isEditing || !hidden.contains($0.id) }
                        if services.isEmpty {
                            Button { editMode = .active } label: {
                                Label(String(localized: "Show in Web apps", table: "WebApps"), systemImage: "eye")
                            }.padding()
                        } else {
                            let available = max(1, geometry.size.width - 32)
                            let cellWidth: CGFloat = dynamicTypeSize.isAccessibilitySize ? 138 : 82
                            let count = min(6, max(1, Int(available / cellWidth)))
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: count),
                                      alignment: .leading, spacing: 24) {
                                ForEach(services) { service in
                                    tile(service)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 24)
                            if !levelsSeen && !editMode.isEditing {
                                Text(String(localized: "Touch and hold a site to change what's blocked.", table: "WebApps"))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 28)
                            }
                        }
                    } else {
                        Text(String(localized: "Web apps require iOS 18.4 or later. You can still use the Slowth extension in Safari.", table: "WebApps"))
                            .padding()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .accessibilityIdentifier("webapps.launcher")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .slowthWebSettingsChanged)) { _ in
            toggles = SharedStore.snapshot().toggles
        }
        .onAppear {
            toggles = SharedStore.snapshot().toggles
            // The first visit asks how strict to be; every site starts on Standard.
            if showsHelpCards && !sharedLevelChosen { showLevelChoice = true }
        }
        .sheet(isPresented: $showLevelChoice, onDismiss: { sharedLevelChosen = true }) {
            WebLevelChoiceSheet { sharedLevelChosen = true }
                .presentationDetents([.large])
        }
    }

    /// What this tab does, and Safari as one compact row instead of two cards.
    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Open a site here, and Slowth hides the endless parts.", table: "WebApps"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
            Button { showHelp(.safariExtension) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "safari")
                        .font(.title2)
                        .foregroundStyle(SlowthAppearance.sage)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(String(localized: "Use Slowth in Safari too", table: "WebApps"))
                            .foregroundStyle(.primary)
                        Text(String(localized: "Same blocking levels", table: "WebApps"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 3) {
                        Text(String(localized: "Set up", table: "WebApps"))
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(SlowthAppearance.sage)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .background(SlowthAppearance.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("webapps.help.safari")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func level(_ service: WebAppService) -> WebBlockingLevel.Match {
        WebBlockingLevel.match(enabled: WebBlockingLevel.enabledFlags(toggles[service.id], site: service.id), site: service.id)
    }

    @ViewBuilder
    @available(iOS 18.4, *)
    private func tile(_ service: WebAppService) -> some View {
        let isHidden = hidden.contains(service.id)
        let label = WebAppIconLabel(service: service, editing: editMode.isEditing, hidden: isHidden,
                                    running: router.backgroundServices.contains(service), level: level(service))
        if editMode.isEditing {
            Button { showSettings(service) } label: { label }
            .buttonStyle(.plain)
            .accessibilityLabel(service.title)
            .accessibilityHint(String(localized: "Blocking settings", table: "WebApps"))
            .accessibilityIdentifier("webapps.settings." + service.id)
            .contextMenu { actions(for: service) }
            .overlay(alignment: .top) {
                Button { toggleVisibility(service) } label: {
                    Image(systemName: isHidden ? "plus.circle.fill" : "minus.circle.fill")
                        .font(.system(size: 21, weight: .bold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, isHidden ? SlowthAppearance.sage : Color.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(visibilityTitle(isHidden) + ", " + service.title)
                .accessibilityIdentifier((isHidden ? "webapps.restore." : "webapps.hide.") + service.id)
                .offset(x: -27, y: -17)
            }
        } else {
            Button { WebAppOpenGate.shared.open(service) } label: { label }
                .buttonStyle(.plain)
                .accessibilityIdentifier("webapps.open." + service.id)
                .contextMenu { actions(for: service) }
        }
    }

    @ViewBuilder
    private func actions(for service: WebAppService) -> some View {
        if #available(iOS 18.4, *), router.backgroundServices.contains(service) {
            Button(role: .destructive) {
                WebAppProfileRuntime.shared(service.profile).session(service).stop()
            } label: {
                Label(String(localized: "Close tab", table: "WebApps"), systemImage: "xmark.circle")
            }
            .accessibilityIdentifier("webapps.close." + service.id)
        }
        Button { showSettings(service) } label: {
            Label(String(localized: "Blocking settings", table: "WebApps"), systemImage: "slider.horizontal.3")
        }
        Button { openURL(service.shortcutURL) } label: {
            Label(String(localized: "Add to Home Screen", table: "WebApps"), systemImage: "square.and.arrow.up")
        }
        let isHidden = hidden.contains(service.id)
        Button { toggleVisibility(service) } label: {
            Label(visibilityTitle(isHidden), systemImage: isHidden ? "eye" : "eye.slash")
        }
    }

    private func visibilityTitle(_ isHidden: Bool) -> String {
        isHidden ? String(localized: "Show in Web apps", table: "WebApps") : String(localized: "Hide from Web apps", table: "WebApps")
    }

    private func toggleVisibility(_ service: WebAppService) {
        var ids = hidden
        if ids.remove(service.id) == nil { ids.insert(service.id) }
        hiddenServices = ids.sorted().joined(separator: ",")
    }
}

struct WebAppsHelpCards: View {
    let compact: Bool
    let showHelp: (WebAppsHelpTopic) -> Void

    var body: some View {
        IOSFeatureCard(title: String(localized: "Safari extension", table: "WebApps"),
                       subtitle: String(localized: "Enable in Safari"), icon: "safari.fill",
                       gradient: [.blue, .indigo], action: { showHelp(.safariExtension) }, compact: compact, flexible: true)
            .accessibilityIdentifier("webapps.help.safari")
        if #available(iOS 18.4, *) {
            IOSFeatureCard(title: AppLocalization.string("How it works"),
                           subtitle: String(localized: "Blocking settings", table: "WebApps"), icon: "sparkles",
                           gradient: [.indigo, .purple], action: { showHelp(.webApps) }, compact: compact, flexible: true)
                .accessibilityIdentifier("webapps.help.guide")
        }
    }
}

@available(iOS 18.4, *)
private struct WebAppIconLabel: View {
    let service: WebAppService
    let editing: Bool
    let hidden: Bool
    var running = false
    var level: WebBlockingLevel.Match?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 7) {
            let icon = Image(service.icon)
                .resizable()
                .scaledToFill()
                .frame(width: 62, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if running {
                        Circle()
                            .fill(.green)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 2))
                            .offset(x: 4, y: -4)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(.spring(duration: 0.3), value: running)
                .accessibilityHidden(true)
            if editing && !reduceMotion {
                let angle = (WebAppService.allCases.firstIndex(of: service) ?? 0).isMultiple(of: 2) ? 2.0 : -2.0
                icon.phaseAnimator([false, true]) { view, phase in
                    view.rotationEffect(.degrees(phase ? angle : -angle))
                } animation: { _ in .easeInOut(duration: 0.13) }
            } else {
                icon
            }
            Text(verbatim: service.title)
                .font(.footnote)
                .multilineTextAlignment(.center)
            if let level {
                // What's blocked here; also a hint that it can be changed.
                Text(level.chipTitle)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(level.chipColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(level.chipColor.opacity(0.14), in: Capsule())
                    .padding(.top, -3)
            }
        }
        .foregroundStyle(.primary)
        .opacity(hidden ? 0.5 : 1)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityValue([level?.chipTitle, running ? String(localized: "Active in background", table: "WebApps") : nil]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

/// Own the presentation above both native and compact iOS layouts.
struct WebAppsPresentation: ViewModifier {
    @ObservedObject private var router = WebAppsRouter.shared
    @State private var presentedService: WebAppService?
    @State private var unsupportedWebsite = false
    @ObservedObject private var gate = WebAppOpenGate.shared
    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                if url == BroadcastShortcut.url {
                    unsupportedWebsite = false
                    UserDefaults.standard.set("ios", forKey: "uiMode")
                    router.requestBroadcast()
                    return
                }
                if ["https", "http"].contains(url.scheme ?? "") {
                    if let service = WebAppService.containing(url) {
                        unsupportedWebsite = !gate.open(service, url: url)
                    } else {
                        unsupportedWebsite = !router.openWebsite(url)
                    }
                    return
                }
                guard let service = WebAppService(shortcut: url) else { return }
                gate.open(service)
            }
            // The site opens from onDismiss: a cover can't present while this sheet is still leaving.
            .sheet(item: $gate.request, onDismiss: { gate.finish() }) { request in
                WebAppUnblockedPrompt(request: request, onTurnOn: {
                    gate.turnOnBlocking(request.service)
                    gate.decide(request)
                }, onContinue: {
                    gate.decide(request)
                })
                .tint(SlowthAppearance.sage)
            }
            .alert(String(localized: "Website not in the catalog", table: "WebApps"), isPresented: $unsupportedWebsite) {
                Button(String(localized: "OK"), role: .cancel) {}
            } message: {
                let sites = WebAppService.allCases.map(\.title).formatted(.list(type: .and))
                Text(String(format: String(localized: "Slowth opens %@. Open this link in your regular browser.", table: "WebApps"), sites))
            }
            .fullScreenCover(item: $router.service, onDismiss: {
                if #available(iOS 18.4, *), let service = presentedService {
                    // Keep the pages alive while media plays (PiP, audio); the
                    // launcher shows them as running and can close them.
                    let browser = WebAppProfileRuntime.shared(service.profile).session(service)
                    Task { @MainActor in
                        if await browser.finishPresentation() { WebAppsRouter.shared.markBackground(service) }
                    }
                }
                presentedService = nil
                router.didDismiss()
            }) { service in
                if #available(iOS 18.4, *) {
                    WebAppBrowserScreen(service: service).id(service)
                        .onAppear { presentedService = service }
                } else {
                    UnsupportedWebAppScreen()
                }
            }
    }
}

private struct UnsupportedWebAppScreen: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 24) {
            Text(String(localized: "Web apps require iOS 18.4 or later. You can still use the Slowth extension in Safari.", table: "WebApps"))
            Button(String(localized: "Close", table: "Interface")) { dismiss() }
        }.padding(32)
    }
}

/// Bytes Slowth's web apps keep on disk: each profile's WebKit store plus shared caches.
@available(iOS 18.4, *)
struct WebAppDataUsage: Equatable {
    static let warningBytes: Int64 = 150 * 1_000_000

    var profiles: [WebAppProfile: Int64] = [:]
    var other: Int64 = 0
    var total: Int64 { profiles.values.reduce(other, +) }

    static func measure() async -> WebAppDataUsage {
        await Task.detached(priority: .utility) { scan() }.value
    }

    private static func scan() -> WebAppDataUsage {
        let fm = FileManager.default
        guard let library = fm.urls(for: .libraryDirectory, in: .userDomainMask).first else { return .init() }
        let ids = Dictionary(uniqueKeysWithValues: WebAppProfile.allCases.map { ($0.identifier.uuidString.lowercased(), $0) })
        var usage = WebAppDataUsage()
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        for root in ["WebKit", "Caches"] {
            let base = library.appendingPathComponent(root, isDirectory: true)
            guard let walker = fm.enumerator(at: base, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else { continue }
            for case let url as URL in walker {
                guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
                let bytes = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
                // Per-profile stores live in a folder named after the profile's identifier.
                let relative = url.path.dropFirst(base.path.count).lowercased()
                if let profile = relative.split(separator: "/").lazy.compactMap({ ids[String($0)] }).first {
                    usage.profiles[profile, default: 0] += bytes
                } else {
                    usage.other += bytes
                }
            }
        }
        return usage
    }

    static func format(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: bytes)
    }
}

/// Settings → Advanced row: current size, orange once web apps grow large.
@available(iOS 18.4, *)
struct WebAppDataSettingsRow: View {
    @State private var usage: WebAppDataUsage?
    @State private var refreshID = 0

    var body: some View {
        NavigationLink {
            WebAppDataScreen(usage: $usage, onChange: { refreshID += 1 })
        } label: {
            HStack {
                Text(String(localized: "Web apps data", table: "WebApps"))
                Spacer()
                if let usage {
                    Text(WebAppDataUsage.format(usage.total))
                        .foregroundStyle(usage.total > WebAppDataUsage.warningBytes ? SlowthAppearance.pause : .secondary)
                        .monospacedDigit()
                }
            }
        }
        .accessibilityIdentifier("settings.webAppsData")
        .task(id: refreshID) { usage = await WebAppDataUsage.measure() }
    }
}

@available(iOS 18.4, *)
struct WebAppDataScreen: View {
    @Binding var usage: WebAppDataUsage?
    let onChange: () -> Void
    @AppStorage("webapps.profile-migration-v2-acknowledged") private var migrationAcknowledged = false
    @State private var confirmClear = false
    @State private var clearing = false
    @State private var clearingCache = false
    @State private var clearError = false

    var body: some View {
        Form {
            if !migrationAcknowledged {
                Section {
                    Text(String(localized: "Web apps now use separate profiles. Please sign in again once. Instagram and Facebook share Meta; your old sign-ins have not been deleted.", table: "WebApps"))
                    Button(String(localized: "Got it", table: "WebApps")) { migrationAcknowledged = true }
                }
            }
            Section {
                if let usage {
                    ForEach(WebAppProfile.allCases.filter { (usage.profiles[$0] ?? 0) > 0 }
                        .sorted { (usage.profiles[$0] ?? 0) > (usage.profiles[$1] ?? 0) }, id: \.self) { profile in
                        sizeRow(profile.title, usage.profiles[profile] ?? 0)
                    }
                    if usage.other > 0 {
                        sizeRow(String(localized: "Shared cache", table: "WebApps"), usage.other)
                    }
                    LabeledContent(String(localized: "Total", table: "WebApps")) {
                        Text(WebAppDataUsage.format(usage.total)).monospacedDigit()
                    }
                    .fontWeight(.semibold)
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
            }
            Section {
                Button { clearCache() } label: {
                    HStack {
                        Label(String(localized: "Clear cache", table: "WebApps"), systemImage: "arrow.counterclockwise")
                        Spacer()
                        if clearingCache { ProgressView() }
                    }
                }
                .disabled(clearingCache || clearing)
                .accessibilityIdentifier("webAppsData.clearCache")
            } footer: {
                Text(String(localized: "Removes cached pages and images. You stay signed in.", table: "WebApps"))
            }
            Section {
                Button(role: .destructive) { confirmClear = true } label: {
                    HStack {
                        Label(String(localized: "Clear all website data", table: "WebApps"), systemImage: "trash")
                        Spacer()
                        if clearing { ProgressView() }
                    }
                }
                .disabled(clearing || clearingCache)
            } footer: {
                Text(String(localized: "Signs you out of every web app.", table: "WebApps"))
            }
        }
        .navigationTitle(String(localized: "Web apps data", table: "WebApps"))
        .navigationBarTitleDisplayMode(.inline)
        .task { usage = await WebAppDataUsage.measure() }
        .confirmationDialog(String(localized: "Clear all website data?", table: "WebApps"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button(String(localized: "Clear all website data", table: "WebApps"), role: .destructive) {
                clearing = true
                Task { @MainActor in
                    do { try await WebAppProfileRuntime.clearAllData() }
                    catch { clearError = true }
                    clearing = false
                    await remeasure()
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This signs you out of all websites in Slowth and deletes their cookies, cache and temporary downloads. Blocking settings, Safari data and files saved to Files stay unchanged.", table: "WebApps"))
        }
        .alert(String(localized: "Could not clear all website data. Please try again.", table: "WebApps"), isPresented: $clearError) {
            Button(String(localized: "OK"), role: .cancel) {}
        }
    }

    private func sizeRow(_ title: String, _ bytes: Int64) -> some View {
        LabeledContent {
            Text(WebAppDataUsage.format(bytes)).monospacedDigit()
        } label: {
            Text(verbatim: title)
        }
    }

    private func clearCache() {
        clearingCache = true
        Task { @MainActor in
            await WebAppProfileRuntime.clearCaches()
            clearingCache = false
            await remeasure()
        }
    }

    @MainActor private func remeasure() async {
        usage = await WebAppDataUsage.measure()
        onChange()
    }
}
