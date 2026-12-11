import Foundation

/// Finds what can be removed for a plugin. Everything goes to the Trash, never deleted outright.
public enum Remover {
    /// Plugin folders searched when uninstalling or measuring size.
    /// Pro Tools' AAX folder is only included when asked for.
    static func pluginRoots(includeAAX: Bool = false) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var roots = ["VST3", "VST", "Components", "CLAP"].flatMap {
            [URL(fileURLWithPath: "/Library/Audio/Plug-Ins/\($0)"),
             home.appendingPathComponent("Library/Audio/Plug-Ins/\($0)")]
        }
        if includeAAX { roots.append(URL(fileURLWithPath: "/Library/Application Support/Avid/Audio/Plug-Ins")) }
        return roots
    }

    /// Everything inside the plugin folders, listed once.
    static func installedBundles(includeAAX: Bool) -> [URL] {
        pluginRoots(includeAAX: includeAAX).flatMap {
            (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? []
        }
    }

    /// The plugin's preset files in every Effects folder it appears in (with .nfo/.png).
    public static func presetFiles(for p: Placement, effects: URL, only folders: [String]? = nil) -> [URL] {
        let fm = FileManager.default
        let fileNames = ([p.entry.fst] + p.entry.companions).map(\.lastPathComponent)
        var out: [URL] = []
        for folder in Set(folders ?? p.currentFolders) {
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
    public static func pluginBundles(for p: Placement, all: [Placement], includeAAX: Bool = false,
                                     installed: [URL]? = nil) -> Uninstall {
        let installed = installed ?? installedBundles(includeAAX: includeAAX)
        guard let path = p.entry.pluginPath else {
            return findByName(p, in: installed)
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
        var result = findByName(p, in: installed, extraStems: [((path as NSString).lastPathComponent as NSString).deletingPathExtension])
        if FileManager.default.fileExists(atPath: path), !result.bundles.contains(URL(fileURLWithPath: path)) {
            result.bundles.insert(URL(fileURLWithPath: path), at: 0)
        }
        return result
    }

    private static func findByName(_ p: Placement, in installed: [URL], extraStems: [String] = []) -> Uninstall {
        let stems = Set(([p.entry.name] + extraStems).map { $0.lowercased() })
        var out = Uninstall()
        for url in installed where stems.contains(url.deletingPathExtension().lastPathComponent.lowercased()) {
            out.bundles.append(url)
        }
        if out.bundles.isEmpty { out.blocked = "Plugin files not found" }
        return out
    }

    /// Space a file or bundle takes on disk.
    public static func diskSize(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
        func size(_ u: URL) -> Int64 {
            guard let v = try? u.resourceValues(forKeys: keys) else { return 0 }
            return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        guard isDir.boolValue else { return size(url) }
        var total: Int64 = 0
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        while let item = walker?.nextObject() as? URL { total += size(item) }
        return total
    }

    public static func diskSize(_ urls: [URL]) -> Int64 { urls.reduce(0) { $0 + diskSize($1) } }

    /// Disk space of each plugin's own files, every format (VST3, AU, VST, CLAP, AAX) together.
    /// Plugins whose files are shared (Waves' WaveShell) or built into FL Studio are left out.
    public static func sizes(of placements: [Placement]) -> [String: Int64] {
        let installed = installedBundles(includeAAX: true)
        var results = [Int64?](repeating: nil, count: placements.count)
        results.withUnsafeMutableBufferPointer { slots in
            let slots = slots
            DispatchQueue.concurrentPerform(iterations: placements.count) { i in
                let u = pluginBundles(for: placements[i], all: placements, includeAAX: true, installed: installed)
                guard !u.bundles.isEmpty else { return }
                slots[i] = diskSize(u.bundles)
            }
        }
        var out: [String: Int64] = [:]
        for (i, size) in results.enumerated() { if let size { out[placements[i].id] = size } }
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
