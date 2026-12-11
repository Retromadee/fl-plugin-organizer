import Foundation

/// Where plugin presets are read from.
public enum SourceMode: String, CaseIterable, Codable, Sendable {
    /// `.fst` files you added to FL Studio's Effects folder (plus a `Default` folder, if present).
    case favorites
    /// Every effect FL Studio has scanned (`Plugin database/Installed/Effects`).
    case installed

    public var title: String {
        switch self {
        case .favorites: return "My effects (Effects folder)"
        case .installed: return "All installed effects"
        }
    }
}

/// Why a plugin ended up in a folder.
public enum Basis: String, Codable, Sendable {
    case override   // your own edit
    case known      // bundled list of known plugins
    case metadata   // FL Studio scan data or the plugin bundle itself
    case keyword    // guessed from the plugin's name
    case fallback   // nothing matched

    public var title: String {
        switch self {
        case .override: return "Your edit"
        case .known: return "Known plugin"
        case .metadata: return "Plugin metadata"
        case .keyword: return "Name match"
        case .fallback: return "Guess"
        }
    }
}

/// A preset file found in the plugin database.
public struct PluginEntry: Hashable, Sendable {
    public let name: String
    public let fst: URL
    /// Sibling files with the same name (`.nfo`, `.png`) that FL Studio shows with the preset.
    public let companions: [URL]
    public let vendor: String?
    public let pluginPath: String?
}

/// Where one plugin will be placed.
public struct Placement: Identifiable, Hashable, Sendable {
    public var id: String { entry.fst.path }
    public let entry: PluginEntry
    public var manufacturer: String
    public var categories: [String]
    public var manufacturerBasis: Basis
    public var categoryBasis: Basis
}

/// A user correction for one plugin, keyed by plugin name.
public struct Override: Codable, Hashable, Sendable {
    public var categories: [String]?
    public var manufacturer: String?
    public init(categories: [String]? = nil, manufacturer: String? = nil) {
        self.categories = categories
        self.manufacturer = manufacturer
    }
}

public struct OrganizerOptions: Sendable {
    public var databaseURL: URL
    public var source: SourceMode
    public var moveOriginalsToDefault: Bool
    public var overwrite: Bool
    public var overrides: [String: Override]

    public init(databaseURL: URL,
                source: SourceMode = .favorites,
                moveOriginalsToDefault: Bool = false,
                overwrite: Bool = false,
                overrides: [String: Override] = [:]) {
        self.databaseURL = databaseURL
        self.source = source
        self.moveOriginalsToDefault = moveOriginalsToDefault
        self.overwrite = overwrite
        self.overrides = overrides
    }

    public var effectsURL: URL { databaseURL.appendingPathComponent("Effects", isDirectory: true) }
    public var installedEffectsURL: URL {
        databaseURL.appendingPathComponent("Installed/Effects", isDirectory: true)
    }
}

public struct RunReport: Sendable {
    public var copied = 0
    public var skipped = 0
    public var moved = 0
    public var removed = 0
    public var messages: [String] = []

    public var summary: String {
        var parts: [String] = []
        if copied > 0 { parts.append("\(copied) files copied") }
        if skipped > 0 { parts.append("\(skipped) already there") }
        if moved > 0 { parts.append("\(moved) originals moved") }
        if removed > 0 { parts.append("\(removed) files removed") }
        return parts.isEmpty ? "Nothing to do" : parts.joined(separator: ", ")
    }
}

public enum OrganizerError: LocalizedError {
    case databaseNotFound(URL)
    case noPresets(URL)
    case nothingToUndo

    public var errorDescription: String? {
        switch self {
        case .databaseNotFound(let url):
            return "FL Studio's plugin database wasn't found at \(url.path). Choose the \"Plugin database\" folder."
        case .noPresets(let url):
            return "No .fst presets in \(url.path). Add effects to FL Studio's Effects folder (plugin manager: Favorite), or use \"All installed effects\"."
        case .nothingToUndo:
            return "There is no previous run to undo."
        }
    }
}
