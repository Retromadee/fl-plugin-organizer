import Foundation

/// Which of FL Studio's two plugin lists to organize.
public enum PluginKind: String, CaseIterable, Codable, Sendable {
    case effects, instruments

    /// The folder inside FL Studio's Plugin database ("Generators" is FL Studio's word for instruments).
    public var folderName: String { self == .effects ? "Effects" : "Generators" }

    public var title: String { self == .effects ? "Effects" : "Instruments" }

    /// Category names offered for this kind.
    public var categories: [String] { self == .effects ? Categories.all : InstrumentCategories.all }

    public var fallbackCategory: String { self == .effects ? Categories.fallback : InstrumentCategories.fallback }
}

/// Categories for instruments, and how to tell them apart.
public enum InstrumentCategories {
    public static let all = [
        "Synth", "Sampler", "Drums", "Keys", "Bass", "Orchestral", "Vocal", "Guitar", "MIDI", "Instrument",
    ]
    public static let fallback = "Instrument"

    // MARK: Well-known instruments

    /// Lowercased plugin name -> (manufacturer, categories).
    static let known: [String: (manufacturer: String, categories: [String])] = {
        var t: [String: (String, [String])] = [:]
        func add(_ maker: String, _ cats: [String], _ names: [String]) { for n in names { t[n.lowercased()] = (maker, cats) } }
        // FL Studio's own
        add("Image-Line", ["Synth"], ["3x Osc", "FLEX", "Sytrus", "Harmor", "Harmless", "Morphine", "Ogun", "Poizone", "Sawer",
                                      "Toxic Biohazard", "Fruity DX10", "Autogun",
                                      "GMS", "Sakura", "SimSynth", "Plucked!", "BeepMap", "Kepler",
                                      "Kepler Exo", "Pyro"])
        add("Image-Line", ["Sampler"], ["DirectWave", "Fruity Slicer", "Slicex", "Sampler", "Fruity granulizer", "Fruity Granulizer",
                                        "FL Slayer", "SoundFont Player", "Fruity Soundfont Player", "Audio Clip", "Slicer"])
        add("Image-Line", ["Drums"], ["FPC", "Drumaxx", "Fruity Kick", "Fruity DrumSynth Live", "DrumSynth Live", "Drumpad"])
        add("Image-Line", ["Bass"], ["BooBass", "Transistor Bass"])
        add("Image-Line", ["MIDI"], ["Automation Clip", "Layer", "VFX Color Mapper", "VFX Envelope", "VFX Key Mapper",
                                     "VFX Keyboard Splitter", "VFX Level Scaler", "VFX Note Repeater", "VFX Arpeggiator",
                                     "Fruity Voltage Controller"])
        add("Image-Line", ["Synth"], ["FL Studio Mobile Rack", "MiniSynth"])
        add("Bitsonic", ["Sampler"], ["Keyzone Classic"])
        add("Image-Line", ["Keys"], ["FL Keys", "FL Studio Mobile", "Fruity Keys"])
        add("Image-Line", ["MIDI"], ["MIDI Out", "Fruity Keyboard Controller", "Fruity Envelope Controller", "Patcher",
                                     "VFX Sequencer", "Fruity X-Y Controller", "Control Surface", "Dashboard",
                                     "Fruity Formula Controller", "Fruity Peak Controller", "ZGameEditor Visualizer",
                                     "Fruity Dance", "Fruity Video Player", "Fruity Video Player 2", "Wave Traveller"])
        // Popular third-party
        add("Xfer Records", ["Synth"], ["Serum", "Serum 2", "Serum2"])
        add("Vital Audio", ["Synth"], ["Vital"])
        add("Native Instruments", ["Sampler"], ["Kontakt", "Kontakt 7", "Kontakt 8"])
        add("Native Instruments", ["Synth"], ["Massive", "Massive X", "FM8", "Reaktor 6", "Absynth 5", "Monark", "Razor"])
        add("Native Instruments", ["Drums"], ["Battery 4"])
        add("Spectrasonics", ["Synth"], ["Omnisphere"])
        add("Spectrasonics", ["Bass"], ["Trilian"])
        add("Spectrasonics", ["Drums"], ["Stylus RMX"])
        add("Spectrasonics", ["Keys"], ["Keyscape"])
        add("reFX", ["Synth"], ["Nexus", "Nexus 4", "Nexus 5", "Vanguard"])
        add("Arturia", ["Synth"], ["Analog Lab V", "Analog Lab Pro", "Pigments", "Prophet-5 V", "Prophet-VS V", "Mini V",
                                    "Jup-8 V4", "Jun-6 V", "CS-80 V4", "DX7 V", "OP-Xa V", "SEM V2", "Matrix-12 V2"])
        add("Arturia", ["Keys"], ["Piano V3", "Stage-73 V2", "Wurli V3", "B-3 V2", "Farfisa V", "Clavinet V", "Mellotron V"])
        add("Arturia", ["Drums"], ["Spark 2"])
        add("u-he", ["Synth"], ["Diva", "Zebra2", "Zebra3", "Repro-1", "Repro-5", "Hive 2", "Bazille", "ACE", "Tyrell N6"])
        add("Synapse Audio", ["Synth"], ["DUNE 3", "Dune 3", "The Legend", "Obsession"])
        add("Lennar Digital", ["Synth"], ["Sylenth1"])
        add("Output", ["Synth"], ["Arcade", "Analog Strings", "Substance", "Signal", "Exhale", "Portal"])
        add("Output", ["Sampler"], ["Arcade"])
        add("Spitfire Audio", ["Orchestral"], ["LABS", "Spitfire Audio", "BBC Symphony Orchestra", "Originals"])
        add("Native Instruments", ["Keys"], ["The Gentleman", "The Grandeur", "Noire", "Una Corda"])
        add("Sonic Academy", ["Synth"], ["ANA 2"])
        add("Rob Papen", ["Synth"], ["Blue III", "Predator 3", "SubBoomBass 2"])
        add("Kilohearts", ["Synth"], ["Phase Plant"])
        add("Tone2", ["Synth"], ["Electra X", "Icarus 3"])
        add("Heavyocity", ["Sampler"], ["Damage 2"])
        add("Plugin Boutique", ["MIDI"], ["Scaler 2", "Scaler 3", "Scaler EG"])
        add("Cableguys", ["MIDI"], ["MIDIShaper"])
        add("XLN Audio", ["Drums"], ["Addictive Drums 2", "XO"])
        add("XLN Audio", ["Keys"], ["Addictive Keys"])
        add("Toontrack", ["Drums"], ["EZdrummer 3", "Superior Drummer 3"])
        add("Toontrack", ["Keys"], ["EZkeys", "EZkeys 2"])
        add("Toontrack", ["Bass"], ["EZbass"])
        add("Korg", ["Synth"], ["M1", "Wavestation", "TRITON", "Polysix", "MS-20", "Opsix Native", "Wavestate Native"])
        add("Roland Cloud", ["Synth"], ["JUPITER-8", "JUNO-106", "JUNO-60", "SH-101", "JX-8P", "ZENOLOGY"])
        add("Roland Cloud", ["Drums"], ["TR-808", "TR-909"])
        add("Ample Sound", ["Guitar"], ["Ample Guitar M", "Ample Bass P"])
        add("Antares", ["Vocal"], ["Harmony Engine"])
        add("Dreamtonics", ["Vocal"], ["Synthesizer V Studio"])
        add("Splice", ["Sampler"], ["Splice INSTRUMENT", "Beatmaker"])
        add("Teenage Engineering", ["Synth"], ["OP-1", "EP-1"])
        add("Excite Audio", ["Keys"], ["Prototype Dusty Felts", "Prototype Gentle Vibes", "Prototype Antiquarian Echoes"])
        add("Sinevibes", ["Synth"], ["Purity"])
        add("Arturia", ["Synth"], ["OPx-4"])
        return t.mapValues { (manufacturer: $0.0, categories: $0.1) }
    }()

