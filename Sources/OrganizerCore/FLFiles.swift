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
        var current: [UInt8] = []
        func flush() {
            if current.count >= minLength { out.append(String(decoding: current, as: UTF8.self)) }
            current.removeAll(keepingCapacity: true)
        }
        for byte in data {
            if byte >= 0x20 && byte < 0x7F { current.append(byte) } else { flush() }
        }
        flush()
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

    static func fileKey(_ path: String) -> String {
        (path as NSString).lastPathComponent.lowercased()
    }
}
