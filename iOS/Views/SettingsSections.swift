import SwiftUI

/// Pause-coloured notice at the top of Apps and Settings while Strict mode holds the lock.
struct StrictModeBanner: View {
    let until: Date

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.title3)
                .foregroundStyle(SlowthAppearance.pause)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "Strict mode", table: "Interface"))
                    .font(.subheadline.weight(.semibold))
                Text(String(localized: "Locked until \(L10n.dateTime(until))"))
                    .font(.footnote)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SlowthAppearance.pause.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("strict.banner")
    }
}

/// Rare actions: rules refresh and Web apps storage, each on its own screen.
struct SettingsAdvancedSection: View {
    @ObservedObject var state: AppState

    var body: some View {
        Section {
            NavigationLink {
                Form {
                    SafariRulesUpdateSection(state: state)
                        .disabled(state.groupSelectionRestSeconds > 0)
                }
                .navigationTitle(String(localized: "Blocking rules", table: "Interface"))
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                LabeledContent(String(localized: "Blocking rules", table: "Interface"), value: rulesStatus)
            }
            .accessibilityIdentifier("settings.rules")
            if #available(iOS 18.4, *) {
                WebAppDataSettingsRow()
            }
        } header: {
            Text(String(localized: "Advanced", table: "Interface"))
        }
    }

    private var rulesStatus: String {
        guard let date = state.snapshot.rulesFetchedAt else { return String(localized: "Never") }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.locale = L10n.locale
        return String(localized: "Updated \(formatter.localizedString(for: date, relativeTo: Date()))")
    }
}