    static func known(_ name: String) -> (manufacturer: String, categories: [String])? {
        let key = name.lowercased()
        return known[key] ?? known[Classifier.baseName(key)]
    }

    // MARK: From plugin metadata

    /// VST3 "Instrument|Synth" sub-categories and AU tags such as "Synthesizer" or "Drums".
    static func categories(fromTags tags: [String]) -> [String] {
        let map: [(String, String)] = [
            ("synth", "Synth"), ("synthesizer", "Synth"), ("sampler", "Sampler"), ("drum", "Drums"), ("drums", "Drums"),
            ("piano", "Keys"), ("keys", "Keys"), ("organ", "Keys"), ("bass", "Bass"), ("orchestral", "Orchestral"),
            ("strings", "Orchestral"), ("vocals", "Vocal"), ("voice", "Vocal"), ("guitar", "Guitar"),
            ("external", "MIDI"), ("midi", "MIDI"),
        ]
        for tag in tags {
            for part in tag.split(separator: "|") {
                let p = part.trimmingCharacters(in: .whitespaces).lowercased()
                if let hit = map.first(where: { $0.0 == p }) { return [hit.1] }
            }
        }
        return []
    }

    // MARK: From the name

    private static let keywordRules: [(pattern: String, categories: [String])] = [
        (#"\bmidi\b|arp|chord|scaler|controller|sequencer|patcher|visuali[sz]er|video"#, ["MIDI"]),
        (#"drum|kick|\b808\b|\b909\b|percussion|\bperc\b|beat ?maker|\bfpc\b|snare|battery"#, ["Drums"]),
        (#"piano|\bkeys\b|rhodes|wurli|\bep-?\d|organ|clav|felts|mellotron|celesta"#, ["Keys"]),
        (#"\bbass\b|sub ?bass|bassline|\b303\b"#, ["Bass"]),
        (#"string|orchestr|brass|symphon|cinematic|choir|\blabs\b|ensemble|woodwind"#, ["Orchestral"]),
        (#"vocal|voice|vox\b|sing"#, ["Vocal"]),
        (#"guitar"#, ["Guitar"]),
        (#"sampler|sample|kontakt|slice|wave ?player|soundfont|rompler|granul"#, ["Sampler"]),
        (#"synth|osc|\bfm\b|analog|poly|mono|wavetable|\bpad\b|lead|pluck"#, ["Synth"]),
    ]

    static func keywordCategories(for name: String) -> [String]? {
        keywordRules.first { name.range(of: $0.pattern, options: [.regularExpression, .caseInsensitive]) != nil }?.categories
    }
}
