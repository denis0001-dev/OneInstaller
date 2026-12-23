import SwiftUI

// ObjC bridge: the scene delegate needs a UIViewController without importing
// SwiftUI's ObjC surface (which does not expose UIHostingController).
@objc(TSSwiftUIRootBridge)
public final class TSSwiftUIRootBridge: NSObject {
    @objc public static func makeRoot() -> UIViewController {
        UIHostingController(rootView: TSRootView())
    }
}

// Mirrors the original TSRootViewController: a tab bar with an "Apps" and a
// Settings tab, each wrapped in its own navigation stack, plus the system
// search tab at the trailing end of the bar.
struct TSRootView: View {
    @State private var selection: Int = {
        if CommandLine.arguments.contains("--settings-first") { return 1 }
        if CommandLine.arguments.contains("--search-first") { return 2 }
        return 0
    }()
    @StateObject private var appsModel = TSAppsModel()

    var body: some View {
        TabView(selection: $selection) {
            Tab("Apps", systemImage: "square.stack.3d.up.fill", value: 0) {
                NavigationStack {
                    TSAppsView(model: appsModel)
                }
            }
            Tab("Settings", systemImage: "gear", value: 1) {
                NavigationStack {
                    TSSettingsView()
                }
            }
            Tab(value: 2, role: .search) {
                NavigationStack {
                    TSSearchResultsView(model: appsModel)
                }
            }
        }
        .tabViewSearchActivation(.searchTabSelection)
        .tabBarMinimizeBehavior(.never)
    }
}

// The search tab's content: live-filtered list of apps.
struct TSSearchResultsView: View {
    @ObservedObject var model: TSAppsModel
    @State private var query = ""
    @State private var sheetItem: TSApSheetItem?

    private var results: [TSAppInfo] {
        guard !query.isEmpty else { return model.apps }
        return model.apps.filter { ($0.displayName() ?? "").range(of: query, options: .caseInsensitive) != nil }
    }

    var body: some View {
        Group {
            if results.isEmpty && !query.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                List(results, id: \.self) { app in
                    TSAppRow(app: app, model: model)
                        .contentShape(Rectangle())
                        .onTapGesture { sheetItem = TSApSheetItem(app: app) }
                }
                .listStyle(PlainListStyle())
            }
        }
        .searchable(text: $query)
        .modifier(TSAppActionSheet(item: $sheetItem))
    }
}