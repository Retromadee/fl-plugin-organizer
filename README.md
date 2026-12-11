# Plugin Organizer

*by Retromade*

Sort your FL Studio effects and instruments into folders **by category** and **by manufacturer**, the way Pro Tools lists them. See which plugins your songs actually use, in FL Studio, Pro Tools, Logic and Ableton, and how much space each one takes.

![Plugin Organizer](docs/screenshot.png)

FL Studio's effect list is one long alphabetical pile. This macOS app adds two folders to it:

```
Effects
├── By Category
│   ├── Delay          EchoBoy, ValhallaDelay, H-Delay …
│   ├── Dynamics       Pro-C 3, CLA-76, The God Particle …
│   ├── EQ             Pro-Q 4, SSLEQ, Maag EQ4 …
│   ├── Harmonic       Decapitator, Saturn 2, Black Box HG-2 …
│   ├── Reverb         ValhallaRoom, Pro-R 2, LittlePlate …
│   └── …              Modulation, Pitch Shift, Sound Field, DeEss, Noise Reduction, Meter, Effect
└── By Manufacturer
    ├── FabFilter
    ├── Soundtoys
    ├── Universal Audio
    ├── Waves
    └── …
```

Switch to **Instruments** at the top of the sidebar to do the same for FL Studio's instruments (its `Generators` folder): Synth, Sampler, Drums, Keys, Bass, Orchestral, Vocal, Guitar and MIDI.

Channel strips can sit in more than one category, as they do in Pro Tools (e.g. `SSLChannel` is in both **Dynamics** and **EQ**).

## Download

1. Go to [**Releases**](../../releases/latest) and download `Plugin-Organizer.dmg`.
2. Open it and drag **Plugin Organizer** onto the Applications shortcut.
3. The first time, **right-click the app → Open → Open**. It isn't notarized by Apple, so a plain double-click shows a warning.

Requires macOS 13 Ventura or newer, on Apple silicon or Intel.

## How to use it

1. Open the app. It finds FL Studio's plugin database on its own (`~/Documents/Image-Line/FL Studio/Presets/Plugin database`). If yours is somewhere else, click **Choose…**.
2. The **sidebar** shows what's in your Effects folder right now. Click a folder to see the plugins in it.
3. Pick what to organize:
   - **My Effects folder:** the presets in FL Studio's `Effects` folder, including any you've already sorted into folders.
   - **All installed effects:** every effect FL Studio has scanned.
4. Check the list. Click a column header to sort by plugin, manufacturer or category.
   - **In place** means the plugin is in all its folders. **In your folders** means you've put it in some of them yourself (say, only its manufacturer folder). That counts as organized, because your own layout always wins. To add it to the rest too, select it and click Organize.
   - Rows in **orange** couldn't be matched (see **Needs a check** in the sidebar). **Double-click a row** to set its manufacturer and categories, or to add a category of your own. Saving puts the plugin in those folders straight away, and the app remembers your edits.
5. Click **Organize**, or select some plugins first to organize only those. You see exactly which plugins go into which folders, and can untick any. It adds only the missing copies. Then restart FL Studio (or refresh the plugin browser).

### Find the plugins you actually use

Click **Project folders** and add the folders where you keep your projects, or click **Find Automatically**. Projects from these apps are read, never changed:

| App | Project files |
|---|---|
| FL Studio | `.flp` |
| Pro Tools | `.ptx` |
| Logic Pro | `.logicx` |
| Ableton Live | `.als` |

A plugin counts as used whichever format the song loaded: VST3, AU, VST, CLAP or Pro Tools' AAX. The app adds two columns:

- **Used in:** how many of your songs use the plugin, across all your apps. Hover over it to see the count per app. Autosaves and backups count toward their song, not as extra songs.
- **Last used:** the date of the newest project that uses it.

Click either column to sort, or use **Most used**, **Rarely used** and **Never used** in the sidebar.

### See what takes space

The **Size** column shows the disk space of each plugin's own files, every format together (VST3, AU, VST, CLAP and AAX). Sort by it, or click **Largest** in the sidebar for plugins of 100 MB or more. Sample libraries that a plugin keeps elsewhere aren't included. Plugins that share one file with others (like Waves) show "—".

### Remove plugins you don't use

Select one or more plugins (⌘-click or ⇧-click), then right-click or use **Remove…**:

