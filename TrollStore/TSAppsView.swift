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
        let paths = (TSApplicationsManager.sharedInstance()!.installedAppPaths() as? [String]) ?? []
        var infos: [TSAppInfo] = []
        for path in paths {
            let info = TSAppInfo(appBundlePath: path)!
            info.sync_loadBasicInfo()
            infos.append(info)
        }
        all = infos
        applyFilter()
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

struct TSApSheetItem: Identifiable {
    let app: TSAppInfo
    var id: String { app.bundleIdentifier() ?? app.bundlePath() ?? UUID().uuidString }
}

struct TSAppsView: View {
    @ObservedObject var model: TSAppsModel
    @State private var sheetItem: TSApSheetItem?
    @State private var showURLPrompt = false
    @State private var urlText = ""

    var body: some View {
        Group {
            if model.apps.isEmpty {
                ContentUnavailableView(
                    "No Apps",
                    systemImage: "square.stack.3d.up",
                    description: Text("Apps installed with TrollRefreshed will appear here.")
                )
            } else {
                List(model.apps, id: \.self) { app in
                    TSAppRow(app: app, model: model)
                        .contentShape(Rectangle())
                        .onTapGesture { sheetItem = TSApSheetItem(app: app) }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { confirmUninstall(app) } label: { Label("Uninstall", systemImage: "trash") }
                        }
                }
                .listStyle(PlainListStyle())
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("Apps")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { pickIPA() } label: { Label("Install IPA File", systemImage: "doc.badge.plus") }
                    Button { showURLPrompt = true } label: { Label("Install from URL", systemImage: "link.badge.plus") }
                } label: { Image(systemName: "plus") }
            }
        }
        .modifier(TSAppActionSheet(item: $sheetItem))
        .alert("Install from URL", isPresented: $showURLPrompt) {
            TextField("URL", text: $urlText)
            Button("Install") { TSInstallationController.handleAppInstall(fromRemoteURL: URL(string: urlText), completion: nil) }
            Button("Cancel", role: .cancel) {}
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

    private func confirmUninstall(_ app: TSAppInfo) {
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

final class TSIPADelegate: NSObject, UIDocumentPickerDelegate {
    static let shared = TSIPADelegate()
    var onPick: ((String) -> Void)?
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        onPick?(urls.first?.path ?? "")
    }
}

// The original row tap opened a UIAlertController action sheet; reproduce it
// with SwiftUI's actionSheet.
struct TSAppActionSheet: ViewModifier {
    @Binding var item: TSApSheetItem?

    func body(content: Content) -> some View {
        content.actionSheet(item: $item, content: sheet)
    }

    private func sheet(_ entry: TSApSheetItem) -> ActionSheet {
        let app = entry.app
        var buttons: [ActionSheet.Button] = [
            .default(Text("Open")) { open(app, jit: false) },
        ]
        if app.isDebuggable() { buttons.append(.default(Text("Open with JIT")) { open(app, jit: true) }) }
        buttons.append(.default(Text("Show Details")) { details(app) })
        buttons.append(.default(Text(switchTitle(app))) { switchRegistration(app, to: (app.registrationState() ?? "") == "System" ? "User" : "System") })
        buttons.append(.destructive(Text("Uninstall App")) { confirmUninstall(app) })
        buttons.append(.cancel(Text("Cancel")))
        return ActionSheet(title: Text(app.displayName() ?? ""), message: Text(app.bundleIdentifier() ?? ""), buttons: buttons)
    }

    private func switchTitle(_ app: TSAppInfo) -> String {
        "Switch to \"\((app.registrationState() ?? "") == "System" ? "User" : "System")\" Registration"
    }

    private func open(_ app: TSAppInfo, jit: Bool) {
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

    private func details(_ app: TSAppInfo) {
        TSLoadInfo(app) { error in
            DispatchQueue.main.async {
                if error == nil {
                    let alert = TSAlerts.alert(title: "", message: "")
                    alert.attributedTitle = app.detailedInfoTitle()
                    alert.attributedMessage = app.detailedInfoDescription()
                    alert.addAction(UIAlertAction(title: "Close", style: .default))
                    TSAlerts.present(alert)
                } else {
                    let nsError = error as NSError?
                    TSAlerts.present(TSAlerts.alert(title: "Parse Error \(nsError?.code ?? 0)", message: nsError?.localizedDescription ?? "", cancel: "Close"))
                }
            }
        }
    }

    private func switchRegistration(_ app: TSAppInfo, to newState: String) {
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

    private func confirmUninstall(_ app: TSAppInfo) {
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

