// Framework-free tests: run with `swift run selftest`.
// Works with only Apple's Command Line Tools (no Xcode, no XCTest, no Swift Testing).
// The same checks live in Tests/ for `swift test`, which runs on GitHub.
import Foundation
@testable import OrganizerCore

var failures = 0
var checks = 0
var current = ""

func check(_ ok: @autoclosure () throws -> Bool, _ what: String, line: Int = #line) {
    checks += 1
    do {
        if try ok() { return }
        print("  FAIL [\(current)] line \(line): \(what)")
    } catch {
        print("  FAIL [\(current)] line \(line): \(what) threw \(error)")
    }
    failures += 1
}

func test(_ name: String, _ body: () throws -> Void) {
    current = name
    let before = failures
    do { try body() } catch {
        print("  FAIL [\(name)] threw \(error)")
        failures += 1
    }
    print(failures == before ? "✓ \(name)" : "✗ \(name)")
}

/// Builds a throwaway plugin database that looks like FL Studio's.
func makeDatabase() throws -> URL {
    let fm = FileManager.default
    let db = fm.temporaryDirectory.appendingPathComponent("fl-selftest-\(UUID().uuidString)/Plugin database")
    let effects = db.appendingPathComponent("Effects")
    let installed = db.appendingPathComponent("Installed/Effects/VST3")
    try fm.createDirectory(at: effects, withIntermediateDirectories: true)
    try fm.createDirectory(at: installed, withIntermediateDirectories: true)

    func fst(_ name: String, path: String, vendor: String) -> Data {
        var d = Data("FLhd\u{0}\u{0}FLdtH\u{1}11.5.5\u{0}".utf8)
        d.append(Data("\u{7}\(name)\u{7}\u{0}\(path)\u{8}\u{0}\(vendor)".utf8))
        return d
    }
    let plugins = [
        ("Pro-Q 4", "/Library/Audio/Plug-Ins/VST3/FabFilter Pro-Q 4.vst3", "FabFilter"),
        ("Mystery Verb", "/Library/Audio/Plug-Ins/VST3/Mystery Verb.vst3", "Valhalla DSP, LLC"),
        ("Zork 9000", "/Library/Audio/Plug-Ins/VST3/Zork 9000.vst3", "AnalogObsession"),
    ]
    for (name, path, vendor) in plugins {
        try fst(name, path: path, vendor: vendor).write(to: effects.appendingPathComponent("\(name).fst"))
        try fst(name, path: path, vendor: vendor).write(to: installed.appendingPathComponent("\(name).fst"))
        try "\u{FEFF}fileversion=2\nps_name=\(name)\nps_file_filename_0=\(path)\nps_file_vendorname_0=\(vendor)\n"
            .write(to: installed.appendingPathComponent("\(name).nfo"), atomically: true, encoding: .utf8)
    }
    return db
}

/// Every file and folder under a directory, with file contents, for before/after comparisons.
func snapshot(_ dir: URL) -> [String: Data] {
    var out: [String: Data] = [:]
    let base = dir.standardizedFileURL.path
    guard let walker = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { return out }
    for case let url as URL in walker where url.lastPathComponent != ".DS_Store" {
        let rel = String(url.standardizedFileURL.path.dropFirst(base.count))
        out[rel] = (try? Data(contentsOf: url)) ?? Data("<dir>".utf8)
    }
    return out
}

print("FL Plugin Organizer self-test\n")

test("reads vendor and plugin path from .fst") {
    let db = try makeDatabase()
    let strings = FST.strings(db.appendingPathComponent("Effects/Pro-Q 4.fst"))
    check(FST.pluginPath(in: strings) == "/Library/Audio/Plug-Ins/VST3/FabFilter Pro-Q 4.vst3", "plugin path")
    check(FST.embeddedVendor(in: strings) == "FabFilter", "embedded vendor")
    check(FST.embeddedVendor(in: ["FLhd", "LittleMicroShift7"], pluginName: "LittleMicroShift") == nil,
          "plugin name is not mistaken for a vendor")
}

test("reads .nfo files with a byte-order mark") {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("selftest-\(UUID()).nfo")
    try "\u{FEFF}fileversion=2\nps_name=Pro-Q 4\nps_file_vendorname_0=FabFilter\n".write(to: url, atomically: true, encoding: .utf8)
    let info = NFO.parse(url)
    check(info["fileversion"] == "2", "first key survives the BOM")
    check(info["ps_file_vendorname_0"] == "FabFilter", "vendor")
}

