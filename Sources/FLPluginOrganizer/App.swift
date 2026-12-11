import AppKit
import OrganizerCore
import SwiftUI

@main
struct FLPluginOrganizerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        WindowGroup("FL Plugin Organizer") {
            ContentView()
                .frame(minWidth: 820, minHeight: 560)
        }
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (swift run) instead of an .app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
final class ViewModel: ObservableObject {
    @Published var databaseURL: URL? = Organizer.defaultDatabaseURL()
    @Published var source: SourceMode = .favorites { didSet { scan() } }
    @Published var moveOriginals = false
    @Published var overwrite = false
    @Published var placements: [Placement] = []
    @Published var busy = false
    @Published var status = ""
    @Published var errorMessage: String?
    @Published var canUndo = false
    @Published var editing: Placement?

    private var overrides = Organizer.loadOverrides()
    private var didFallBack = false

    var options: OrganizerOptions? {
        databaseURL.map {
            OrganizerOptions(databaseURL: $0, source: source, moveOriginalsToDefault: moveOriginals,
                             overwrite: overwrite, overrides: overrides)
        }
    }

    var needsReview: Int {
        placements.filter { $0.categoryBasis == .fallback || $0.manufacturer == "Unknown" }.count
    }

    func chooseDatabase() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose FL Studio's \"Plugin database\" folder (Documents › Image-Line › FL Studio › Presets)"
        panel.directoryURL = databaseURL
        if panel.runModal() == .OK, let url = panel.url {
            databaseURL = url.lastPathComponent == "Effects" ? url.deletingLastPathComponent() : url
            scan()
        }
    }

    func scan() {
        guard let options else { errorMessage = "Choose FL Studio's Plugin database folder first."; return }
        busy = true
        status = "Scanning…"
        Task.detached {
            let result = Result { try Organizer.scan(options) }
            await MainActor.run {
                self.busy = false
                self.canUndo = Organizer.canUndo(databaseURL: options.databaseURL)
                switch result {
                case .success(let p):
                    self.placements = p
                    self.status = "\(p.count) effects found"
                case .failure(OrganizerError.noPresets) where options.source == .favorites && !self.didFallBack:
                    // Nothing loose in Effects yet: show everything FL Studio has scanned instead.
                    self.didFallBack = true
                    self.source = .installed
                case .failure(let e):
                    self.placements = []
                    self.status = ""
                    self.errorMessage = e.localizedDescription
                }
            }
        }
    }

    func organize() {
        guard let options else { return }
        let placements = self.placements
        busy = true
        status = "Copying…"
        Task.detached {
            let result = Result { try Organizer.apply(placements, options: options) }
            await MainActor.run {
                self.busy = false
                switch result {
                case .success(let r):
                    self.status = "Done: \(r.summary). Restart FL Studio to see the new folders."
                    if !r.messages.isEmpty { self.errorMessage = r.messages.joined(separator: "\n") }
                    self.scan()
                    self.status = "Done: \(r.summary). Restart FL Studio to see the new folders."
                case .failure(let e):
                    self.errorMessage = e.localizedDescription
                }
            }
        }
    }

    func undo() {
        guard let db = databaseURL else { return }
        do {
            let r = try Organizer.undo(databaseURL: db)
            scan()
            status = "Undone: \(r.summary)"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reveal() {
        guard let url = options?.effectsURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func save(_ placement: Placement, manufacturer: String, categories: [String]) {
        overrides[placement.entry.name] = Override(categories: categories, manufacturer: manufacturer)
        do { try Organizer.saveOverrides(overrides) } catch { errorMessage = error.localizedDescription }
        if let i = placements.firstIndex(where: { $0.id == placement.id }) {
            placements[i].manufacturer = manufacturer
            placements[i].categories = categories
            placements[i].manufacturerBasis = .override
            placements[i].categoryBasis = .override
        }
    }
}
