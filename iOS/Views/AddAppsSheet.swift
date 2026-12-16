#if os(iOS) && canImport(FamilyControls)
import SwiftUI
import FamilyControls
import ManagedSettings

/// Slowth's own first step of adding apps: the user's known apps that are not
/// protected now (e.g. removed earlier) move back with one tap. Screen Time's
/// picker opens only from "Add apps", for apps Slowth has never seen.
struct AddAppsSheet: View {
    @ObservedObject var state: AppState
    let onClose: () -> Void

    @State private var showPicker = false

    private var locked: Bool { state.groupSelectionRestSeconds > 0 }

    /// Single apps beyond this aren't drawn: a few hundred Screen Time labels
    /// make the sheet crawl, and iOS can't protect that many apps anyway.
    static let shownAppLimit = 50

    var body: some View {
        let categories = state.availableCategoryTokens
        let available = state.availableAppTokens
        let shown = available.prefix(Self.shownAppLimit)
        NavigationStack {
            List {
                if let error = state.lastError, !showPicker {
                    Section { Text(error).foregroundStyle(.red) }
                }
                if !categories.isEmpty {
                    Section {
                        ForEach(categories, id: \.self) { token in
                            knownRow(id: "apps.add.knownCategory", action: { state.protectKnownCategory(token) }) {
                                Label(token).labelStyle(.titleAndIcon)
                            }
                        }
                    } header: {
                        Text(String(localized: "Categories", table: "Interface"))
                    } footer: {
                        Text(String(localized: "A category covers every app in it, including apps you install later.", table: "Interface"))
                    }
                }
                Section {
                    if available.isEmpty && categories.isEmpty {
                        Text(String(localized: "Apps you remove from your list wait here. Add them back with one tap.", table: "Interface"))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(shown, id: \.self) { token in
                        knownRow(id: "apps.add.known", action: { state.protectKnownApp(token) }) {
                            Label(token).labelStyle(.titleAndIcon)
                        }
                    }
                } header: {
                    if !available.isEmpty || categories.isEmpty {
                        Text(String(localized: "Not protected", table: "Interface"))
                    }
                } footer: {
                    if available.count > shown.count {
                        Text(String(format: String(localized: "%lld more apps aren't shown. Find any of them in Add apps, or tick their category.", table: "Interface"),
                                    available.count - shown.count))
                            .accessibilityIdentifier("apps.add.hidden")
                    } else if !available.isEmpty {
                        Text(String(localized: "Apps you remove from your list wait here. Add them back with one tap.", table: "Interface"))
                    }
                }
                Section {
                    Button {
                        state.lastError = nil
                        showPicker = true
                    } label: {
                        Label(String(localized: "Add apps", table: "Interface"), systemImage: "plus")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(SlowthAppearance.sage, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(locked)
                    .opacity(locked ? 0.5 : 1)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("apps.add.all")
                } footer: {
                    Text(String(localized: "Add apps opens the full Screen Time list: every app on this iPhone.", table: "Interface"))
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
            .navigationTitle(String(localized: "Choose apps", table: "Interface"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done"), action: onClose)
                }
            }
        }
        .sheet(isPresented: $showPicker) {
            FamilyActivityPickerWrapper(selection: GroupedApps.pickerSelection, allowsMultiple: true,
                selectionLockSeconds: state.groupSelectionRestSeconds,
                onDone: { selection in
                    state.lastError = nil
                    state.addGroupedApps(selection)
                    showPicker = false
                    // Picked apps are protected now; nothing left to choose here.
                    if state.lastError == nil { onClose() }
                },
                onCancel: { showPicker = false })
        }
    }

    private func knownRow<Title: View>(id: String, action: @escaping () -> Void,
                                       @ViewBuilder title: () -> Title) -> some View {
        Button {
            state.lastError = nil
            action()
        } label: {
            HStack(spacing: 12) {
                title().foregroundStyle(.primary)
                Spacer()
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(SlowthAppearance.sage)
                    .accessibilityLabel(String(localized: "Add", table: "Interface"))
            }
            .frame(minHeight: 44)
        }
        .disabled(locked)
        .accessibilityIdentifier(id)
    }
}
#endif