test("normalizes vendor names") {
    check(Classifier.normalizeVendor("Valhalla DSP, LLC") == "Valhalla DSP", "LLC suffix")
    check(Classifier.normalizeVendor("AnalogObsession") == "Analog Obsession", "alias")
    check(Classifier.normalizeVendor("Universal Audio (UADx)") == "Universal Audio", "UADx")
    check(Classifier.normalizeVendor("Soundtoys") == "Soundtoys", "unchanged")
    check(Classifier.normalizeVendor("  ") == "Unknown", "blank")
}

test("channel-layout suffixes match known plugins") {
    check(Classifier.baseName("C4 Mono") == "C4", "Mono")
    check(Classifier.baseName("Abbey Road TG Mastering Live Stereo") == "Abbey Road TG Mastering", "Live Stereo")
    check(Classifier.baseName("Volcano 2 (Mono)") == "Volcano 2", "(Mono)")
    check(Classifier.known("SSLChannel Mono")?.categories == ["Dynamics", "EQ"], "SSLChannel Mono via Stereo entry")
}

test("guesses categories from names") {
    check(Classifier.keywordCategories(for: "Super Expander") == ["Dynamics"], "expander is not Sound Field")
    check(Classifier.keywordCategories(for: "PanCake 2") == ["Sound Field"], "pan")
    check(Classifier.keywordCategories(for: "Frequency Echo") == ["Delay"], "echo")
    check(Classifier.keywordCategories(for: "Vintage Channel Strip") == ["Dynamics", "EQ"], "channel strip")
    check(Classifier.keywordCategories(for: "Lo-Fi Tape") == ["Harmonic"], "tape")
    check(Classifier.keywordCategories(for: "Zork 9000") == nil, "no match")
}

test("finds VST3 sub-categories inside a binary") {
    var bin = Data(repeating: 1, count: 100)
    bin.append(Data("\0Fx|Dynamics\0".utf8))
    bin.append(Data(repeating: 2, count: 100))
    check(Classifier.subcategoryStrings(in: bin) == ["Fx|Dynamics"], "single string")
    check(Classifier.categories(fromTags: ["Fx|Filter|EQ"]) == ["EQ"], "one category per tag")
}

test("scan classifies every plugin") {
    let db = try makeDatabase()
    let placements = try Organizer.scan(OrganizerOptions(databaseURL: db))
    let byName = Dictionary(uniqueKeysWithValues: placements.map { ($0.entry.name, $0) })
    check(placements.count == 3, "three plugins")
    check(byName["Pro-Q 4"]?.categories == ["EQ"], "Pro-Q 4 category")
    check(byName["Pro-Q 4"]?.manufacturer == "FabFilter", "Pro-Q 4 maker")
    check(byName["Mystery Verb"]?.categories == ["Reverb"], "name match")
    check(byName["Mystery Verb"]?.manufacturer == "Valhalla DSP", "vendor from FL scan, cleaned")
    check(byName["Zork 9000"]?.categories == ["Effect"], "fallback category")
    check(byName["Zork 9000"]?.categoryBasis == .fallback, "marked as a guess")
}

test("your edits win") {
    let db = try makeDatabase()
    let options = OrganizerOptions(databaseURL: db,
                                   overrides: ["zork 9000": Override(categories: ["Meter"], manufacturer: "Zork Inc")])
    let zork = try Organizer.scan(options).first { $0.entry.name == "Zork 9000" }
    check(zork?.categories == ["Meter"], "category")
    check(zork?.manufacturer == "Zork Inc", "manufacturer")
}

test("existing folders are respected") {
    let db = try makeDatabase()
    let fm = FileManager.default
    let effects = db.appendingPathComponent("Effects")
    for dir in ["By Category/Weird Stuff", "By Manufacturer/Zork Labs"] {
        try fm.createDirectory(at: effects.appendingPathComponent(dir), withIntermediateDirectories: true)
        try fm.copyItem(at: effects.appendingPathComponent("Zork 9000.fst"),
                        to: effects.appendingPathComponent("\(dir)/Zork 9000.fst"))
    }
    let options = OrganizerOptions(databaseURL: db)
    let zork = try Organizer.scan(options).first { $0.entry.name == "Zork 9000" }
    check(zork?.categories == ["Weird Stuff"], "your category folder")
    check(zork?.manufacturer == "Zork Labs", "your manufacturer folder")
    check(zork?.categoryBasis == .existing, "marked as your folders")
    check(zork?.currentFolders.contains("By Manufacturer/Zork Labs") == true, "current folders")
    check(Organizer.folderTree(effects: effects).map(\.name) == ["By Category", "By Manufacturer"], "folder tree")

    // Organizing must not touch anything that's already in place.
    let zorkCopy = effects.appendingPathComponent("By Category/Weird Stuff/Zork 9000.fst")
    let before = try Data(contentsOf: zorkCopy)
    _ = try Organizer.apply(try Organizer.scan(options), options: options)
    check(try Data(contentsOf: zorkCopy) == before, "existing copy unchanged")
    check(!fm.fileExists(atPath: effects.appendingPathComponent("By Category/Effect/Zork 9000.fst").path),
          "not re-filed into a guessed category")
}

