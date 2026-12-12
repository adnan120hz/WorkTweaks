import SwiftUI

// MARK: - App Data page (WorkFile port)
//
// The App Data screen is WorkFile's file browser: Quick
// Access roots (Media, App Groups, App Data) plus a manual
// path entry, navigating into WFFileBrowserView and viewing
// files with WFFileViewer. Access is granted per folder via
// BlobSwap (WFBlobSwap / bs_grant), exactly as in WorkFile.
//
// This view is pushed inside WorkTweaks' existing
// NavigationStacks, so there is no TabView here; the
// value-based navigation destination WorkFile registered at
// its stack root is registered on this view instead, keyed
// by WFBrowserPath (not String, so it cannot collide with
// any other destination in the host stack).

/// Navigation value for one folder in the WorkFile browser.
struct WFBrowserPath: Hashable, Identifiable {
    let path: String
    var id: String { path }
}

struct AppDataView: View {
    @State private var manualPath = ""
    @State private var manualPathError: String?
    @State private var goToPath: WFBrowserPath?

    private let roots: [(title: String, subtitle: String, path: String, icon: String)] = [
        ("Media (Photos/Music)", "/private/var/mobile/Media",
         "/private/var/mobile/Media", "photo.on.rectangle"),
        ("App Groups", "Containers/Shared/AppGroup",
         "/private/var/mobile/Containers/Shared/AppGroup", "square.grid.2x2"),
        ("App Data (User Data)", "Containers/Data/Application",
         "/private/var/mobile/Containers/Data/Application", "internaldrive"),
    ]

    var body: some View {
        List {
            Section {

                ForEach(roots, id: \.path) { root in
                    NavigationLink(value: WFBrowserPath(path: root.path)) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(root.title)
                                Text(root.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: root.icon)
                        }
                    }
                }
            } header: {
                Text("Quick Access (BlobSwap)")
            } footer: {
                Text("Folder Bundle/Application dikunci oleh sistem dan tidak dapat diakses.")
            }

            Section {
                TextField("/private/var/mobile/Media/...", text: $manualPath)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .font(.system(.footnote, design: .monospaced))

                Button("Open Path") {
                    let path = manualPath.trimmingCharacters(in: .whitespacesAndNewlines)
                    if WFBlobSwap.isSupported(path: path) {
                        manualPathError = nil
                        goToPath = WFBrowserPath(path: path)
                    } else {
                        manualPathError = "Path harus di dalam /private/var/mobile/Media atau /private/var/mobile/Containers/..."
                    }
                }
                .disabled(manualPath.trimmingCharacters(in: .whitespaces).isEmpty)

                if let manualPathError {
                    Text(manualPathError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Go to Path")
            } footer: {
                Text("BlobSwap hanya bisa memberikan akses ke Media dan Containers.")
            }
        }
        .navigationTitle("App Data")
        .navigationDestination(for: WFBrowserPath.self) { target in
            WFFileBrowserView(path: target.path)
        }
        .navigationDestination(item: $goToPath) { target in
            WFFileBrowserView(path: target.path)
        }
    }
}
