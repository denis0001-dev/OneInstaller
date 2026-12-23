import SwiftUI
import UIKit

enum TSAlerts {
    static func alert(title: String, message: String, cancel: String? = nil) -> UIAlertController {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        if let cancel { alert.addAction(UIAlertAction(title: cancel, style: .cancel)) }
        return alert
    }

    static func present(_ alert: UIAlertController) {
        TSPresentationDelegate.present(alert, animated: true, completion: nil)
    }
}

// Shared defaults for the Settings screen.
enum TSPrefs {
    static let defaults = trollStoreUserDefaults()!

    static var showExplanations: Bool {
        get { (defaults.object(forKey: "showExplanations") as? Bool) ?? false }
        set { defaults.set(newValue, forKey: "showExplanations") }
    }
    static var installationMethod: Int {
        get { (defaults.object(forKey: "installationMethod") as? Int) ?? 1 }
        set { defaults.set(newValue, forKey: "installationMethod") }
    }
    static var uninstallationMethod: Int {
        get { (defaults.object(forKey: "uninstallationMethod") as? Int) ?? 0 }
        set { defaults.set(newValue, forKey: "uninstallationMethod") }
    }
    static var installAlertConfig: Int {
        get { (defaults.object(forKey: "installAlertConfiguration") as? Int) ?? 0 }
        set { defaults.set(newValue, forKey: "installAlertConfiguration") }
    }
}

// Observable mirror of the preferences so the settings UI re-renders on change
// and writes straight through to NSUserDefaults.
final class TSPrefsStore: ObservableObject {
    @Published var showExplanations: Bool {
        didSet { TSPrefs.showExplanations = showExplanations }
    }

    init() {
        showExplanations = TSPrefs.showExplanations
    }
}

struct TSButtonRow: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
            }
        }
    }
}

enum TSConfirmAction: Equatable {
    case respring, refresh, rebuild

    var title: String {
        switch self {
        case .respring: return "Respring?"
        case .refresh: return "Refresh App Registrations?"
        case .rebuild: return "Rebuild Icon Cache?"
        }
    }
    var confirmTitle: String {
        switch self {
        case .respring: return "Respring"
        case .refresh: return "Refresh"
        case .rebuild: return "Rebuild"
        }
    }
    var explanation: String {
        switch self {
        case .respring: return "Restarts SpringBoard so registration and icon changes take effect. Open apps will be closed."
        case .refresh: return "Re-registers every TrollStore-installed app so they keep launching after an icon-cache rebuild."
        case .rebuild: return "Rebuilds the icon cache and refreshes app registrations. Apps may briefly disappear and reappear."
        }
    }
}

// A proper alert (centered sheet) with a default and a cancel button.
struct TSConfirmAlert: ViewModifier {
    @Binding var action: TSConfirmAction?
    let onRun: (TSConfirmAction?) -> Void

    func body(content: Content) -> some View {
        content.alert(
            action?.title ?? "",
            isPresented: Binding(get: { action != nil }, set: { if !$0 { action = nil } })
        ) {
            Button(action?.confirmTitle ?? "OK") { onRun(action) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(action?.explanation ?? "")
        }
    }
}

struct TSSettingsView: View {
    @StateObject private var store = TSPrefsStore()
    @State private var urlSchemeEnabled = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") != nil
    @State private var installationMethod = TSPrefs.installationMethod
    @State private var uninstallationMethod = TSPrefs.uninstallationMethod
    @State private var installAlertConfig = TSPrefs.installAlertConfig
    @State private var pending: TSConfirmAction?
    @State private var showAbout = CommandLine.arguments.contains("--about")

    var body: some View {
        Form {
            appearanceSection
            securitySection
            methodsSection
                Section {
                    Button { showAbout = true } label: {
                        HStack {
                            Text("About app")
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .tint(.primary)
                }
                .navigationDestination(isPresented: $showAbout) {
                    TSAboutView()
                }
            }
            .navigationTitle("Settings")
            .toolbar { toolbarContent }
            .modifier(TSConfirmAlert(action: $pending, onRun: run))
    }

    @ViewBuilder private var appearanceSection: some View {
        Section("Appearance") {
            Toggle("Explanations", isOn: $store.showExplanations)
        }
    }

    @ViewBuilder private var securitySection: some View {
        Section {
            Toggle("URL Scheme", isOn: $urlSchemeEnabled)
                .onChange(of: urlSchemeEnabled) { _, v in setURLScheme(v) }
            Picker("Install Confirmation Alert", selection: $installAlertConfig) {
                Text("Always").tag(0)
                Text("Only on Remote URL Installs").tag(1)
                Text("Never").tag(2)
            }
            .pickerStyle(.menu)
            .onChange(of: installAlertConfig) { _, v in TSPrefs.installAlertConfig = v }
        } header: {
            Text("Security")
        } footer: {
            if store.showExplanations {
                Text("The URL Scheme, when enabled, will allow apps and websites to trigger TrollStore installations through the apple-magnifier://install?url=<IPA_URL> URL scheme and enable JIT through the apple-magnifier://enable-jit?bundle-id=<BUNDLE_ID> URL scheme.")
            }
        }
    }

    @ViewBuilder private var methodsSection: some View {
        Section {
            Picker("Installation Method", selection: $installationMethod) {
                Text("installd").tag(0)
                Text("Custom").tag(1)
            }
            .pickerStyle(.menu)
            .onChange(of: installationMethod) { _, v in TSPrefs.installationMethod = v }
            Picker("Uninstallation Method", selection: $uninstallationMethod) {
                Text("installd").tag(0)
                Text("Custom").tag(1)
            }
            .pickerStyle(.menu)
            .onChange(of: uninstallationMethod) { _, v in TSPrefs.uninstallationMethod = v }
        } header: {
            Text("Methods")
        } footer: {
            if store.showExplanations {
                Text(methodsFooter)
            }
        }
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { pending = .respring } label: { Image(systemName: "arrow.clockwise") }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { pending = .refresh } label: { Label("Refresh App Registrations", systemImage: "arrow.triangle.2.circlepath") }
                Button { pending = .rebuild } label: { Label("Rebuild Icon Cache", systemImage: "photo.on.rectangle.angled") }
            } label: { Image(systemName: "ellipsis") }
        }
    }