- **Remove from FL Studio's lists:** takes the plugin's presets out of your Effects folders. The plugin stays installed.
- **Uninstall plugin:** removes the plugin's VST3, VST, AU and CLAP files and shows how much space that frees. Its Pro Tools (AAX) version is only removed if you tick the option for it.
  - It won't uninstall plugins that share one file with others (like Waves' WaveShell) or plugins built into FL Studio. Use the maker's own uninstaller for those.
  - Plugins in the system folder ask for your password.

You always see the exact list of files first. Everything goes to the **Trash**, so you can undo it: open the Trash, select the files and choose **Put Back**.

### Find your way around

The sidebar has **DAWs** (plugins used in FL Studio, Pro Tools, Logic or Ableton songs), **Formats** (VST3, AU, VST, CLAP, AAX, and plugins built into FL Studio) and **Categories**, as well as your Effects folder. Drag a section's title to put the sections in any order, and click a title to collapse it.

Clicking a plugin only selects it; to change its manufacturer or categories, right-click it and choose **Edit…**. Selecting works like Finder:

| Do this | To |
|---|---|
| Click / ⌘-click / ⇧-click | Select one / add to the selection / select a range |
| ↑ ↓ (and ← → in Grid), with ⇧ to extend | Move through the list |
| ⌘A, Esc | Select all, clear the selection |

### Your own folder names

By default the two folders are called **By Category** and **By Manufacturer**. Click the **Folders** button to use any names you like, for example `FX Types` and `Brands`. If you've already built folders with other names, enter those names and the app will recognise your layout.

Optional: tick **Move loose presets into "Default"** to tidy the top of the Effects list. The presets you started with go into a `Default` folder, leaving just `By Category`, `By Manufacturer` and `Default`.

### Safe to try

- It only **copies** small `.fst` preset files. It never touches your plugins themselves.
- It doesn't delete anything, and it skips files that already exist unless you tick **Replace existing copies**.
- **Undo last run** removes only the files the app created and puts moved presets back.

## How it decides

For each plugin, in this order:

| | Manufacturer | Category |
|---|---|---|
| 1 | Your own edits | Your own edits |
| 2 | The folder it's already in | The folders it's already in |
| 3 | Built-in list of ~400 known plugins | Built-in list of known plugins |
| 4 | The vendor FL Studio recorded when it scanned the plugin | The plugin's own VST3 / Audio Unit metadata |
| 5 | Common name prefixes (`uaudio_`, `bx_`, `kHs` …) | Words in its name (`comp`, `verb`, `delay`, `eq`, `de-ess` …) |
| 6 | `Unknown` | `Effect` |

Missing a plugin, or one in the wrong place? Add it to [`data/known-plugins.json`](data/known-plugins.json) and open a pull request.

## Command line

The release also includes `fl-organize`, a command-line version:

```sh
fl-organize                         # preview what would happen
fl-organize --apply                 # do it
fl-organize --installed --apply     # use every scanned effect
fl-organize --apply --move-to-default
fl-organize --undo
fl-organize --list                  # print every plugin and its folders
fl-organize --usage --projects ~/Music/Projects   # how many songs use each plugin
fl-organize --sizes                               # plugins by disk space
fl-organize --category-folder "FX Types" --manufacturer-folder "Brands" --apply
fl-organize --help
```

It uses the same edits you saved in the app. You can also pass your own corrections with `--overrides corrections.json`:

```json
{ "My Plugin": { "categories": ["EQ", "Dynamics"], "manufacturer": "Acme Audio" } }
```

## Build from source

Needs Swift 5.9+ (Xcode or the Command Line Tools).

```sh
git clone https://github.com/Retromadee/fl-plugin-organizer.git
cd fl-plugin-organizer
./scripts/build-app.sh        # → dist/Plugin Organizer.app and dist/fl-organize
swift run selftest            # tests that need no Xcode
swift test                    # full test suite (needs Xcode; runs on GitHub)
```

After editing `data/known-plugins.json`, run `python3 scripts/gen-known-plugins.py` to regenerate the Swift table.

[`original/organize_fl_effects.py`](original/organize_fl_effects.py) is the one-off Python script this project grew from.

## License

MIT. FL Studio is a trademark of Image-Line. Pro Tools is a trademark of Avid. This project isn't affiliated with either.
