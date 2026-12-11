import Foundation

public enum Organizer {
    public static let categoryFolder = "By Category"
    public static let manufacturerFolder = "By Manufacturer"
    public static let defaultFolder = "Default"
    static let manifestName = ".fl-plugin-organizer.json"

    // MARK: Locations

    /// FL Studio's plugin database, e.g. ~/Documents/Image-Line/FL Studio/Presets/Plugin database.
    public static func defaultDatabaseURL() -> URL? {
        let fm = FileManager.default
        let imageLine = fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Image-Line")
        let preferred = imageLine.appendingPathComponent("FL Studio/Presets/Plugin database")
        if fm.fileExists(atPath: preferred.path) { return preferred }
        let others = (try? fm.contentsOfDirectory(at: imageLine, includingPropertiesForKeys: nil)) ?? []
        return others
            .map { $0.appendingPathComponent("Presets/Plugin database") }
            .filter { fm.fileExists(atPath: $0.path) }
            .sorted { $0.path > $1.path }
            .first
    }

    /// Where your corrections are saved; shared by the app and the CLI.
    public static var overridesURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("FL Plugin Organizer/overrides.json")
    }

    public static func loadOverrides(from url: URL = overridesURL) -> [String: Override] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Override].self, from: data)) ?? [:]
    }

    public static func saveOverrides(_ overrides: [String: Override], to url: URL = overridesURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(overrides).write(to: url, options: .atomic)
    }

    // MARK: Scan

    public static func scan(_ options: OrganizerOptions) throws -> [Placement] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: options.effectsURL.path) else {
            throw OrganizerError.databaseNotFound(options.databaseURL)
        }
        let index = ScanIndex(installedEffects: options.installedEffectsURL)
        let entries = findEntries(options, index: index)
        if entries.isEmpty {
            throw OrganizerError.noPresets(options.source == .favorites ? options.effectsURL : options.installedEffectsURL)
        }
        let overrides = Dictionary(options.overrides.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a })
        return entries.map { classify($0, index: index, overrides: overrides) }
            .sorted { $0.entry.name.localizedCaseInsensitiveCompare($1.entry.name) == .orderedAscending }
    }

    static func findEntries(_ options: OrganizerOptions, index: ScanIndex) -> [PluginEntry] {
        var dirs: [URL]
        switch options.source {
        case .favorites:
            dirs = [options.effectsURL, options.effectsURL.appendingPathComponent(defaultFolder)]
        case .installed:
            // First format wins when a plugin exists in several.
            dirs = ["VST3", "CLAP", "VST", "AudioUnit", "Fruity", "New"]
                .map { options.installedEffectsURL.appendingPathComponent($0) }
        }
        var seen = Set<String>()
        var out: [PluginEntry] = []
        let fm = FileManager.default
        for dir in dirs {
            guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for fst in files.sorted(by: { $0.path < $1.path }) where fst.pathExtension.lowercased() == "fst" {
                let stem = fst.deletingPathExtension().lastPathComponent
                guard seen.insert(stem.lowercased()).inserted else { continue }
                let companions = ["nfo", "png"]
                    .map { dir.appendingPathComponent(stem).appendingPathExtension($0) }
                    .filter { fm.fileExists(atPath: $0.path) }
                let strings = FST.strings(fst)
                var path = FST.pluginPath(in: strings)
                var vendor: String?
                if let nfo = companions.first(where: { $0.pathExtension == "nfo" }) {
                    let info = NFO.parse(nfo)
                    vendor = info["ps_file_vendorname_0"]
                    path = path ?? info["ps_file_filename_0"]
                }
                if vendor == nil, let path { vendor = index.vendorByFile[ScanIndex.fileKey(path)] }
                vendor = vendor ?? index.vendorByName[stem.lowercased()] ?? FST.embeddedVendor(in: strings, pluginName: stem)
                path = path ?? index.fileByName[stem.lowercased()]
                out.append(PluginEntry(name: stem, fst: fst, companions: companions, vendor: vendor, pluginPath: path))
            }
        }
        return out
    }

    static func classify(_ entry: PluginEntry, index: ScanIndex, overrides: [String: Override]) -> Placement {
        let key = entry.name.lowercased()
        let base = Classifier.baseName(entry.name).lowercased()
        let override = overrides[key] ?? overrides[base]
        let known = Classifier.known(entry.name)

        var manufacturer = "Unknown"
        var mBasis = Basis.fallback
        if let m = override?.manufacturer, !m.isEmpty {
            manufacturer = m; mBasis = .override
        } else if let m = known?.manufacturer {
            manufacturer = m; mBasis = .known
        } else if let v = entry.vendor, !v.isEmpty {
            manufacturer = Classifier.normalizeVendor(v); mBasis = .metadata
        } else if let v = Classifier.vendorFromName(entry.name) {
            manufacturer = v; mBasis = .keyword
        }

        var categories: [String] = []
        var cBasis = Basis.fallback
        if let c = override?.categories, !c.isEmpty {
            categories = c; cBasis = .override
        } else if let c = known?.categories, !c.isEmpty {
            categories = c; cBasis = .known
        } else if let path = entry.pluginPath, path.hasPrefix("/"),
                  case let c = Classifier.metadataCategories(bundlePath: path), !c.isEmpty {
            categories = c; cBasis = .metadata
        } else if let c = Classifier.keywordCategories(for: entry.name) {
            categories = c; cBasis = .keyword
        } else {
            categories = [Categories.fallback]
        }
        return Placement(entry: entry, manufacturer: manufacturer, categories: categories,
                         manufacturerBasis: mBasis, categoryBasis: cBasis)
    }

    // MARK: Apply / undo

    struct Manifest: Codable {
        var version = 1
        var created: [String] = []          // paths relative to Effects
        var moved: [[String]] = []          // [from, to], relative to Effects
    }

    /// Copies each preset into `By Category/<category>` and `By Manufacturer/<maker>`.
    /// Never deletes anything; existing files are kept unless `overwrite` is set.
    public static func apply(_ placements: [Placement], options: OrganizerOptions) throws -> RunReport {
        let fm = FileManager.default
        let effects = options.effectsURL
        var manifest = readManifest(effects) ?? Manifest()
        var created = Set(manifest.created)
        var report = RunReport()

        for p in placements {
            var targets = p.categories.map { "\(categoryFolder)/\(Classifier.folderName($0))" }
            targets.append("\(manufacturerFolder)/\(Classifier.folderName(p.manufacturer))")
            for folder in targets {
                let dir = effects.appendingPathComponent(folder, isDirectory: true)
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                for file in [p.entry.fst] + p.entry.companions {
                    let dest = dir.appendingPathComponent(file.lastPathComponent)
                    let rel = "\(folder)/\(file.lastPathComponent)"
                    if fm.fileExists(atPath: dest.path) {
                        guard options.overwrite else { report.skipped += 1; continue }
                        try fm.removeItem(at: dest)
                    } else {
                        created.insert(rel)
                    }
                    try fm.copyItem(at: file, to: dest)
                    report.copied += 1
                }
            }
        }

        if options.moveOriginalsToDefault && options.source == .favorites {
            let defaultDir = effects.appendingPathComponent(defaultFolder, isDirectory: true)
            try fm.createDirectory(at: defaultDir, withIntermediateDirectories: true)
            for p in placements where p.entry.fst.deletingLastPathComponent().standardizedFileURL == effects.standardizedFileURL {
                for file in [p.entry.fst] + p.entry.companions {
                    let dest = defaultDir.appendingPathComponent(file.lastPathComponent)
                    if fm.fileExists(atPath: dest.path) {
                        report.messages.append("Kept \(file.lastPathComponent) in place: Default already has one.")
                        continue
                    }
                    try fm.moveItem(at: file, to: dest)
                    manifest.moved.append([file.lastPathComponent, "\(defaultFolder)/\(file.lastPathComponent)"])
                    report.moved += 1
                }
            }
        }

        manifest.created = created.sorted()
        try writeManifest(manifest, effects)
        return report
    }

    public static func canUndo(databaseURL: URL) -> Bool {
        readManifest(databaseURL.appendingPathComponent("Effects")) != nil
    }

    /// Removes only the files this tool created and moves originals back.
    public static func undo(databaseURL: URL) throws -> RunReport {
        let fm = FileManager.default
        let effects = databaseURL.appendingPathComponent("Effects", isDirectory: true)
        guard let manifest = readManifest(effects) else { throw OrganizerError.nothingToUndo }
        var report = RunReport()
        for rel in manifest.created {
            let url = effects.appendingPathComponent(rel)
            if fm.fileExists(atPath: url.path) {
                try fm.removeItem(at: url)
                report.removed += 1
            }
        }
        for pair in manifest.moved where pair.count == 2 {
            let from = effects.appendingPathComponent(pair[1])
            let to = effects.appendingPathComponent(pair[0])
            if fm.fileExists(atPath: from.path) && !fm.fileExists(atPath: to.path) {
                try fm.moveItem(at: from, to: to)
                report.moved += 1
            }
        }
        for top in [categoryFolder, manufacturerFolder, defaultFolder] {
            pruneEmptyFolders(effects.appendingPathComponent(top))
        }
        try? fm.removeItem(at: effects.appendingPathComponent(manifestName))
        return report
    }

    static func readManifest(_ effects: URL) -> Manifest? {
        guard let data = try? Data(contentsOf: effects.appendingPathComponent(manifestName)) else { return nil }
        return try? JSONDecoder().decode(Manifest.self, from: data)
    }

    static func writeManifest(_ manifest: Manifest, _ effects: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(manifest).write(to: effects.appendingPathComponent(manifestName), options: .atomic)
    }

    /// Deletes folders that hold nothing but Finder's .DS_Store.
    static func pruneEmptyFolders(_ dir: URL) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
        for item in items where (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            pruneEmptyFolders(item)
        }
        let rest = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0 != ".DS_Store" }
        if rest.isEmpty { try? fm.removeItem(at: dir) }
    }
}