test("organize then undo restores everything") {
    let db = try makeDatabase()
    let fm = FileManager.default
    let effects = db.appendingPathComponent("Effects")
    let before = snapshot(effects)
    let options = OrganizerOptions(databaseURL: db, moveOriginalsToDefault: true)

    let report = try Organizer.apply(try Organizer.scan(options), options: options)
    check(report.copied == 6, "6 copies (3 plugins x 2 folders), got \(report.copied)")
    check(report.moved == 3, "3 originals moved, got \(report.moved)")
    check(fm.fileExists(atPath: effects.appendingPathComponent("By Category/EQ/Pro-Q 4.fst").path), "category copy")
    check(fm.fileExists(atPath: effects.appendingPathComponent("By Manufacturer/FabFilter/Pro-Q 4.fst").path), "maker copy")
    check(fm.fileExists(atPath: effects.appendingPathComponent("Default/Pro-Q 4.fst").path), "moved to Default")
    check(!fm.fileExists(atPath: effects.appendingPathComponent("Pro-Q 4.fst").path), "root is clean")

    let again = try Organizer.apply(try Organizer.scan(options), options: options)
    check(again.copied == 0, "second run copies nothing")

    // A file and an empty folder the user made themselves must survive undo.
    let mine = effects.appendingPathComponent("By Category/EQ/My Own.fst")
    try Data("x".utf8).write(to: mine)
    let myFolder = effects.appendingPathComponent("By Manufacturer/My Empty Folder")
    try fm.createDirectory(at: myFolder, withIntermediateDirectories: true)

    _ = try Organizer.undo(databaseURL: db)
    check(fm.fileExists(atPath: mine.path), "your file survives undo")
    check(fm.fileExists(atPath: myFolder.path), "your empty folder survives undo")
    try fm.removeItem(at: mine)
    try fm.removeItem(at: myFolder)
    Organizer.pruneEmptyFolders(effects.appendingPathComponent("By Category"))
    Organizer.pruneEmptyFolders(effects.appendingPathComponent("By Manufacturer"))
    check(snapshot(effects) == before, "Effects folder identical to before")
    check(!Organizer.canUndo(databaseURL: db), "nothing left to undo")
}

test("custom folder names") {
    let db = try makeDatabase()
    let fm = FileManager.default
    let effects = db.appendingPathComponent("Effects")
    let options = OrganizerOptions(databaseURL: db, categoryFolderName: "FX Types", manufacturerFolderName: "Brands")
    _ = try Organizer.apply(try Organizer.scan(options), options: options)
    check(fm.fileExists(atPath: effects.appendingPathComponent("FX Types/EQ/Pro-Q 4.fst").path), "FX Types folder")
    check(fm.fileExists(atPath: effects.appendingPathComponent("Brands/FabFilter/Pro-Q 4.fst").path), "Brands folder")
    check(!fm.fileExists(atPath: effects.appendingPathComponent("By Category").path), "default name not used")
}

test("all installed effects") {
    let db = try makeDatabase()
    let placements = try Organizer.scan(OrganizerOptions(databaseURL: db, source: .installed))
    check(placements.count == 3, "three plugins")
    check(placements.allSatisfy { $0.entry.companions.contains { $0.pathExtension == "nfo" } }, ".nfo copied along")
}

test("helpful errors") {
    let missing = URL(fileURLWithPath: "/nonexistent/Plugin database")
    do {
        _ = try Organizer.scan(OrganizerOptions(databaseURL: missing))
        check(false, "should throw for a missing database")
    } catch OrganizerError.databaseNotFound {
        check(true, "databaseNotFound")
    }
    let db = try makeDatabase()
    do {
        _ = try Organizer.undo(databaseURL: db)
        check(false, "should throw with nothing to undo")
    } catch OrganizerError.nothingToUndo {
        check(true, "nothingToUndo")
    }
}

print("\n\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
