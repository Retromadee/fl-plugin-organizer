import Foundation

/// A music app whose projects can be read for plugin usage.
public enum DAW: String, CaseIterable, Hashable, Sendable, Codable {
    case flStudio = "FL Studio", proTools = "Pro Tools", logic = "Logic Pro", ableton = "Ableton Live"

    /// Project file extension.
    public var fileExtension: String {
        switch self {
        case .flStudio: return "flp"
        case .proTools: return "ptx"
        case .logic: return "logicx"
        case .ableton: return "als"
        }
    }

    init?(fileExtension ext: String) {
        guard let daw = DAW.allCases.first(where: { $0.fileExtension == ext.lowercased() }) else { return nil }
        self = daw
    }
}

/// How often a plugin appears in projects.
public struct PluginUsage: Hashable, Sendable {
    /// Distinct songs that use the plugin (autosaves and backups count toward their song).
    public var projects = 0
    public var lastUsed: Date?
    /// Songs per music app.
    public var songsByDAW: [DAW: Int] = [:]
    /// The songs themselves, newest first.
    public var songs: [SongUse] = []
    public init(projects: Int = 0, lastUsed: Date? = nil, songsByDAW: [DAW: Int] = [:]) {
        self.projects = projects
        self.lastUsed = lastUsed
        self.songsByDAW = songsByDAW
    }
}

/// A song that uses a plugin: its newest project file in one music app.
public struct SongUse: Hashable, Sendable, Identifiable {
    public var id: String { "\(daw.rawValue)/\(project.path)" }
    public let name: String
    public let daw: DAW
    /// The project to open or show: the .flp/.ptx/.als file, or the .logicx package.
    public let project: URL
    public let date: Date?
}

/// One readable project file. A Logic project has one per alternative.
public struct ProjectFile: Hashable, Sendable {
    public let url: URL
    public let song: String
    public let daw: DAW
    /// False for an iCloud file whose contents are only online. It isn't read, so nothing downloads.
    public var isDownloaded = true
    /// What a person opens: the file itself, or the .logicx package for Logic.
    public var project: URL {
        daw == .logic ? url.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() : url
    }
    /// Song name as written, e.g. "Saydam" (song is its lowercased form, for grouping).
    public var displayName: String { UsageScanner.displayName(project) }
}

