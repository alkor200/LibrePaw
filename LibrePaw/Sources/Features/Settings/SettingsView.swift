import SwiftUI
import LibrePawKit

/// The map panel's Settings tab. Plain grouped cards in a `PanelPage`
/// rather than a `Form`: a `Form` has no height of its own to report, so
/// the panel had to rise all the way up for it, leaving a strip of map
/// above that read as a frame around it.
struct SettingsView: View {
    @State private var viewModel: SettingsViewModel
    @Environment(LanguageSettings.self) private var languageSettings
    @Environment(AppearanceSettings.self) private var appearanceSettings

    init(session: StoredSession, onLogOut: @escaping () -> Void) {
        _viewModel = State(initialValue: SettingsViewModel(session: session, onLogOut: onLogOut))
    }

    var body: some View {
        PanelPage {
            PanelHeader(title: "Settings")
        } content: {
            VStack(alignment: .leading, spacing: 20) {
                section("Account") {
                    row {
                        LabeledContent("Server", value: viewModel.session.serverURL.host ?? viewModel.session.serverURL.absoluteString)
                    }
                    divider
                    row {
                        LabeledContent("Email", value: viewModel.session.email)
                    }
                }

                section(footer: "Automatic follows your iPhone's own language setting.") {
                    row {
                        // Outside a `Form` a picker shows only its value,
                        // the label has to be spelled out next to it.
                        LabeledContent("Language") {
                            Picker("Language", selection: Binding(
                                get: { languageSettings.language },
                                set: { languageSettings.language = $0 }
                            )) {
                                ForEach(AppLanguage.allCases) { language in
                                    Text(language.label).tag(language)
                                }
                            }
                            .labelsHidden()
                        }
                    }
                }

                section(footer: "Automatic follows your iPhone's own appearance setting.") {
                    row {
                        // Outside a `Form` a picker shows only its value,
                        // the label has to be spelled out next to it.
                        LabeledContent("Appearance") {
                            Picker("Appearance", selection: Binding(
                                get: { appearanceSettings.appearance },
                                set: { appearanceSettings.appearance = $0 }
                            )) {
                                ForEach(AppAppearance.allCases) { appearance in
                                    Text(appearance.label).tag(appearance)
                                }
                            }
                            .labelsHidden()
                        }
                    }
                }

                section {
                    Button(role: .destructive) {
                        viewModel.requestLogOut()
                    } label: {
                        row {
                            Text("Log Out")
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                // Small, in the corner, below everything else: as a card of
                // its own it read as one more setting, and left Log Out
                // somewhere in the middle rather than last.
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "LibrePaw \(appVersion)")
                    Text("LibrePaw is open source software and is not affiliated with Traccar.")
                }
                .font(.caption2)
                .foregroundStyle(.appSecondaryText)
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .confirmationDialog(
            "Log Out?",
            isPresented: Binding(
                get: { viewModel.isShowingLogOutConfirmation },
                set: { isPresented in if !isPresented { viewModel.cancelLogOut() } }
            )
        ) {
            Button("Log Out", role: .destructive) { viewModel.confirmLogOut() }
            Button("Cancel", role: .cancel) { viewModel.cancelLogOut() }
        }
    }

    // MARK: - Building blocks

    /// A titled, rounded card of rows with an optional footnote below, the
    /// way a grouped `Form` section looks.
    private func section(
        _ title: LocalizedStringKey? = nil,
        footer: LocalizedStringKey? = nil,
        @ViewBuilder rows: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.appSecondaryText)
                    .padding(.horizontal, 16)
            }
            VStack(spacing: 0) {
                rows()
            }
            .background(.appSurface.opacity(0.85), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.appSecondaryText)
                    .padding(.horizontal, 16)
            }
        }
    }

    private func row(@ViewBuilder content: () -> some View) -> some View {
        content()
            .foregroundStyle(.appText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
    }

    private var divider: some View {
        Divider()
            .overlay(Color.appBorder)
            .padding(.leading, 16)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }
}

#if DEBUG
#Preview {
    SettingsView(
        session: StoredSession(serverURL: URL(string: "https://traccar.example.com")!, email: "owner@example.com", password: "x"),
        onLogOut: {}
    )
    .environment(LanguageSettings())
    .environment(AppearanceSettings())
    .environment(AppNavigation())
}
#endif
