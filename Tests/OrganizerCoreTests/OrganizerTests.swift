import Foundation
import Testing
@testable import OrganizerCore

/// Builds a throwaway plugin database that looks like FL Studio's.
private func makeDatabase() throws -> URL {
    let fm = FileManager.default
    let db = fm.temporaryDirectory.appendingPathComponent("fl-org-\(UUID().uuidString)/Plugin database")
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

@Test func readsVendorAndPathFromFST() throws {
    let db = try makeDatabase()
    let strings = FST.strings(db.appendingPathComponent("Effects/Pro-Q 4.fst"))
    #expect(FST.pluginPath(in: strings) == "/Library/Audio/Plug-Ins/VST3/FabFilter Pro-Q 4.vst3")
    #expect(FST.embeddedVendor(in: strings) == "FabFilter")
}

@Test func normalizesVendorNames() {
    #expect(Classifier.normalizeVendor("Valhalla DSP, LLC") == "Valhalla DSP")
    #expect(Classifier.normalizeVendor("AnalogObsession") == "Analog Obsession")
    #expect(Classifier.normalizeVendor("Universal Audio (UADx)") == "Universal Audio")
    #expect(Classifier.normalizeVendor("Soundtoys") == "Soundtoys")
}

@Test func keywordCategories() {
    #expect(Classifier.keywordCategories(for: "Super Expander") == ["Dynamics"])
    #expect(Classifier.keywordCategories(for: "PanCake 2") == ["Sound Field"])
    #expect(Classifier.keywordCategories(for: "Frequency Echo") == ["Delay"])
    #expect(Classifier.keywordCategories(for: "Vintage Channel Strip") == ["Dynamics", "EQ"])
    #expect(Classifier.keywordCategories(for: "Lo-Fi Tape") == ["Harmonic"])
    #expect(Classifier.keywordCategories(for: "Zork 9000") == nil)
}

@Test func scanClassifiesEverything() throws {
    let db = try makeDatabase()
    let placements = try Organizer.scan(OrganizerOptions(databaseURL: db))
    let byName = Dictionary(uniqueKeysWithValues: placements.map { ($0.entry.name, $0) })
    #expect(byName["Pro-Q 4"]?.categories == ["EQ"])
    #expect(byName["Pro-Q 4"]?.manufacturer == "FabFilter")
    #expect(byName["Mystery Verb"]?.categories == ["Reverb"])
    #expect(byName["Mystery Verb"]?.manufacturer == "Valhalla DSP")
    #expect(byName["Zork 9000"]?.categories == ["Effect"])
    #expect(byName["Zork 9000"]?.categoryBasis == .fallback)
    #expect(byName["Zork 9000"]?.manufacturer == "Analog Obsession")
}

@Test func overridesWin() throws {
    let db = try makeDatabase()
    let options = OrganizerOptions(databaseURL: db, overrides: ["zork 9000": Override(categories: ["Meter"], manufacturer: "Zork Inc")])
    let zork = try Organizer.scan(options).first { $0.entry.name == "Zork 9000" }
    #expect(zork?.categories == ["Meter"])
    #expect(zork?.manufacturer == "Zork Inc")
}

@Test func applyThenUndoRestoresEverything() throws {
    let db = try makeDatabase()
    let fm = FileManager.default
    let effects = db.appendingPathComponent("Effects")
    let before = Set(try fm.contentsOfDirectory(atPath: effects.path))
    let options = OrganizerOptions(databaseURL: db, moveOriginalsToDefault: true)

    let report = try Organizer.apply(try Organizer.scan(options), options: options)
    #expect(report.copied == 6)
    #expect(report.moved == 3)
    #expect(fm.fileExists(atPath: effects.appendingPathComponent("By Category/EQ/Pro-Q 4.fst").path))
    #expect(fm.fileExists(atPath: effects.appendingPathComponent("By Manufacturer/FabFilter/Pro-Q 4.fst").path))
    #expect(fm.fileExists(atPath: effects.appendingPathComponent("Default/Pro-Q 4.fst").path))
    #expect(!fm.fileExists(atPath: effects.appendingPathComponent("Pro-Q 4.fst").path))

    // Running again (now reading from Default) adds nothing new.
    let again = try Organizer.apply(try Organizer.scan(options), options: options)
    #expect(again.copied == 0)

    // A file the user put there themselves must survive undo.
    let mine = effects.appendingPathComponent("By Category/EQ/My Own.fst")
    try Data("x".utf8).write(to: mine)

    _ = try Organizer.undo(databaseURL: db)
    #expect(fm.fileExists(atPath: mine.path))
    try fm.removeItem(at: mine)
    Organizer.pruneEmptyFolders(effects.appendingPathComponent("By Category"))
    let after = Set(try fm.contentsOfDirectory(atPath: effects.path))
    #expect(after == before)
}

@Test func installedModeReadsScanFolder() throws {
    let db = try makeDatabase()
    let placements = try Organizer.scan(OrganizerOptions(databaseURL: db, source: .installed))
    #expect(placements.count == 3)
    #expect(placements.allSatisfy { $0.entry.companions.contains { $0.pathExtension == "nfo" } })
}

@Test func existingFoldersAreRespected() throws {
    let db = try makeDatabase()
    let fm = FileManager.default
    let effects = db.appendingPathComponent("Effects")
    // The user already filed Zork 9000 under their own names.
    for dir in ["By Category/Weird Stuff", "By Manufacturer/Zork Labs"] {
        try fm.createDirectory(at: effects.appendingPathComponent(dir), withIntermediateDirectories: true)
        try fm.copyItem(at: effects.appendingPathComponent("Zork 9000.fst"),
                        to: effects.appendingPathComponent("\(dir)/Zork 9000.fst"))
    }
    let zork = try Organizer.scan(OrganizerOptions(databaseURL: db)).first { $0.entry.name == "Zork 9000" }
    #expect(zork?.categories == ["Weird Stuff"])
    #expect(zork?.manufacturer == "Zork Labs")
    #expect(zork?.categoryBasis == .existing)
    #expect(zork?.currentFolders.contains("By Manufacturer/Zork Labs") == true)

    let tree = Organizer.folderTree(effects: effects)
    #expect(tree.map(\.name) == ["By Category", "By Manufacturer"])
}

@Test func customFolderNames() throws {
    let db = try makeDatabase()
    let options = OrganizerOptions(databaseURL: db, categoryFolderName: "FX Types", manufacturerFolderName: "Brands")
    _ = try Organizer.apply(try Organizer.scan(options), options: options)
    let effects = db.appendingPathComponent("Effects")
    #expect(FileManager.default.fileExists(atPath: effects.appendingPathComponent("FX Types/EQ/Pro-Q 4.fst").path))
    #expect(FileManager.default.fileExists(atPath: effects.appendingPathComponent("Brands/FabFilter/Pro-Q 4.fst").path))
    #expect(!FileManager.default.fileExists(atPath: effects.appendingPathComponent("By Category").path))
}