/// Reads project files (FL Studio, Pro Tools, Logic, Ableton) and finds which plugins they use.
///
/// FL Studio and Logic store plugin names and file paths as plain text. Pro Tools sessions are
/// lightly scrambled with a fixed XOR scheme, and Ableton sets are gzipped XML.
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

    static func contents(of data: Data, daw: DAW = .flStudio) -> ProjectContents {
        switch daw {
        case .proTools:
            let bytes = unscrambleProTools(data)
            return bytes.withUnsafeBufferPointer { contents(of: $0, proTools: true) }
        case .ableton:
            return abletonContents(gunzip(data) ?? data)
        case .flStudio, .logic:
            return data.withUnsafeBytes { contents(of: $0.bindMemory(to: UInt8.self), proTools: false) }
        }
    }

    private static let pluginNameTag = try! NSRegularExpression(pattern: #"<PluginName>([^<]{2,120})</PluginName>"#)
    // Pro Tools writes "<name><4-letter maker code reversed>…", e.g. "UADx Pultec EQP-1A EQxDAUNA3U".
    private static let proToolsCode = try! NSRegularExpression(pattern: #"^(.{3,80}?)x[A-Z]{3}[A-Z0-9]"#)

    static func contents(of bytes: UnsafeBufferPointer<UInt8>, proTools: Bool) -> ProjectContents {
        var out = ProjectContents()
        let n = bytes.count
        @inline(__always) func printable(_ b: UInt8) -> Bool { b >= 0x20 && b < 0x7F }

        // ASCII runs: plugin names and file paths of third-party plugins.
        var i = 0
        while i < n {
            guard printable(bytes[i]) else { i += 1; continue }
            let start = i
            while i < n && printable(bytes[i]) { i += 1 }
            let length = i - start
            guard length >= 3, length <= 4000 else { continue }
            let s = String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<i]), as: UTF8.self)
            if s.contains("<PluginName>") {
                for m in pluginNameTag.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                    if let r = Range(m.range(at: 1), in: s) { out.names.insert(s[r].lowercased()) }
                }
            }
            guard length <= 300 else { continue }
            if s.contains("/") {
                // Pro Tools: ".../Plug-Ins/FabFilter Pro-Q 4.aaxplugin" -> "fabfilter pro-q 4"
                if let r = s.range(of: ".aaxplugin", options: .caseInsensitive) {
                    let stem = (String(s[..<r.lowerBound]) as NSString).lastPathComponent.lowercased()
                    if !stem.isEmpty { out.names.insert(stem) }
                }
                if let path = FST.pluginPath(in: [s]) { out.pluginFiles.insert(ScanIndex.fileKey(path)) }
                continue
            }
            let lower = s.lowercased()
            out.names.insert(lower)
            out.names.insert(String(lower.dropLast()))   // trailing length byte
            // Plugin IDs such as "com.waves.aax.RTAS.SHUF.S1 Imager": the name is the last part.
            if lower.hasPrefix("com."), let last = lower.split(separator: ".").last {
                var name = last.trimmingCharacters(in: .whitespaces)
                if name.hasSuffix(" aax") { name = String(name.dropLast(4)) }
                if name.count >= 2 { out.names.insert(name) }
            }
            if proTools, let m = proToolsCode.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
               let r = Range(m.range(at: 1), in: s) {
                out.names.insert(s[r].lowercased())
            }
        }

        // UTF-16LE runs: names of FL Studio's own plugins.
        guard !proTools else { return out }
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
        return out
    }

    // MARK: Pro Tools

    /// Undoes the XOR scrambling of a .ptx session (as documented by the open-source ptformat library).
    static func unscrambleProTools(_ data: Data) -> [UInt8] {
        var d = [UInt8](data)
        guard d.count > 0x14 else { return d }
        let type = d[0x12], value = Int(d[0x13])
        guard type == 0x01 || type == 0x05 else { return d }
        let mul = type == 0x01 ? 53 : 11
        var delta = 0
        for i in 0..<256 where (i * mul) & 0xFF == value {
            delta = type == 0x01 ? i : (256 - i) & 0xFF
            break
        }
        let key = (0..<256).map { UInt8(($0 * delta) & 0xFF) }
        for i in 0x14..<d.count {
            d[i] ^= key[type == 0x01 ? i & 0xFF : (i >> 12) & 0xFF]
        }
        return d
    }

    // MARK: Ableton

    private static let abletonValue = try! NSRegularExpression(
        pattern: #"<(PlugName|Name|FileName) Value="([^"]{2,200})""#)

    static func abletonContents(_ xml: Data) -> ProjectContents {
        var out = ProjectContents()
        let s = String(decoding: xml, as: UTF8.self)
        for m in abletonValue.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let tag = Range(m.range(at: 1), in: s), let value = Range(m.range(at: 2), in: s) else { continue }
            let v = s[value].lowercased()
            if s[tag] == "FileName" {
                if FST.pluginPath(in: ["/" + v]) != nil { out.pluginFiles.insert(ScanIndex.fileKey(v)) }
            } else {
                out.names.insert(v)
            }
        }
        return out
    }

    /// Decompresses a gzip file (Ableton .als).
    static func gunzip(_ data: Data) -> Data? {
        let b = [UInt8](data)
        guard b.count > 18, b[0] == 0x1F, b[1] == 0x8B, b[2] == 8 else { return nil }
        let flags = b[3]
        var i = 10
        if flags & 0x04 != 0 { i += 2 + (Int(b[i]) | Int(b[i + 1]) << 8) }
        if flags & 0x08 != 0 { while i < b.count && b[i] != 0 { i += 1 }; i += 1 }
        if flags & 0x10 != 0 { while i < b.count && b[i] != 0 { i += 1 }; i += 1 }
        if flags & 0x02 != 0 { i += 2 }
        guard i < b.count - 8 else { return nil }
        return try? (Data(b[i..<(b.count - 8)]) as NSData).decompressed(using: .zlib) as Data
    }

    // MARK: Finding projects

    private static let packPattern = try! NSRegularExpression(
        pattern: #"(?i)(^|[ _-])(packs?|samples?|loops|presets|templates|demo projects?)($|[ _-])"#)

    /// Folders of sample packs, loops and templates: their demo projects aren't your songs.
    static func isPackFolder(_ name: String) -> Bool {
        packPattern.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
    }

    /// Every project under the folders: FL Studio autosaves, Pro Tools backups and Logic alternatives included.
    public static func projects(in folders: [URL]) -> [ProjectFile] {
        let fm = FileManager.default
        var out: [ProjectFile] = []
        var seen = Set<String>()
        func add(_ url: URL, song: String, daw: DAW) {
            guard seen.insert(url.standardizedFileURL.path).inserted else { return }
            let status = (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus
            out.append(ProjectFile(url: url, song: song, daw: daw, isDownloaded: status == nil || status == .current))
        }
        for folder in folders {
            guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in walker {
                guard let daw = DAW(fileExtension: url.pathExtension) else {
                    if isPackFolder(url.lastPathComponent),
                       (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                        walker.skipDescendants()
                    }
                    continue
                }
                if daw == .logic {
                    walker.skipDescendants()
                    let alternatives = url.appendingPathComponent("Alternatives")
                    for alt in (try? fm.contentsOfDirectory(at: alternatives, includingPropertiesForKeys: nil)) ?? [] {
                        let data = alt.appendingPathComponent("ProjectData")
                        if fm.fileExists(atPath: data.path) { add(data, song: songName(url), daw: .logic) }
                    }
                } else {
                    add(url, song: songName(url), daw: daw)
                }
            }
        }
        return out
    }

    /// FL Studio projects only (kept for callers that only care about .flp files).
    public static func projectFiles(in folders: [URL]) -> [URL] {
        projects(in: folders).filter { $0.daw == .flStudio }.map(\.url)
    }

    /// iCloud projects whose contents aren't on this Mac, so they can't be read yet.
    public static func cloudOnlyProjects(in folders: [URL]) -> [URL] {
        projects(in: folders).filter { !$0.isDownloaded }.map(\.url)
    }

    /// iCloud Drive, if this Mac uses it.
    public static var iCloudDrive: URL? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The song a file belongs to: "saydam (autosaved on 14-11-26 at 20h01)_2.flp" -> "saydam",
    /// "mix.bak.051.ptx" -> "mix", "Lost [2023-05-01 101010].als" -> "lost".
    public static func songName(_ url: URL) -> String {
        displayName(url).lowercased()
    }

    /// The song name as written, without autosave or backup suffixes.
    public static func displayName(_ url: URL) -> String {
        var name = url.deletingPathExtension().lastPathComponent
        name = name.replacingOccurrences(of: #"\s*\(autosaved on [^)]*\)(_\d+)?$"#, with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: #"\.bak\.\d+$"#, with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: #"\s*\[[^\]]*\]$"#, with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: #"_\d+$"#, with: "", options: .regularExpression)
        return name.trimmingCharacters(in: .whitespaces)
    }

    /// Number of distinct songs among the files.
    public static func songCount(in folders: [URL]) -> Int {
        Set(projects(in: folders).filter(\.isDownloaded).map(\.song)).count
    }

    /// Distinct songs per music app.
    public static func songCounts(in folders: [URL]) -> [DAW: Int] {
        Dictionary(grouping: projects(in: folders).filter(\.isDownloaded), by: \.daw).mapValues { Set($0.map(\.song)).count }
    }

    /// Folders that hold projects, found with Spotlight: one per top-level project folder.
    public static func findProjectFolders() -> [URL] {
        let query = DAW.allCases.map { "kMDItemFSName == \"*.\($0.fileExtension)\"c" }.joined(separator: " || ")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        task.arguments = [query]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return [] }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        task.waitUntilExit()
        return projectRoots(output.split(separator: "\n").map(String.init),
                            home: FileManager.default.homeDirectoryForCurrentUser.path)
    }

    /// Groups project paths into a few top-level folders, e.g. ~/Documents/Mix-Projects.
    static func projectRoots(_ paths: [String], home: String) -> [URL] {
        let skip = ["/Library/", "/.Trash/", "/Applications/", "/System/", "/private/"]
        func isPack(_ path: String) -> Bool { (path as NSString).pathComponents.contains(where: isPackFolder) }
        var roots = Set<String>()
        // iCloud Drive sits inside ~/Library: one entry for all of it.
        let iCloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
        for path in paths where path.hasPrefix(iCloud + "/") && !isPack(path) { roots.insert(iCloud) }
        for path in paths where !skip.contains(where: path.contains) && !isPack(path) {
            let parent = (path as NSString).deletingLastPathComponent
            var parts = (parent as NSString).pathComponents
            var keep: Int
            if parent.hasPrefix(home + "/") || parent == home {
                keep = (home as NSString).pathComponents.count + 2
                // A loose project right in ~/Music or ~/Documents would mean reading that whole folder.
                guard parts.count >= keep else { continue }
            } else if parent.hasPrefix("/Volumes/") {
                keep = 4   // "/", "Volumes", drive, folder
            } else { continue }
            keep = min(keep, parts.count)
            parts = Array(parts.prefix(keep))
            roots.insert(NSString.path(withComponents: parts))
        }
        var out: [String] = []
        for root in roots.sorted(by: { $0.count < $1.count }) where !out.contains(where: { root.hasPrefix($0 + "/") }) {
            out.append(root)
        }
        return out.sorted().map { URL(fileURLWithPath: $0) }
    }

    /// Usage per placement id.
    /// Pass `installedEffects` (Plugin database/Installed/Effects) so every format of a plugin
    /// counts: a song using the AU version counts the same as one using the VST3.
    public static func scan(folders: [URL], placements: [Placement], installedEffects: URL? = nil,
                            progress: ((Int, Int) -> Void)? = nil) -> [String: PluginUsage] {
        let formats = installedEffects.map(ScanIndex.identifiers(installedEffects:)) ?? [:]
        let files = projects(in: folders).filter(\.isDownloaded)
        var usage: [String: PluginUsage] = Dictionary(uniqueKeysWithValues: placements.map { ($0.id, PluginUsage()) })
        var songs: [String: Set<String>] = [:]   // placement id -> songs using it
        var dawSongs: [String: [DAW: Set<String>]] = [:]
        // placement id -> (app, song) -> newest project file for it
        var newest: [String: [String: (file: ProjectFile, date: Date?)]] = [:]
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
                // The plugin file's own name, as Pro Tools' .aaxplugin of the same plugin is called.
                .union(filesOf(p).filter { (fileOwners[$0] ?? 0) <= 1 && !$0.contains("waveshell") }
                    .map { ($0 as NSString).deletingPathExtension })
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
                let file = files[i].url
                // Free each file's temporary strings as soon as it's read, not at the end of the scan.
                autoreleasepool {
                if let data = try? Data(contentsOf: file, options: .mappedIfSafe) {
                    let found = contents(of: data, daw: files[i].daw)
                    var hit = FileHit()
                    for f in found.pluginFiles { if let ks = byFile[f] { hit.keys.formUnion(ks) } }
                    for n in found.names { if let ks = byName[n] { hit.keys.formUnion(ks) } }
                    if !hit.keys.isEmpty {
                        hit.date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    }
                    slots[i] = hit
                }
                }
                if let progress {
                    lock.lock(); done += 1; let n = done; lock.unlock()
                    if n % 25 == 0 { progress(n, files.count) }
                }
            }
        }
        for (i, hit) in hits.enumerated() {
            guard let hit, !hit.keys.isEmpty else { continue }
            let song = files[i].song
            for k in hit.keys {
                let id = keys[k].id
                songs[id, default: []].insert(song)
                dawSongs[id, default: [:]][files[i].daw, default: []].insert(song)
                let key = files[i].daw.rawValue + "/" + song
                if let old = newest[id]?[key], (old.date ?? .distantPast) >= (hit.date ?? .distantPast) {
                } else {
                    newest[id, default: [:]][key] = (files[i], hit.date)
                }
                if let date = hit.date, date > (usage[id]?.lastUsed ?? .distantPast) { usage[id]?.lastUsed = date }
            }
        }
        progress?(files.count, files.count)
        for (id, set) in songs { usage[id]?.projects = set.count }
        for (id, byDAW) in dawSongs { usage[id]?.songsByDAW = byDAW.mapValues(\.count) }
        for (id, songs) in newest {
            usage[id]?.songs = songs.values
                .map { SongUse(name: $0.file.displayName, daw: $0.file.daw, project: $0.file.project, date: $0.date) }
                .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        }
        return usage
    }
}
