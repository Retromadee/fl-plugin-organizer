import Foundation
import OrganizerCore

let usage = """
fl-organize: sort FL Studio effect presets into Pro Tools-style folders.

Creates "By Category" and "By Manufacturer" folders inside FL Studio's
Plugin database/Effects folder. Without --apply it only shows the plan.

USAGE
  fl-organize [options]

OPTIONS
  --apply             Create the folders (default: preview only)
  --instruments       Organize instruments (FL Studio's Generators) instead of effects
  --installed         Use every effect FL Studio has scanned, not just the
                      presets in your Effects folder
  --move-to-default   After copying, move the loose presets in Effects into
                      Effects/Default so the top level stays clean
  --overwrite         Replace copies that already exist
  --undo              Remove what the last run created and put moved files back
  --category-folder NAME      Name of the categories folder (default "By Category")
  --manufacturer-folder NAME  Name of the manufacturers folder (default "By Manufacturer")
  --db PATH           Plugin database folder (default: auto-detected)
  --overrides FILE    JSON of corrections, e.g.
                      {"My Plugin": {"categories": ["EQ"], "manufacturer": "Acme"}}
                      (default: the app's overrides, if any)
  --list              Print every plugin with its folders
  --usage             Count how many songs use each plugin (FL Studio, Pro Tools,
                      Logic and Ableton projects)
  --sizes             List plugins by disk space (all formats, AAX included)
                      (reads ~/Documents/Image-Line/FL Studio/Projects, or --projects)
  --projects PATH     A projects folder to read for --usage (repeatable)
  -h, --help          Show this help
"""

var args = Array(CommandLine.arguments.dropFirst())
func flag(_ name: String) -> Bool {
    if let i = args.firstIndex(of: name) { args.remove(at: i); return true }
    return false
}
func value(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

if flag("-h") || flag("--help") { print(usage); exit(0) }
let apply = flag("--apply")
let installed = flag("--installed")
let kind: PluginKind = flag("--instruments") ? .instruments : .effects
let moveToDefault = flag("--move-to-default")
let overwrite = flag("--overwrite")
let undo = flag("--undo")
let list = flag("--list")
let showUsage = flag("--usage")
let showSizes = flag("--sizes")
var projectFolders: [URL] = []
while let p = value("--projects") { projectFolders.append(URL(fileURLWithPath: (p as NSString).expandingTildeInPath)) }
let dbPath = value("--db")
let overridesPath = value("--overrides")
let categoryFolder = value("--category-folder") ?? OrganizerOptions.defaultCategoryFolderName
let manufacturerFolder = value("--manufacturer-folder") ?? OrganizerOptions.defaultManufacturerFolderName
if !args.isEmpty { fail("unknown option \(args[0]). See --help.") }

guard let db = dbPath.map({ URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }) ?? Organizer.defaultDatabaseURL() else {
    fail("couldn't find FL Studio's Plugin database. Pass it with --db.")
}

do {
    if undo {
        let report = try Organizer.undo(databaseURL: db, kind: kind)
        print("Undone: \(report.summary)")
        exit(0)
    }

    let overrides = overridesPath.map { Organizer.loadOverrides(from: URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)) }
        ?? Organizer.loadOverrides()
    var options = OrganizerOptions(databaseURL: db, source: installed ? .installed : .favorites,
                                   moveOriginalsToDefault: moveToDefault, overwrite: overwrite,
                                   overrides: overrides, categoryFolderName: categoryFolder,
                                   manufacturerFolderName: manufacturerFolder)
    options.kind = kind
    let placements = try Organizer.scan(options)

    print("Plugin database: \(db.path)")
    print("Presets: \(placements.count)\n")

    if list {
        for p in placements {
            print("\(p.entry.name)\t\(p.categories.joined(separator: ", "))\t\(p.manufacturer)\t(\(p.categoryBasis.title))")
        }
        print("")
    }

    if showSizes {
        let measured = Remover.measure(placements, installedEffects: options.installedEffectsURL)
        var files: [String: Int64] = [:]
        for m in measured.values { files.merge(m.files) { a, _ in a } }
        let total = files.values.reduce(0, +)
        let fmt = ByteCountFormatter()
        print("Plugin files take \(fmt.string(fromByteCount: total)) (\(measured.values.filter { $0.size != nil }.count) plugins measured):")
        for p in placements.sorted(by: { (measured[$0.id]?.size ?? -1) > (measured[$1.id]?.size ?? -1) }) {
            let m = measured[p.id]
            let note = m?.note.map { "\t(\($0))" } ?? ""
            print("  \(m?.size.map(fmt.string(fromByteCount:)) ?? "-")\t\(p.entry.name)\(note)")
        }
        print("")
    }

    if showUsage {
        let folders = projectFolders.isEmpty ? UsageScanner.defaultProjectFolders : projectFolders
        let report = UsageScanner.report(folders: folders, placements: placements,
                                         installedEffects: options.installedEffectsURL)
        let usage = report.usage
        let files = report.songs
        let perDAW = report.songsByDAW.sorted { $0.value > $1.value }
            .map { "\($0.key.rawValue) \($0.value)" }.joined(separator: ", ")
        let df = DateFormatter(); df.dateStyle = .medium
        print("Usage across \(files) songs (\(perDAW)):")
        for p in placements.sorted(by: { (usage[$0.id]?.projects ?? 0) > (usage[$1.id]?.projects ?? 0) }) {
            let u = usage[p.id] ?? PluginUsage()
            print("  \(u.projects)\t\(u.lastUsed.map(df.string(from:)) ?? "never")\t\(p.entry.name)")
        }
        print("")
    }

    func table(_ title: String, _ counts: [String: Int]) {
        print(title)
        for (name, n) in counts.sorted(by: { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }) {
            print("  \(name): \(n)")
        }
        print("")
    }
    var cats: [String: Int] = [:], makers: [String: Int] = [:]
    for p in placements {
        p.categories.forEach { cats[$0, default: 0] += 1 }
        makers[p.manufacturer, default: 0] += 1
    }
    table("By Category", cats)
    table("By Manufacturer", makers)

    let missing = placements.filter { p in
        let targets = p.categories.map { "\(categoryFolder)/\($0)" } + ["\(manufacturerFolder)/\(p.manufacturer)"]
        return !targets.allSatisfy(p.currentFolders.contains)
    }
    print(missing.isEmpty ? "Everything is already in its folders.\n"
                          : "\(placements.count - missing.count) already in place, \(missing.count) to add.\n")

    let guesses = placements.filter { $0.categoryBasis == .fallback || $0.manufacturer == "Unknown" }
    if !guesses.isEmpty {
        print("Worth checking (no match found): " + guesses.map(\.entry.name).joined(separator: ", "))
        print("")
    }

    if apply {
        let report = try Organizer.apply(placements, options: options)
        report.messages.forEach { print($0) }
        print("Done: \(report.summary). Restart FL Studio or refresh the plugin browser to see the folders.")
    } else {
        print("Preview only. Run again with --apply to create the folders.")
    }
} catch {
    fail(error.localizedDescription)
}
