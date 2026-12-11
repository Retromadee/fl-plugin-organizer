import Foundation

/// How often a plugin appears in FL Studio projects.
public struct PluginUsage: Hashable, Sendable {
    /// Distinct songs that use the plugin (autosaves count toward their song).
    public var projects = 0
    public var lastUsed: Date?
    public init(projects: Int = 0, lastUsed: Date? = nil) {
        self.projects = projects
        self.lastUsed = lastUsed
    }
}

/// Reads `.flp` project files and finds which plugins they use.
///
/// FL Studio stores third-party plugins in a project the same way as in a `.fst` preset
/// (plugin name + plugin file path as text), and its own plugins by name in UTF-16.
public enum UsageScanner {
    /// FL Studio's project folders, e.g. ~/Documents/Image-Line/FL Studio/Projects.
    public static var defaultProjectFolders: [URL] {
        let fm = FileManager.default
        let imageLine = fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Image-Line")
        let apps = (try? fm.contentsOfDirectory(at: imageLine, includingPropertiesForKeys: nil)) ?? []
        return apps.map { $0.appendingPathComponent("Projects") }.filter { fm.fileExists(atPath: $0.path) }
    }

    /// What one project file mentions.
    struct ProjectContents {
        var pluginFiles = Set<String>()   // lowercased file names, e.g. "fabfilter pro-q 4.vst3"
        var names = Set<String>()         // lowercased plugin names
    }

    static func contents(of data: Data) -> ProjectContents {
        var out = ProjectContents()
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            let n = bytes.count
            @inline(__always) func printable(_ b: UInt8) -> Bool { b >= 0x20 && b < 0x7F }

            // ASCII runs: plugin names and file paths of third-party plugins.
            var i = 0
            while i < n {
                guard printable(bytes[i]) else { i += 1; continue }
                let start = i
                while i < n && printable(bytes[i]) { i += 1 }
                let length = i - start
                guard length >= 3, length <= 300 else { continue }
                let s = String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<i]), as: UTF8.self)
                if s.contains("/"), let path = FST.pluginPath(in: [s]) {
                    out.pluginFiles.insert(ScanIndex.fileKey(path))
                } else if !s.contains("/") {
                    let lower = s.lowercased()
                    out.names.insert(lower)
                    out.names.insert(String(lower.dropLast()))   // trailing length byte
                }
            }

            // UTF-16LE runs: names of FL Studio's own plugins.
            for parity in 0..<2 {
                var j = parity
                var run: [UInt8] = []
                while j + 1 < n {
                    let b = bytes[j]
                    if bytes[j + 1] == 0 && printable(b) {
                        run.append(b)
                    } else {
                        if run.count >= 3 && run.count <= 120 { out.names.insert(String(decoding: run, as: UTF8.self).lowercased()) }
                        run.removeAll(keepingCapacity: true)
                    }
                    j += 2
                }
            }
        }
        return out
    }

    /// All `.flp` files under the folders, autosaves included.
    public static func projectFiles(in folders: [URL]) -> [URL] {
        var out: [URL] = []
        var seen = Set<String>()
        for folder in folders {
            guard let walker = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in walker where url.pathExtension.lowercased() == "flp" {
                if seen.insert(url.standardizedFileURL.path).inserted { out.append(url) }
            }
        }
        return out
    }

    /// The song a file belongs to: "saydam (autosaved on 14-11-26 at 20h01)_2.flp" -> "saydam".
    public static func songName(_ url: URL) -> String {
        var name = url.deletingPathExtension().lastPathComponent
        name = name.replacingOccurrences(of: #"\s*\(autosaved on [^)]*\)(_\d+)?$"#, with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: #"_\d+$"#, with: "", options: .regularExpression)
        return name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Number of distinct songs among the files.
    public static func songCount(in folders: [URL]) -> Int {
        Set(projectFiles(in: folders).map(songName)).count
    }

    /// Usage per placement id.
    /// Pass `installedEffects` (Plugin database/Installed/Effects) so every format of a plugin
    /// counts: a song using the AU version counts the same as one using the VST3.
    public static func scan(folders: [URL], placements: [Placement], installedEffects: URL? = nil,
                            progress: ((Int, Int) -> Void)? = nil) -> [String: PluginUsage] {
        let formats = installedEffects.map(ScanIndex.identifiers(installedEffects:)) ?? [:]
        let files = projectFiles(in: folders)
        var usage: [String: PluginUsage] = Dictionary(uniqueKeysWithValues: placements.map { ($0.id, PluginUsage()) })
        var songs: [String: Set<String>] = [:]   // placement id -> songs using it
        // Files shared by several plugins (e.g. Waves' WaveShell) say nothing about which one was used.
        func filesOf(_ p: Placement) -> Set<String> {
            var files = formats[p.entry.name.lowercased()]?.files ?? []
            if let f = p.entry.pluginPath.map(ScanIndex.fileKey) { files.insert(f) }
            return files
        }
        var fileOwners: [String: Int] = [:]
        for p in placements { for f in filesOf(p) { fileOwners[f, default: 0] += 1 } }
        // Names or codes claimed by more than one plugin can't tell them apart either.
        var nameOwners: [String: Int] = [:]
        for p in placements { for n in formats[p.entry.name.lowercased()]?.names ?? [] { nameOwners[n, default: 0] += 1 } }
        let keys = placements.map { p in
            (id: p.id,
             files: filesOf(p).filter { (fileOwners[$0] ?? 0) <= 1 && !$0.contains("waveshell") },
             names: Set([p.entry.name.lowercased(), Classifier.baseName(p.entry.name).lowercased()])
                .union((formats[p.entry.name.lowercased()]?.names ?? []).filter { (nameOwners[$0] ?? 0) <= 1 }))
        }
        // Lookup tables: identifier -> plugins it belongs to.
        var byFile: [String: [Int]] = [:], byName: [String: [Int]] = [:]
        for (k, key) in keys.enumerated() {
            for f in key.files { byFile[f, default: []].append(k) }
            for n in key.names { byName[n, default: []].append(k) }
        }

        // Read and match the project files in parallel; each file's result goes to its own slot.
        struct FileHit { var keys = Set<Int>(); var date: Date? }
        var hits = [FileHit?](repeating: nil, count: files.count)
        let lock = NSLock()
        var done = 0
        hits.withUnsafeMutableBufferPointer { slots in
            let slots = slots
            DispatchQueue.concurrentPerform(iterations: files.count) { i in
                let file = files[i]
                if let data = try? Data(contentsOf: file, options: .mappedIfSafe) {
                    let found = contents(of: data)
                    var hit = FileHit()
                    for f in found.pluginFiles { if let ks = byFile[f] { hit.keys.formUnion(ks) } }
                    for n in found.names { if let ks = byName[n] { hit.keys.formUnion(ks) } }
                    if !hit.keys.isEmpty {
                        hit.date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    }
                    slots[i] = hit
                }
                if let progress {
                    lock.lock(); done += 1; let n = done; lock.unlock()
                    if n % 25 == 0 { progress(n, files.count) }
                }
            }
        }
        for (i, hit) in hits.enumerated() {
            guard let hit, !hit.keys.isEmpty else { continue }
            let song = songName(files[i])
            for k in hit.keys {
                let id = keys[k].id
                songs[id, default: []].insert(song)
                if let date = hit.date, date > (usage[id]?.lastUsed ?? .distantPast) { usage[id]?.lastUsed = date }
            }
        }
        progress?(files.count, files.count)
        for (id, set) in songs { usage[id]?.projects = set.count }
        return usage
    }
}
