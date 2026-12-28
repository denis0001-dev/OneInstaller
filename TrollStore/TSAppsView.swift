import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Mirrors TSAppTableViewController's data: installed apps, search filter,
// localized-standard sort, and reload on install/uninstall notifications.
final class TSAppsModel: ObservableObject {
    @Published var apps: [TSAppInfo] = []
    @Published private(set) var icons: [String: UIImage] = [:]
    @Published var searchKey: String = "" { didSet { applyFilter() } }

    private var all: [TSAppInfo] = []
    private let observer = TSWorkspaceObserver()
    private var noteToken: NSObjectProtocol?

    init() {
        observer.onChange = { [weak self] in self?.reload() }
        LSApplicationWorkspace.default().addObserver(observer)
        noteToken = NotificationCenter.default.addObserver(forName: Notification.Name("ApplicationsChanged"), object: nil, queue: .main) { [weak self] _ in self?.reload() }
        reload()
    }

    deinit {
        LSApplicationWorkspace.default().removeObserver(observer)
        if let noteToken { NotificationCenter.default.removeObserver(noteToken) }
    }

    func reload() {
        DispatchQueue.global(qos: .userInitiated).async {
            let paths = (TSApplicationsManager.sharedInstance()!.installedAppPaths() as? [String]) ?? []
            var infos: [TSAppInfo] = []
            for path in paths {
                let info = TSAppInfo(appBundlePath: path)!
                _ = info.sync_load()
                infos.append(info)
            }
            DispatchQueue.main.async {
                self.all = infos
                self.applyFilter()
            }
        }
    }

    func ensureIcon(_ appId: String) {
        guard !appId.isEmpty, icons[appId] == nil else { return }
        DispatchQueue.global(qos: .default).async {
            let icon = UIImage._applicationIconImage(forBundleIdentifier: appId, format: UIDevice.current.userInterfaceIdiom == .pad ? 8 : 10, scale: UIScreen.main.scale)
            DispatchQueue.main.async { self.icons[appId] = icon }
        }
    }

    private func applyFilter() {
        var result = all
        if !searchKey.isEmpty {
            result = result.filter { ($0.displayName() ?? "").range(of: searchKey, options: .caseInsensitive) != nil }
        }
        result.sort { ($0.displayName() ?? "").localizedStandardCompare($1.displayName() ?? "") == .orderedAscending }
        apps = result
    }
}

// Bridges the LSApplicationWorkspace observer callbacks the original used.
final class TSWorkspaceObserver: NSObject {
    var onChange: (() -> Void)?
    @objc func applicationsDidInstall(_ apps: [LSApplicationProxy]) { onChange?() }
    @objc func applicationsDidUninstall(_ apps: [LSApplicationProxy]) { onChange?() }
}

struct TSAppRow: View {
    let app: TSAppInfo
    @ObservedObject var model: TSAppsModel

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let icon = model.icons[app.bundleIdentifier() ?? ""] {
                    Image(uiImage: icon)
                        .resizable().scaledToFit()
                } else {
                    Color.clear
                }
            }
            .frame(width: 60, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 13.5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13.5, style: .continuous).strokeBorder(Color(uiColor: .label).opacity(0.1), lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(app.displayName() ?? "")
                Text("\(app.versionString() ?? "") • \(app.bundleIdentifier() ?? "")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .task { model.ensureIcon(app.bundleIdentifier() ?? "") }
    }
}

struct TSInstallConfirmItem: Identifiable {
    let id = UUID()
    let path: String
    let app: TSAppInfo
}

// Holds the confirm sheet across view rebuilds so it never vanishes on its own.
final class TSInstallPresenter: ObservableObject {
    @Published var confirm: TSInstallConfirmItem?
}

struct TSAppsView: View {
    @ObservedObject var model: TSAppsModel