    private func run(_ action: TSConfirmAction?) {
        switch action {
        case .respring: respring()
        case .refresh: refreshAppRegistrations()
        case .rebuild: rebuildIconCache()
        case .none: break
        }
    }

    private var methodsFooter: String {
        "installd:\nInstalls applications by doing a placeholder installation through installd, fixing the permissions and then adding it to icon cache.\nAdvantage: Might be slightly more persistent than the custom method in terms of icon cache reloads.\nDisadvantage: Causes some small issues with certain applications for seemingly no reason (E.g. Watusi cannot save preferences when being installed using this method).\n\nCustom (Recommended):\nInstalls applications by manually creating a bundle using MobileContainerManager, copying the app into it and adding it to icon cache.\nAdvantage: No known issues (As opposed to the Watusi issue outlined in the installd method).\nDisadvantage: Might be slightly less persistent then the installd method in terms of icon cache reloads.\n\nNOTE: In cases where installd is selected but the placeholder installation fails, TrollStore automatically falls back to using the Custom method."
    }

    private func setURLScheme(_ enabled: Bool) {
        spawnRoot(rootHelperPath(), ["url-scheme", enabled ? "enable" : "disable"], nil, nil)
        let alert = TSAlerts.alert(
            title: "URL Scheme Changed",
            message: "In order to properly apply the change of the URL scheme setting, rebuilding the icon cache is needed.",
            cancel: "Rebuild Later")
        alert.addAction(UIAlertAction(title: "Rebuild Now", style: .default) { _ in rebuildIconCache() })
        TSAlerts.present(alert)
    }

    private func refreshAppRegistrations() {
        TSPresentationDelegate.startActivity("Refreshing")
        DispatchQueue.global(qos: .default).async {
            spawnRoot(rootHelperPath(), ["refresh"], nil, nil)
            respring()
            TSPresentationDelegate.stopActivity(completion: nil)
        }
    }

    private func rebuildIconCache() {
        TSPresentationDelegate.startActivity("Rebuilding Icon Cache")
        DispatchQueue.global(qos: .default).async {
            spawnRoot(rootHelperPath(), ["refresh-all"], nil, nil)
            TSPresentationDelegate.stopActivity(completion: nil)
        }
    }
}

struct TSAboutCreditsRow: View {
    let names: String
    let role: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(names)
                .font(.subheadline)
            Text(role)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

struct TSAboutView: View {
    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    if let icon = UIImage(named: "AppIcon60x60") {
                        Image(uiImage: icon)
                            .resizable().scaledToFit()
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 13.5, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TrollRefreshed")
                            .font(.headline)
                        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")")
                            .foregroundStyle(.secondary)
                        Text("A fork of TrollStore Lite by @opa334")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            Section("Donate") {
                TSButtonRow("Donate to alfiecg_dev") { open("https://ko-fi.com/alfiecg_dev") }
                TSButtonRow("Donate to opa334") { open("https://www.paypal.com/cgi-bin/webscr?cmd=_donations&business=opa334@protonmail.com&item_name=TrollStore") }
            }
            Section("Credits") {
                TSAboutCreditsRow(names: "Lars Fröder (@opa334)", role: "TrollStore & TrollStore Lite")
                TSAboutCreditsRow(names: "@denis0001_dev", role: "Liquid Glass redesign, OneiOS compatibility")
                TSAboutCreditsRow(names: "Google TAG, @alfiecg_dev", role: "CoreTrust bug")
                TSAboutCreditsRow(names: "@lunotech11, @SerenaKit, @tylinux, @TheRealClarity, @dhinakg, @khanhduytran0", role: "Various contributions")
                TSAboutCreditsRow(names: "@ProcursusTeam", role: "uicache, ldid")
                TSAboutCreditsRow(names: "@cstar_ow", role: "uicache")
                TSAboutCreditsRow(names: "@saurik", role: "ldid")
            }
            Section {
                Text("© 2022-2026 Lars Fröder (opa334)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("TrollStore is NOT for piracy!")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("About")
    }

    private func open(_ s: String) {
        if let u = URL(string: s) { UIApplication.shared.open(u) }
    }
}