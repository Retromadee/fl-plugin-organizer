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

    static func contents(of data: Data, daw: DAW = .flStudio, lengths: NameLengths? = nil) -> ProjectContents {
        switch daw {
        case .proTools:
            let bytes = unscrambleProTools(data)
            return bytes.withUnsafeBufferPointer { contents(of: $0, proTools: true, lengths: lengths) }
        case .ableton:
            return abletonContents(gunzip(data) ?? data)
        case .flStudio, .logic:
            return data.withUnsafeBytes { contents(of: $0.bindMemory(to: UInt8.self), proTools: false, lengths: lengths) }
        }
    }

    private static let pluginNameTag = try! NSRegularExpression(pattern: #"<PluginName>([^<]{2,120})</PluginName>"#)
    // Pro Tools writes "<name><4-letter maker code reversed>…", e.g. "UADx Pultec EQP-1A EQxDAUNA3U".
    private static let proToolsCode = try! NSRegularExpression(pattern: #"^(.{3,80}?)x[A-Z]{3}[A-Z0-9]"#)

    /// Lengths (in bytes) of the plugin names being looked for. Text of any other length can't match,
    /// so it's skipped without ever being turned into a string: that keeps memory use low.
    struct NameLengths {
        let lengths: Set<Int>
        func wants(_ n: Int) -> Bool { lengths.contains(n) }
    }

    @inline(__always) private static func lower(_ b: UInt8) -> UInt8 { (b >= 0x41 && b <= 0x5A) ? b | 0x20 : b }

    /// True if the bytes contain a plugin file extension such as ".vst3", ".component" or ".aaxplugin".
    private static func hasPluginExtension(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ end: Int) -> Bool {
        let exts: [[UInt8]] = [Array(".vst".utf8), Array(".component".utf8), Array(".clap".utf8),
                               Array(".dylib".utf8), Array(".aaxplugin".utf8)]
        var i = start
        while i < end {
            if bytes[i] == 0x2E {   // "."
                for ext in exts where i + ext.count <= end {
                    var same = true
                    for k in 1..<ext.count where lower(bytes[i + k]) != ext[k] { same = false; break }
                    if same { return true }
                }
            }
            i += 1
        }
        return false
    }

    /// Pro Tools' "<name>x<maker code>": an "x" followed by three capitals.
    private static func hasProToolsCode(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ end: Int) -> Bool {
        var i = start + 3
        while i + 3 < end {
            if bytes[i] == 0x78, (0x41...0x5A).contains(bytes[i + 1]), (0x41...0x5A).contains(bytes[i + 2]),
               (0x41...0x5A).contains(bytes[i + 3]) { return true }
            i += 1
        }
        return false
    }

    private static func starts(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ end: Int, with prefix: StaticString) -> Bool {
        let p = UnsafeBufferPointer(start: prefix.utf8Start, count: prefix.utf8CodeUnitCount)
        guard end - start >= p.count else { return false }
        for k in 0..<p.count where lower(bytes[start + k]) != p[k] { return false }
        return true
    }

    private static func contains(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ end: Int, _ needle: StaticString) -> Bool {
        let p = UnsafeBufferPointer(start: needle.utf8Start, count: needle.utf8CodeUnitCount)
        guard end - start >= p.count else { return false }
        var i = start
        while i + p.count <= end {
            if bytes[i] == p[0] {
                var same = true
                for k in 1..<p.count where bytes[i + k] != p[k] { same = false; break }
                if same { return true }
            }
            i += 1
        }
        return false
    }

    /// Finds plugin names and plugin file names in a project's bytes.
    /// With `lengths`, only text that could be one of those names is kept.
    static func contents(of bytes: UnsafeBufferPointer<UInt8>, proTools: Bool, lengths: NameLengths? = nil) -> ProjectContents {
        var out = ProjectContents()
        let n = bytes.count
        @inline(__always) func printable(_ b: UInt8) -> Bool { b >= 0x20 && b < 0x7F }
        func want(_ count: Int) -> Bool { lengths?.wants(count) ?? true }

        // ASCII runs: plugin names and file paths of third-party plugins.
        var i = 0
        while i < n {
            guard printable(bytes[i]) else { i += 1; continue }
            let start = i
            while i < n && printable(bytes[i]) { i += 1 }
            let length = i - start
            guard length >= 3, length <= 4000 else { continue }
            func text() -> String { String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<i]), as: UTF8.self) }

            if length > 24, contains(bytes, start, i, "<PluginName>") {
                let s = text()
                for m in pluginNameTag.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                    if let r = Range(m.range(at: 1), in: s) { out.names.insert(s[r].lowercased()) }
                }
            }
            guard length <= 300 else { continue }
            if contains(bytes, start, i, "/") {
                guard hasPluginExtension(bytes, start, i) else { continue }
                let s = text()
                // Pro Tools: ".../Plug-Ins/FabFilter Pro-Q 4.aaxplugin" -> "fabfilter pro-q 4"
                if let r = s.range(of: ".aaxplugin", options: .caseInsensitive) {
                    let stem = (String(s[..<r.lowerBound]) as NSString).lastPathComponent.lowercased()
                    if !stem.isEmpty { out.names.insert(stem) }
                }
                if let path = FST.pluginPath(in: [s]) { out.pluginFiles.insert(ScanIndex.fileKey(path)) }
                continue
            }
            // The text itself, or without its last byte (presets end names with a length byte).
            if want(length) || want(length - 1) {
                let lower = text().lowercased()
                if want(length) { out.names.insert(lower) }
                if want(length - 1) { out.names.insert(String(lower.dropLast())) }
            }
            // Plugin IDs such as "com.waves.aax.RTAS.SHUF.S1 Imager": the name is the last part.
            if starts(bytes, start, i, with: "com.") {
                let lower = text().lowercased()
                if let last = lower.split(separator: ".").last {
                    var name = last.trimmingCharacters(in: .whitespaces)
                    if name.hasSuffix(" aax") { name = String(name.dropLast(4)) }
                    if name.count >= 2 { out.names.insert(name) }
                }
            }
            if proTools, hasProToolsCode(bytes, start, i) {
                let s = text()
                if let m = proToolsCode.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
                   let r = Range(m.range(at: 1), in: s) {
                    out.names.insert(s[r].lowercased())
                }
            }
        }

        // UTF-16LE runs: names of FL Studio's own plugins.
        guard !proTools else { return out }
        for parity in 0..<2 {
            var j = parity
            var runStart = -1, runCount = 0
            func flush() {
                if runCount >= 3 && runCount <= 120 && want(runCount) {
                    var ascii = [UInt8](); ascii.reserveCapacity(runCount)
                    var k = runStart
                    for _ in 0..<runCount { ascii.append(bytes[k]); k += 2 }
                    out.names.insert(String(decoding: ascii, as: UTF8.self).lowercased())
                }
                runStart = -1; runCount = 0
            }
            while j + 1 < n {
                if bytes[j + 1] == 0 && printable(bytes[j]) {
                    if runStart < 0 { runStart = j }
                    runCount += 1
                } else {
                    flush()
                }
                j += 2
            }
            flush()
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
            // Free each file's temporary objects right away: these folders can hold many thousands of files.
            while let next = autoreleasepool(invoking: { walker.nextObject() as? URL }) { autoreleasepool {
                let url = next
                guard let daw = DAW(fileExtension: url.pathExtension) else {
                    if isPackFolder(url.lastPathComponent),
                       (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                        walker.skipDescendants()
                    }
                    return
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
            } }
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
    /// Everything one pass over the project folders tells us.
    public struct Report: Sendable {
        public var usage: [String: PluginUsage] = [:]
        /// Distinct songs that were read, in total and per music app.
        public var songs = 0
        public var songsByDAW: [DAW: Int] = [:]
        /// iCloud projects not on this Mac, so not read.
        public var cloudOnly: [URL] = []
    }

    /// Walks the folders once and returns usage plus song counts.
    public static func report(folders: [URL], placements: [Placement], installedEffects: URL? = nil,
                              progress: ((Int, Int) -> Void)? = nil) -> Report {
        let all = projects(in: folders)
        let readable = all.filter(\.isDownloaded)
        var r = Report()
        r.usage = scan(files: readable, placements: placements, installedEffects: installedEffects, progress: progress)
        r.songs = Set(readable.map(\.song)).count
        r.songsByDAW = Dictionary(grouping: readable, by: \.daw).mapValues { Set($0.map(\.song)).count }
        r.cloudOnly = all.filter { !$0.isDownloaded }.map(\.url)
        return r
    }

    public static func scan(folders: [URL], placements: [Placement], installedEffects: URL? = nil,
                            progress: ((Int, Int) -> Void)? = nil) -> [String: PluginUsage] {
        scan(files: projects(in: folders).filter(\.isDownloaded), placements: placements,
             installedEffects: installedEffects, progress: progress)
    }

    static func scan(files: [ProjectFile], placements: [Placement], installedEffects: URL?,
                     progress: ((Int, Int) -> Void)?) -> [String: PluginUsage] {
        let formats = installedEffects.map(ScanIndex.identifiers(installedEffects:)) ?? [:]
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

        let lengths = NameLengths(lengths: Set(byName.keys.map(\.utf8.count)))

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
                    let found = contents(of: data, daw: files[i].daw, lengths: lengths)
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