    var body: some View {
        Group {
            if model.apps.isEmpty {
                ContentUnavailableView(
                    "No Apps",
                    systemImage: "square.stack.3d.up",
                    description: Text("Apps installed with OneInstaller will appear here.")
                )
            } else {
                List(model.apps, id: \.self) { app in
                    TSAppRow(app: app, model: model)
                        .modifier(TSAppRowActions(app: app, model: model))
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { TSAppActions.confirmUninstall(app) } label: { Label("Uninstall", systemImage: "trash") }
                        }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("Apps")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { pickIPA() } label: { Label("Install IPA File", systemImage: "doc.badge.plus") }
                    #if targetEnvironment(simulator)
                    Button { TSInstallationController.simulateInstall() } label: { Label("Install Simulated IPA", systemImage: "shippingbox") }
                    #endif
                    Button { showURLPrompt = true } label: { Label("Install from URL", systemImage: "link.badge.plus") }
                } label: { Image(systemName: "plus") }
            }
        }
        .alert("Install from URL", isPresented: $showURLPrompt) {
            TextField("URL", text: $urlText)
            Button("Install") { TSInstallationController.handleAppInstall(fromRemoteURL: URL(string: urlText), completion: nil) }
            Button("Cancel", role: .cancel) {}
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("TSInstallConfirmNotification"))) { note in
            guard let path = note.userInfo?["path"] as? String, let info = TSAppInfo(ipaPath: path) else { return }
            _ = info.sync_load()
            presenter.confirm = TSInstallConfirmItem(path: path, app: info)
            if CommandLine.arguments.contains("--tap-install") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.startInstall(path) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("TSInstallProgressNotification"))) { note in
            installDialog?.update(note.userInfo?["status"] as? String ?? "")
        }
        .sheet(item: $presenter.confirm) { item in
            NavigationStack {
                ZStack(alignment: .bottom) {
                    List {
                        TSAppHeaderSection(app: item.app, icon: item.app.icon(for: CGSize(width: 110, height: 110)))
                        TSAppInfoSections(app: item.app)
                    }
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { presenter.confirm = nil } label: { Image(systemName: "xmark") }
                        }
                    }
                    .safeAreaBar(edge: .bottom) {
                        Button { startInstall(item.path) } label: {
                            Text("Install")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding(.horizontal)
                        .padding(.bottom, 12)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .bottom)
                }
                .presentationDetents([.height(400), .large])
            }
        }
    }

    @StateObject private var presenter = TSInstallPresenter()
    @State private var showURLPrompt = false
    @State private var urlText = ""
    @State private var installDialog: TSInstallProgressDialog?

    private func startInstall(_ path: String) {
        guard installDialog == nil else { return }
        presenter.confirm = nil
        let dialog = TSInstallProgressDialog()
        installDialog = dialog
        // Wait for the confirmation sheet to dismiss before presenting progress.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            TSPresentationDelegate.present(dialog, animated: true) {
                TSInstallationController.performAppInstall(fromFile: path, forceInstall: false) { ret, log in
                    dialog.dismiss(animated: true) {
                        self.installDialog = nil
                        TSInstallationController.presentAppInstallResult(ret, log: log, fromFile: path, completion: nil)
                    }
                }
            }
        }
    }

    private func pickIPA() {
        let ipa = UTType(filenameExtension: "ipa", conformingTo: .data)
        let tipa = UTType(filenameExtension: "tipa", conformingTo: .data)
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [ipa, tipa].compactMap { $0 })
        picker.allowsMultipleSelection = false
        picker.delegate = TSIPADelegate.shared
        TSIPADelegate.shared.onPick = { path in TSPresentInstallAlert(path, false) }
        TSPresentationDelegate.present(picker, animated: true, completion: nil)
    }
}

final class TSIPADelegate: NSObject, UIDocumentPickerDelegate {
    static let shared = TSIPADelegate()
    var onPick: ((String) -> Void)?
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        onPick?(urls.first?.path ?? "")
    }
}

// Modal progress dialog: dimmed full-window backdrop, centered glass card with
// a spinner and the live install status line.
final class TSInstallProgressDialog: UIViewController
{
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let statusLabel = UILabel()

    override func viewDidLoad()
    {
        super.viewDidLoad()
        modalPresentationStyle = .overFullScreen
        view.backgroundColor = UIColor.black.withAlphaComponent(0.3)

        let card = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        card.layer.cornerRadius = 24
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        card.contentView.addSubview(spinner)

        let title = UILabel()
        title.text = "Installing"
        title.font = .boldSystemFont(ofSize: 17)
        title.textAlignment = .center
        title.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(title)

        statusLabel.font = .systemFont(ofSize: 14)
        statusLabel.textColor = .secondaryLabel
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.text = "Starting…"
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -80),
            spinner.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: 24),
            spinner.centerXAnchor.constraint(equalTo: card.contentView.centerXAnchor),
            title.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 12),
            title.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: 16),
            title.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -16),
            statusLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),
            statusLabel.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -16),
            statusLabel.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -20),
        ])
    }

    func update(_ status: String)
    {
        statusLabel.text = status
    }
}

