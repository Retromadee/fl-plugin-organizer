import Foundation

/// Finds what can be removed for a plugin. Everything goes to the Trash, never deleted outright.
public enum Remover {
    /// Plugin folders searched when uninstalling. Pro Tools' AAX folder is deliberately not here.
    static var pluginRoots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ["VST3", "VST", "Components", "CLAP"].flatMap {
            [URL(fileURLWithPath: "/Library/Audio/Plug-Ins/\($0)"),
             home.appendingPathComponent("Library/Audio/Plug-Ins/\($0)")]
        }
    }

    /// The plugin's preset files in every Effects folder it appears in (with .nfo/.png).
    public static func presetFiles(for p: Placement, effects: URL) -> [URL] {
        let fm = FileManager.default
        let fileNames = ([p.entry.fst] + p.entry.companions).map(\.lastPathComponent)
        var out: [URL] = []
        for folder in Set(p.currentFolders) {
            let dir = folder.isEmpty ? effects : effects.appendingPathComponent(folder)
            for name in fileNames {
                let url = dir.appendingPathComponent(name)
                if fm.fileExists(atPath: url.path) { out.append(url) }
            }
        }
        return out.sorted { $0.path < $1.path }
    }

    public struct Uninstall: Sendable {
        public var bundles: [URL] = []
        /// Why this plugin can't be uninstalled here, if it can't.
        public var blocked: String?
    }

    /// The plugin's own files (VST3 / VST / AU / CLAP). Refuses shared bundles such as WaveShell.
    public static func pluginBundles(for p: Placement, all: [Placement]) -> Uninstall {
        guard let path = p.entry.pluginPath else {
            return findByName(p)
        }
        if !path.hasPrefix("/") {
            return Uninstall(blocked: "Built into FL Studio")
        }
        let file = ScanIndex.fileKey(path)
        if file.contains("waveshell") {
            return Uninstall(blocked: "Shared by many plugins (\((path as NSString).lastPathComponent)). Use the maker's installer.")
        }
        let sharers = all.filter { $0.entry.pluginPath.map(ScanIndex.fileKey) == file }
        if sharers.count > 1 {
            let names = sharers.prefix(3).map(\.entry.name).joined(separator: ", ")
            return Uninstall(blocked: "One file holds several plugins (\(names)…). Use the maker's installer.")
        }
        var result = findByName(p, extraStems: [((path as NSString).lastPathComponent as NSString).deletingPathExtension])
        if FileManager.default.fileExists(atPath: path), !result.bundles.contains(URL(fileURLWithPath: path)) {
            result.bundles.insert(URL(fileURLWithPath: path), at: 0)
        }
        return result
    }

    private static func findByName(_ p: Placement, extraStems: [String] = []) -> Uninstall {
        let fm = FileManager.default
        let stems = Set(([p.entry.name] + extraStems).map { $0.lowercased() })
        var out = Uninstall()
        for root in pluginRoots {
            for url in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
                let stem = url.deletingPathExtension().lastPathComponent.lowercased()
                if stems.contains(stem) { out.bundles.append(url) }
            }
        }
        if out.bundles.isEmpty { out.blocked = "Plugin files not found" }
        return out
    }

    /// Moves files to the Trash. Returns the ones that need an administrator (owned by the system).
    public static func trash(_ urls: [URL]) -> (trashed: [URL], needsAdmin: [URL], failed: [(URL, String)]) {
        var trashed: [URL] = [], admin: [URL] = [], failed: [(URL, String)] = []
        for url in urls {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                trashed.append(url)
            } catch let error as CocoaError where error.code == .fileWriteNoPermission {
                admin.append(url)
            } catch {
                failed.append((url, error.localizedDescription))
            }
        }
        return (trashed, admin, failed)
    }
}
