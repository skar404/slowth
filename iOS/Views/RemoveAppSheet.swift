#if os(iOS) && canImport(FamilyControls)
import SwiftUI
import FamilyControls
import ManagedSettings

/// Removing an app is deliberately slow: "Keep protected" is the primary action,
/// and Remove unlocks only after a short pause that restarts if the user leaves.
struct RemoveAppSheet: View {
    static var waitSeconds: TimeInterval { SofteningWait.seconds }

    let item: AppRemovalRequest.Item
    let added: Date?
    let onRemove: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var started = Date()
    /// Read once: a window that closes while the sheet is open doesn't re-lock it.
    @State private var waived = SofteningWait.isWaived()
    @State private var contentHeight: CGFloat = 420

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 6) {
                    Text(isCategory ? String(localized: "Remove category?", table: "Interface")
                                    : String(localized: "Remove app?", table: "Interface"))
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if !waived {
                        Text(String(format: String(localized: "Take a breath. The button unlocks in %d seconds.", table: "Interface"),
                                    Int(Self.waitSeconds)))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                appCard

                TimelineView(.periodic(from: started, by: 0.05)) { context in
                    let left = SofteningWait.remaining(since: started, now: context.date, waived: waived)
                    let elapsed = Self.waitSeconds - left
                    let remaining = Int(ceil(left))
                    VStack(spacing: 10) {
                        Button {
                            dismiss()
                        } label: {
                            Text(String(localized: "Keep protected", table: "Interface"))
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .foregroundStyle(.white)
                                .background(SlowthAppearance.sage, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("apps.remove.keep")

                        Button {
                            SofteningWait.didWait()
                            onRemove()
                        } label: {
                            Text(remaining > 0
                                 ? String(format: String(localized: "Remove in %d s", table: "Interface"), remaining)
                                 : String(localized: "Remove", table: "Interface"))
                                .font(.body.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(remaining > 0 ? Color.secondary : Color.red)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background { countdownFill(progress: elapsed / Self.waitSeconds) }
                        }
                        .buttonStyle(.plain)
                        .disabled(remaining > 0)
                        .accessibilityIdentifier("apps.remove.confirm")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 12)
            .background(GeometryReader { proxy in
                Color.clear.preference(key: SheetHeightKey.self, value: proxy.size.height)
            })
        }
        .background(Self.ground.ignoresSafeArea())
        .onPreferenceChange(SheetHeightKey.self) { if $0 > 0 { contentHeight = $0 } }
        // Fit the content instead of a half-empty medium detent.
        .presentationDetents([.height(contentHeight), .large])
        .presentationDragIndicator(.visible)
        .solidSheetBackground(Self.ground)
        .onChange(of: scenePhase) { phase in
            // Leaving to think it over restarts the pause.
            if phase != .active { started = Date() }
        }
    }

    private var isCategory: Bool {
        if case .category = item { return true }
        return false
    }

    /// Screen Time's label sizes itself before the name loads, so it can't be
    /// centred or fixed-size; a list-style row draws it fully.
    @ViewBuilder private var itemLabel: some View {
        switch item {
        case .app(let token): Label(token).labelStyle(.titleAndIcon)
        case .category(let token): Label(token).labelStyle(.titleAndIcon)
        }
    }

    /// One grouped card: which app or category, and what removing it means.
    private var appCard: some View {
        VStack(spacing: 0) {
            itemLabel
                .font(.headline)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            Divider().padding(.leading, 16)
            infoRow("lock.open", isCategory
                    ? String(localized: "Apps in this category will open without limits.", table: "Interface")
                    : String(localized: "This app will open without limits.", table: "Interface"))
            if let added {
                Divider().padding(.leading, 52)
                infoRow("calendar", String(format: String(localized: "Protected since %@.", table: "Interface"),
                                           added.formatted(date: .abbreviated, time: .omitted)))
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func infoRow(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    /// The pause fills the Remove button itself, left to right.
    private func countdownFill(progress: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Color(uiColor: .tertiarySystemFill)
                Color(uiColor: .systemFill)
                    .frame(width: proxy.size.width * min(max(progress, 0), 1))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }

    /// Opaque on purpose: Liquid Glass let the list behind bleed through this decision.
    private static let ground = Color(uiColor: .systemGroupedBackground)
}

private struct SheetHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Which app or category the user asked to remove. Owned by the screen's root
/// view, next to its other sheets, so prompts and layout updates there can't drop it.
struct AppRemovalRequest: Identifiable {
    enum Item: Hashable { case app(ApplicationToken), category(ActivityCategoryToken) }
    let item: Item
    init(token: ApplicationToken) { item = .app(token) }
    init(category: ActivityCategoryToken) { item = .category(category) }
    var id: Item { item }
}

extension View {
    func removeAppSheet(_ request: Binding<AppRemovalRequest?>, state: AppState,
                        onDismiss: (() -> Void)? = nil) -> some View {
        sheet(item: request, onDismiss: onDismiss) { item in
            RemoveAppSheet(item: item.item, added: {
                switch item.item {
                case .app(let token): return state.groupedAppAddedDate(token)
                case .category(let token): return state.groupedCategoryAddedDate(token)
                }
            }()) {
                state.lastError = nil
                switch item.item {
                case .app(let token): state.removeGroupedApp(token)
                case .category(let token): state.removeGroupedCategory(token)
                }
                if state.lastError == nil { request.wrappedValue = nil }
            }
            .tint(SlowthAppearance.sage)
        }
    }
}

private extension View {
    @ViewBuilder
    func solidSheetBackground(_ color: Color) -> some View {
        if #available(iOS 16.4, *) {
            presentationBackground(color).scrollBounceBehavior(.basedOnSize)
        } else { self }
    }
}
#endif
