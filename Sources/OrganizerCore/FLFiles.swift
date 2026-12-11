import Foundation

/// Reads FL Studio's `.nfo` files (plain `key=value` lines).
enum NFO {
    static func parse(_ url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        var text = String(decoding: data, as: UTF8.self)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            values[key] = value
        }
        return values
    }
}

/// Pulls the readable text out of a binary `.fst` preset (like the `strings` tool).
enum FST {
    static func strings(_ url: URL, minLength: Int = 4) -> [String] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return printableRuns(data, minLength: minLength)
    }

    static func printableRuns(_ data: Data, minLength: Int) -> [String] {
        var out: [String] = []
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            var i = 0
            let n = bytes.count
            while i < n {
                guard bytes[i] >= 0x20 && bytes[i] < 0x7F else { i += 1; continue }
                let start = i
                while i < n && bytes[i] >= 0x20 && bytes[i] < 0x7F { i += 1 }
                if i - start >= minLength {
                    out.append(String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<i]), as: UTF8.self))
                }
            }
        }
        return out
    }

    private static let pathRegex = try! NSRegularExpression(
        pattern: #"^(.*?\.(vst3|vst|component|clap|dylib))"#, options: [.caseInsensitive])

    /// The plugin binary the preset points at, e.g. `/Library/Audio/Plug-Ins/VST3/X.vst3`.
    static func pluginPath(in strings: [String]) -> String? {
        for s in strings where s.contains("/") {
            let range = NSRange(s.startIndex..., in: s)
            if let m = pathRegex.firstMatch(in: s, range: range), let r = Range(m.range(at: 1), in: s) {
                return String(s[r])
            }
        }
        return nil
    }

    /// FL Studio stores the vendor name as the last string in the preset.
    static func embeddedVendor(in strings: [String], pluginName: String = "") -> String? {
        let ignored: Set<String> = ["FLhd", "FLdt"]
        for s in strings.reversed() {
            let t = s.trimmingCharacters(in: .whitespaces)
            if ignored.contains(t) || t.hasPrefix("FLdt") || t.contains("/") { continue }
            if t.range(of: #"^[0-9.]+$"#, options: .regularExpression) != nil { continue }
            if t.count < 2 { continue }
            // Without a vendor, the last string is the plugin's own name plus a length byte.
            let lower = t.lowercased(), name = pluginName.lowercased()
            if !name.isEmpty && (lower.contains(name) || name.hasPrefix(String(lower.dropLast()))) { return nil }
            return t
        }
        return nil
    }
}

/// Vendor and plugin-file lookups built from every `.nfo` in `Installed/Effects`.
struct ScanIndex {
    var vendorByName: [String: String] = [:]
    var vendorByFile: [String: String] = [:]
    var fileByName: [String: String] = [:]

    init(installedEffects: URL) {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: installedEffects, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in walker where url.pathExtension.lowercased() == "nfo" {
            let info = NFO.parse(url)
            let name = (info["ps_name"] ?? url.deletingPathExtension().lastPathComponent).lowercased()
            let file = info["ps_file_filename_0"]
            if let vendor = info["ps_file_vendorname_0"], !vendor.isEmpty {
                vendorByName[name] = vendorByName[name] ?? vendor
                if let file { vendorByFile[Self.fileKey(file)] = vendor }
            }
            if let file, fileByName[name] == nil || file.hasSuffix(".vst3") { fileByName[name] = file }
        }
    }

    /// Every way a plugin can appear in a project, across its formats (VST3, VST, AU, CLAP).
    struct Identifiers {
        var files = Set<String>()   // plugin file names (VST3 / VST / CLAP)
        var names = Set<String>()   // internal names and AU codes, lowercased
    }

    /// Plugin name (lowercased) -> identifiers of all its installed formats.
    static func identifiers(installedEffects: URL) -> [String: Identifiers] {
        var out: [String: Identifiers] = [:]
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: installedEffects, includingPropertiesForKeys: nil) else { return out }
        let nfos = (walker.allObjects as? [URL] ?? []).filter { $0.pathExtension.lowercased() == "nfo" }
        let wordLike = try! NSRegularExpression(pattern: #"^[A-Za-z0-9][A-Za-z0-9 ._+&()'#-]{3,}$"#)
        // Read each plugin's .nfo and .fst in parallel, then merge in order.
        var parts = [(name: String, ids: Identifiers)?](repeating: nil, count: nfos.count)
        parts.withUnsafeMutableBufferPointer { slots in
            let slots = slots
            DispatchQueue.concurrentPerform(iterations: nfos.count) { i in autoreleasepool {
                let nfo = nfos[i]
                let info = NFO.parse(nfo)
                let name = (info["ps_name"] ?? nfo.deletingPathExtension().lastPathComponent).lowercased()
                var ids = Identifiers()
                ids.names.insert(name)
                if let file = info["ps_file_filename_0"], file.hasPrefix("/") { ids.files.insert(fileKey(file)) }
                let vendor = info["ps_file_vendorname_0"]?.lowercased()
                let fst = nfo.deletingPathExtension().appendingPathExtension("fst")
                for s in FST.strings(fst) where !s.contains("/") && !s.hasPrefix("FL") {
                    guard !s.allSatisfy({ $0.isNumber || $0 == "." }),
                          wordLike.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil else { continue }
                    let lower = s.lowercased()
                    guard lower != vendor else { continue }
                    ids.names.insert(lower)
                    // Text in presets ends with a length byte, e.g. "Pro-Q 48".
                    ids.names.insert(String(lower.dropLast()))
                }
                slots[i] = (name, ids)
            } }
        }
        for case let (name, ids)? in parts {
            out[name, default: Identifiers()].names.formUnion(ids.names)
            out[name, default: Identifiers()].files.formUnion(ids.files)
        }
        return out
    }

    static func fileKey(_ path: String) -> String {
        (path as NSString).lastPathComponent.lowercased()
    }
}