// Row interactions, Apple HIG style: a tap opens the app, a long press shows
// the native context menu; details come up as a bottom sheet.
struct TSAppRowActions: ViewModifier {
    let app: TSAppInfo
    @ObservedObject var model: TSAppsModel
    @State private var showDetails = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture { TSAppActions.open(app, jit: false) }
            .contextMenu {
                Button { TSAppActions.open(app, jit: false) } label: { Label("Open", systemImage: "arrow.up.forward.app") }
                if app.isDebuggable() {
                    Button { TSAppActions.open(app, jit: true) } label: { Label("Open with JIT", systemImage: "bolt.fill") }
                }
                Button { showDetails = true } label: { Label("Show Details", systemImage: "info.circle") }
                Button {
                    TSAppActions.switchRegistration(app, to: (app.registrationState() ?? "") == "System" ? "User" : "System")
                } label: { Label(TSAppActions.switchTitle(app), systemImage: "arrow.triangle.2.circlepath") }
                Button(role: .destructive) { TSAppActions.confirmUninstall(app) } label: { Label("Uninstall App", systemImage: "trash") }
            }
            .sheet(isPresented: $showDetails) {
                TSAppDetailsView(app: app, model: model)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
    }
}

enum TSAppActions {
    static func open(_ app: TSAppInfo, jit: Bool) {
        let manager = TSApplicationsManager.sharedInstance()!
        let didOpen = manager.openApplication(withBundleID: app.bundleIdentifier())
        if !didOpen {
            var message = ""
            if (app.registrationState() ?? "") == "User" {
                message = "This app was not able to launch because it has a \"User\" registration state, register it as \"System\" and try again."
            }
            TSAlerts.present(TSAlerts.alert(title: "Failed to open \(app.bundleIdentifier() ?? "")", message: message, cancel: "Cancel"))
        } else if jit {
            let ret = manager.enableJIT(forBundleID: app.bundleIdentifier())
            if ret != 0 {
                TSAlerts.present(TSAlerts.alert(title: "Error", message: "Error enabling JIT: trollstorehelper returned \(ret)", cancel: "Close"))
            }
        }
    }

    static func switchTitle(_ app: TSAppInfo) -> String {
        "Switch to \"\((app.registrationState() ?? "") == "System" ? "User" : "System")\" Registration"
    }

    static func switchRegistration(_ app: TSAppInfo, to newState: String) {
        if newState == "User" {
            let alert = TSAlerts.alert(
                title: "Switching '\(app.displayName() ?? "")' to \"User\" Registration",
                message: "Switching this app to a \"User\" registration will make it unlaunchable after the next respring because the bugs exploited in TrollStore only affect apps registered as \"System\".\nThe purpose of this option is to make the app temporarily show up in settings, so you can adjust the settings and then switch it back to a \"System\" registration (TrollStore installed apps do not show up in settings otherwise). Additionally, the \"User\" registration state is also useful to temporarily fix iTunes file sharing, which also doesn't work for TrollStore installed apps otherwise.\nWhen you're done making the changes you need and want the app to become launchable again, you will need to switch it back to \"System\" state in TrollStore.",
                cancel: "Cancel")
            alert.addAction(UIAlertAction(title: "Switch to \"User\"", style: .destructive) { _ in
                TSApplicationsManager.sharedInstance()!.changeAppRegistration(app.bundlePath(), toState: "User")
                app.sync_loadBasicInfo()
            })
            TSAlerts.present(alert)
        } else {
            TSApplicationsManager.sharedInstance()!.changeAppRegistration(app.bundlePath(), toState: "System")
            app.sync_loadBasicInfo()
            let alert = TSAlerts.alert(
                title: "Switched '\(app.displayName() ?? "")' to \"System\" Registration",
                message: "The app has been switched to the \"System\" registration state and will become launchable again after a respring.",
                cancel: "Close")
            alert.addAction(UIAlertAction(title: "Respring", style: .default) { _ in respring() })
            TSAlerts.present(alert)
        }
    }

