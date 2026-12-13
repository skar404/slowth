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

    var body: some View {
        let available = state.availableAppTokens
        NavigationStack {
            List {
                if let error = state.lastError, !showPicker {
                    Section { Text(error).foregroundStyle(.red) }
                }
                Section {
                    if available.isEmpty {
                        Text(String(localized: "Apps you remove from your list wait here. Add them back with one tap.", table: "Interface"))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(available, id: \.self) { token in
                        Button {
                            state.lastError = nil
                            state.protectKnownApp(token)
                        } label: {
                            HStack(spacing: 12) {
                                Label(token).labelStyle(.titleAndIcon)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(SlowthAppearance.sage)
                                    .accessibilityLabel(String(localized: "Add", table: "Interface"))
                            }
                            .frame(minHeight: 44)
                        }
                        .disabled(locked)
                        .accessibilityIdentifier("apps.add.known")
                    }
                } header: {
                    Text(String(localized: "Not protected", table: "Interface"))
                } footer: {
                    if !available.isEmpty {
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
}
#endif