    static func confirmUninstall(_ app: TSAppInfo) {
        let alert = TSAlerts.alert(
            title: "Confirm Uninstallation",
            message: "Uninstalling the app '\(app.displayName() ?? "")' will delete the app and all data associated to it.",
            cancel: "Cancel")
        alert.addAction(UIAlertAction(title: "Uninstall", style: .destructive) { _ in
            let manager = TSApplicationsManager.sharedInstance()!
            if let appId = app.bundleIdentifier() { manager.uninstallApp(appId) } else { manager.uninstallApp(byPath: app.bundlePath() ?? "") }
        })
        TSAlerts.present(alert)
    }
}

// The fact sections shared by the details sheet and the install sheet.
struct TSAppInfoSections: View {
    let app: TSAppInfo

    private var info: [String: Any] { (app.detailsInfo() as? [String: Any]) ?? [:] }
    private func str(_ key: String) -> String { info[key] as? String ?? "" }
    private func bool(_ key: String) -> Bool { info[key] as? Bool ?? false }
    private func list(_ key: String) -> [String] { info[key] as? [String] ?? [] }

    var body: some View {
        Section("Metadata") {
            LabeledContent("Version", value: str("version"))
            LabeledContent("Size", value: str("size"))
            if !str("registration").isEmpty {
                LabeledContent("Registration", value: str("registration"))
            }
            LabeledContent("Debuggable", value: bool("debuggable") ? "Yes" : "No")
            LabeledContent("Sandboxing", value: bool("unsandboxed") ? "No" : "Yes")
            LabeledContent("Spawns binaries", value: bool("platformApplication") && bool("unsandboxed") && bool("personaManagement") ? "With root privileges" : (bool("platformApplication") && bool("unsandboxed") ? "As the mobile user" : "No"))
        }

        if !list("tccServices").isEmpty {
            Section("Privacy") {
                Text("Accesses these services without asking:")
                    .foregroundStyle(.secondary)
                ForEach(list("tccServices"), id: \.self) { Text($0) }
            }
        }

        if !list("deviceKeys").isEmpty {
            Section("Device Info") {
                Text("Reads this protected device information:")
                    .foregroundStyle(.secondary)
                ForEach(list("deviceKeys"), id: \.self) { Text($0) }
            }
        }

        if bool("unrestrictedContainers") || !list("containers").isEmpty {
            Section("Accessible Containers") {
                if bool("unrestrictedContainers") {
                    Text("Unrestricted; can access all data containers on the system.")
                        .foregroundStyle(.red)
                } else {
                    ForEach(list("containers"), id: \.self) { Text($0) }
                }
            }
        }

        if bool("unrestrictedKeychain") || !list("keychainGroups").isEmpty {
            Section("Accessible Keychain Groups") {
                if bool("unrestrictedKeychain") {
                    Text("Unrestricted; can access the entire keychain.")
                        .foregroundStyle(.red)
                } else {
                    ForEach(list("keychainGroups"), id: \.self) { Text($0) }
                }
            }
        }

        if !list("urlSchemes").isEmpty {
            Section("URL Schemes") {
                ForEach(list("urlSchemes"), id: \.self) { Text($0) }
            }
        }
    }
}

// Icon + name + bundle id header used by both sheets.
struct TSAppHeaderSection: View {
    let app: TSAppInfo
    let icon: UIImage?

    var body: some View {
        Section {
            HStack {
                Spacer()
                VStack(spacing: 12) {
                    if let icon {
                        Image(uiImage: icon)
                            .resizable().scaledToFit()
                            .frame(width: 110, height: 110)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    Text(app.displayName() ?? "")
                        .font(.title2.weight(.semibold))
                    Text(app.bundleIdentifier() ?? "")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .listRowBackground(Color.clear)
        }
    }
}

// The details bottom sheet: icon and name centered, then every fact the
// original info dialog showed, organized in native sections.
struct TSAppDetailsView: View {
    let app: TSAppInfo
    @ObservedObject var model: TSAppsModel
    @Environment(\.dismiss) private var dismiss

    private var icon: UIImage? {
        model.icons[app.bundleIdentifier() ?? ""] ?? app.icon(for: CGSize(width: 120, height: 120))
    }

    var body: some View {
        NavigationStack {
            List {
                TSAppHeaderSection(app: app, icon: icon)
                TSAppInfoSections(app: app)
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                }
            }
        }
    }
}
