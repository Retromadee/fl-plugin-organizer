"""Original one-off script (recovered from the GitHub Copilot chat of 2026-12-04).

Kept for reference. It was tailored to one plugin collection; the Swift app/CLI in
this repo is the general-purpose version. Usage:

    python3 organize_fl_effects.py          # preview
    python3 organize_fl_effects.py --apply  # create "By Category" / "By Manufacturer"
"""
from collections import Counter
from pathlib import Path
import re
import shutil
import subprocess
import sys


ROOT = Path.home() / "Documents/Image-Line/FL Studio/Presets/Plugin database/Effects"
CATEGORIES = ROOT / "By Category"
MANUFACTURERS = ROOT / "By Manufacturer"

ANALOG_OBSESSION = {
    "ATONE",
    "BLENDEQ",
    "BUSTERse",
    "BritChannel",
    "BXQ",
    "CHANNEV",
    "MAXBAX",
    "MoMa",
    "NEQME",
    "OAQ",
    "OSS",
    "PreBOX",
    "RevO",
    "Room041",
    "TuPRE",
    "UnFairchild",
    "VariMoon",
    "YALA",
}

BABY_AUDIO = {
    "Atoms",
    "BA-1 FX Strip",
    "Comeback Kid",
    "Magic Dice",
    "Spaced Out",
    "Super VHS",
    "TAIP",
    "Transit 2",
    "Warp",
}

SOUNDTOYS = {
    "Decapitator",
    "Devil-Loc_Deluxe",
    "EchoBoy",
    "EchoBoyJr",
    "LittleAlterBoy",
    "LittlePlate",
    "MicroShift",
    "PanMan",
    "Radiator",
    "SpaceBlender",
    "SuperPlate",
}

PLUGIN_ALLIANCE = {
    "Apogee Soft Limit",
    "Black Box Analog Design HG-2",
    "Black Box Analog Design HG-Q",
    "Lindell 254E",
    "Maag EQ2",
    "Maag EQ4 MS",
    "Maag EQ4",
    "Maag MAGNUM-K",
    "Shadow Hills OptoMax",
    "TBTECH Kirchhoff-EQ",
    "TuPRE",
}

WAVES = {
    "API-2500 Stereo",
    "Abbey Road Saturator Stereo",
    "Aphex Vintage Exciter Stereo",
    "C4 Stereo",
    "C6-SideChain Stereo",
    "Clarity Vx - DeReverb Mono",
    "Doubler2 Stereo",
    "F6-RTA Stereo",
    "H-Comp Stereo",
    "H-Delay Stereo",
    "Key Detector Stereo",
    "MannyM EQ Stereo",
    "PAZ- Analyzer Stereo",
    "PAZ- Meters Stereo",
    "RBass Stereo",
    "RCompressor Stereo",
    "RDeEsser Stereo",
    "RVox Stereo",
    "S1 Imager Stereo",
    "SSLChannel Stereo",
    "SSLComp Stereo",
    "SSLEQ Stereo",
    "SSLGChannel Stereo",
    "Sibilance Stereo",
    "Smack Attack Stereo",
    "Space Rider Stereo",
    "VComp Stereo",
    "VU Meter Stereo",
    "Vocal Bender Stereo",
    "Waves Tune Real-Time Stereo",
}

CATEGORY_OVERRIDES = {
    "ADPTR Hype": "Harmonic",
    "API-2500 Stereo": "Dynamics",
    "Abbey Road Saturator Stereo": "Harmonic",
    "Aphex Vintage Exciter Stereo": "Harmonic",
    "Apogee Soft Limit": "Dynamics",
    "ATONE": "Harmonic",
    "BUSTERse": "Dynamics",
    "BLENDEQ": "EQ",
    "BXQ": "EQ",
    "Black Box Analog Design HG-Q": "EQ",
    "C4 Stereo": "Dynamics",
    "C6-SideChain Stereo": "Dynamics",
    "Comeback Kid": "Delay",
    "Cradle The God Particle": "Dynamics",
    "Devil-Loc_Deluxe": "Harmonic",
    "Doubler2 Stereo": "Sound Field",
    "F6-RTA Stereo": "EQ",
    "Fresh Air": "Harmonic",
    "H-Comp Stereo": "Dynamics",
    "H-Delay Stereo": "Delay",
    "Key Detector Stereo": "Other",
    "Lindell 254E": "Dynamics",
    "LittleAlterBoy": "Pitch Shift",
    "MAXBAX": "EQ",
    "Magic Dice": "Effect",
    "Maag MAGNUM-K": "Dynamics",
    "MannyM EQ Stereo": "EQ",
    "MoMa": "Effect",
    "MusePlugin": "Effect",
    "MuseRecordingPlugin": "Other",
    "NEQME": "EQ",
    "OAQ": "EQ",
    "Ozone 12": "Effect",
    "Ozone 12 Imager": "Sound Field",
    "Ozone 12 Vintage Compressor": "Dynamics",
    "PAZ- Analyzer Stereo": "Other",
    "PAZ- Meters Stereo": "Other",
    "P42 Climax": "Harmonic",
    "PanCake 2": "Sound Field",
    "PanMan": "Sound Field",
    "PreBOX": "Harmonic",
    "Pro-C 3": "Dynamics",
    "Pro-DS": "Noise Reduction",
    "Pro-L 2": "Dynamics",
    "Pro-MB": "Dynamics",
    "Pro-Q 4": "EQ",
    "Pro-R 2": "Reverb",
    "RBass Stereo": "Harmonic",
    "RCompressor Stereo": "Dynamics",
    "RDeEsser Stereo": "Noise Reduction",
    "RF-16VU COMP": "Dynamics",
    "RF-1B": "Dynamics",
    "RF-224 RVRB": "Reverb",
    "RF-480R RVRB": "Reverb",
    "RF-55A": "EQ",
    "RF-56": "EQ",
    "RF-67 COMP": "Dynamics",
    "RF-BUS COMP": "Dynamics",
    "RF-DISS COMP": "Dynamics",
    "RF-73": "Harmonic",
    "RF-A80": "Harmonic",
    "RF-AT12": "Harmonic",
    "RF-E": "EQ",
    "RVox Stereo": "Dynamics",
    "RevO": "Reverb",
    "Room041": "Reverb",
    "S1 Imager Stereo": "Sound Field",
    "SSL EV2 Channel Stereo": "Effect",
    "SSLChannel Stereo": "Effect",
    "SSLComp Stereo": "Dynamics",
    "SSLEQ Stereo": "EQ",
    "SSLGChannel Stereo": "Effect",
    "Saturation Knob": "Harmonic",
    "Saturn 2": "Harmonic",
    "Shadow Hills OptoMax": "Dynamics",
    "Sibilance Stereo": "Noise Reduction",
    "Smack Attack Stereo": "Dynamics",
    "Space Rider Stereo": "Modulation",
    "SpaceBlender": "Reverb",
    "SPAN": "Other",
    "Spaced Out": "Effect",
    "Spectre": "Harmonic",
    "StandardCLIP": "Dynamics",
    "Submerge": "Effect",
    "Super VHS": "Harmonic",
    "T-De-Esser 2": "Noise Reduction",
    "T-Saturator": "Harmonic",
    "TAIP": "Harmonic",
    "The God Particle": "Dynamics",
    "Transit 2": "Effect",
    "TuPRE": "Harmonic",
    "UnFairchild": "Dynamics",
    "Unisum": "Dynamics",
    "VBC FG-Red": "Dynamics",
    "VComp Stereo": "Dynamics",
    "VM AirEQ Air": "EQ",
    "VM AirEQ Earth": "EQ",
    "VM FG-Bomber": "Harmonic",
    "VM Revival": "Harmonic",
    "VM The Monster": "Harmonic",
    "VM Trimmer": "Other",
    "VU Meter Stereo": "Other",
    "ValhallaDelay": "Delay",
    "ValhallaFreqEcho": "Delay",
    "ValhallaFutureVerb": "Reverb",
    "ValhallaRoom": "Reverb",
    "ValhallaShimmer": "Reverb",
    "ValhallaSupermassive": "Reverb",
    "ValhallaUberMod": "Modulation",
    "VariMoon": "Dynamics",
    "Vocal Bender Stereo": "Pitch Shift",
    "Waves Tune Real-Time Stereo": "Pitch Shift",
    "Wider": "Sound Field",
    "YALA": "Dynamics",
    "bx_console N": "Effect",
    "bx_meter": "Other",
    "kHs Compressor": "Dynamics",
    "kHs Gain": "Other",
    "kHs Transient Shaper": "Dynamics",
    "uaudio_610_a": "Harmonic",
    "uaudio_showtime_amp": "Harmonic",
    "uaudio_ssl_g_bus_compressor": "Dynamics",
}


def category_for(name):
    stem = Path(name).stem
    lower = stem.lower()

    if stem in CATEGORY_OVERRIDES:
        return CATEGORY_OVERRIDES[stem]
    if stem == "AL-1":
        return "Instrument"
    if any(term in lower for term in (
        "de-reverb", "deesser", "de-esser", "sibilance", "silencer", "soothe",
        "clarity vx",
    )):
        return "Noise Reduction"
    if any(term in lower for term in (
        "auto-key", "auto-tune", "pitch", "tune real-time", "vocal bender",
    )):
        return "Pitch Shift"
    if any(term in lower for term in ("equalizer", "air eq", "kirchhoff", " eq")) or re.search(
        r"(^|[^a-z])eq([0-9 ]|$)", lower
    ):
        return "EQ"
    if any(term in lower for term in (
        "reverb", "rever", "verb", "plate", "futureverb", "vintateverb",
    )):
        return "Reverb"
    if any(term in lower for term in (
        "delay", "echo", "echoboy", "doubler", "lexicon psp42",
    )):
        return "Delay"
    if any(term in lower for term in (
        "chorus", "flanger", "flang", "phaser", "ensemble", "microshift",
        "spacemodulator", "space modulator", "ubermod", "freqecho",
    )):
        return "Modulation"
    if any(term in lower for term in (
        "saturat", "exciter", "tape", "decapitator", "overdrive", "radiator",
        "hg-2", "verve", "revival", "fg-bomber", "the monster", "distortion",
    )):
        return "Harmonic"
    if any(term in lower for term in ("imager", "pan", "headphone", "wide", "wider", "3d")):
        return "Sound Field"
    if any(term in lower for term in (
        "compress", "comp", "limiter", "gate", "transient", "clip", "kickstart",
    )):
        return "Dynamics"
    if any(term in lower for term in (
        "meter", "analy", "insight", "mastercheck", "isol8", "tuner", "spectre",
    )):
        return "Other"
    if stem in {"Ozone 11 Equalizer", "Ozone 12", "Ozone 12 Imager"}:
        return "Effect"
    return "Effect"


def embedded_label(path):
    result = subprocess.run(
        ["strings", "-a", str(path)],
        check=True,
        capture_output=True,
        text=True,
    )
    lines = [
        line.strip()
        for line in result.stdout.splitlines()
        if line.strip()
        and line.strip() not in {"FLhd", "FLdt", "11.5.5"}
        and not line.startswith("/Library/Audio/Plug-Ins/")
        and not line.endswith((".vst3", ".vst38"))
    ]
    return lines[-1] if lines else ""


def manufacturer_for(path, label):
    name = path.stem
    lower = name.lower()

    if name in WAVES or label == "Waves":
        return "Waves"
    if name in ANALOG_OBSESSION:
        return "Analog Obsession"
    if name in BABY_AUDIO:
        return "BABY Audio"
    if name in SOUNDTOYS:
        return "Soundtoys"
    if name in PLUGIN_ALLIANCE or lower.startswith("bx_"):
        return "Plugin Alliance"
    if name.startswith(("UADx ", "uaudio_")):
        return "Universal Audio"
    if name.startswith("RF-") or label == "Riverflux Audio":
        return "Riverflux Audio"
    if name.startswith("Valhalla"):
        return "Valhalla DSP"
    if name.startswith(("Pro-", "Saturn 2")):
        return "FabFilter"
    if name.startswith(("VM ", "VBC ")) or name in {
        "Fresh Air",
        "Submerge",
        "VerbSuite Classics",
    }:
        return "Slate Digital"
    if name.startswith("Auto-") or label == "Antares":
        return "Antares"
    if name.startswith(("Ozone ", "Insight ")) or label == "iZotope":
        return "iZotope"
    if name.startswith("kHs ") or label == "Kilohearts":
        return "Kilohearts"
    if name.startswith("Harrison") or label == "Harrison Audio":
        return "Harrison Audio"
    if name.startswith("Focusrite"):
        return "Focusrite"
    if name.startswith(("T-De-Esser", "T-Saturator", "Tilt EQ")):
        return "Techivation"
    if name in {"ISOL8", "dpMeter5", "mvMeter2"}:
        return "TBProAudio"
    if name == "PanCake 2":
        return "Cableguys"
    if name == "Wider":
        return "Polyverse Music"
    if name == "Serum 2 FX":
        return "Xfer Records"
    if name == "CHOWTapeModel":
        return "Chowdhury DSP"
    if name == "Kickstart 2":
        return "Nicky Romero"
    if name == "Lexicon PSP42x":
        return "PSP Audioware"
    if name == "MasterCheck2":
        return "NUGEN Audio"
    if name == "HEADPHONE LAB":
        return "beyerdynamic"
    if name == "StandardCLIP":
        return "SIR Audio Tools"
    if name == "Unisum":
        return "Tone Projects"
    if name == "Spectre":
        return "Wavesfactory"
    if name == "The God Particle" or name.startswith("Cradle "):
        return "Cradle"
    if name == "ADPTR Hype":
        return "ADPTR Audio"
    if name == "AL-1":
        return "Naturl Audio"
    if name.startswith("Auto-Tune"):
        return "Antares"
    if name == "SSL GateVerb":
        return "SSL"
    if name == "Saturation Knob":
        return "Softube"
    if name in {"MusePlugin", "MuseRecordingPlugin"}:
        return "Muse"
    if name == "Youlean Loudness Meter 2":
        return "Youlean"
    if name == "soothe3":
        return "oeksound"
    if name == "MiniMeters":
        return "MiniMeters"
    if name == "Newfangled Saturate":
        return "Newfangled Audio"
    if name == "SPAN":
        return "Voxengo"
    if name == "TSAR-1R Reverb":
        return "Softube"
    if name in {"Apogee Soft Limit"} or label == "Plugin Alliance":
        return "Plugin Alliance"
    if name in {"Atoms", "BA-1 FX Strip"}:
        return "BABY Audio"
    if name.startswith("SSL") and label != "Waves":
        return "SSL"
    if name.startswith("Maag "):
        return "Plugin Alliance"
    if name.startswith(("Black Box ", "Lindell ", "Shadow Hills ")):
        return "Plugin Alliance"
    if name == "MAXBAX":
        return "Plugin Alliance"
    if name == "Ozone 12 Vintage Compressor":
        return "iZotope"
    if name.startswith("EchoBoy") or name in SOUNDTOYS:
        return "Soundtoys"
    if name.startswith("Pan"):
        return "Soundtoys" if name == "PanMan" else "Cableguys"
    if name.startswith("FabFilter"):
        return "FabFilter"
    if name == "MoMa":
        return "Analog Obsession"

    known_labels = {
        "ADPTR Hype7": "ADPTR Audio",
        "Apogee Soft Limit": "Plugin Alliance",
        "BABY Audio": "BABY Audio",
        "FabFilter": "FabFilter",
        "FabFilter Pro-C 37": "FabFilter",
        "Harrison Audio": "Harrison Audio",
        "NUGEN Audio": "NUGEN Audio",
        "Plugin Alliance": "Plugin Alliance",
        "Slate Digital": "Slate Digital",
        "Universal Audio (UADx)": "Universal Audio",
        "Waves": "Waves",
        "beyerdynamic": "beyerdynamic",
        "iZotope": "iZotope",
        "Kilohearts": "Kilohearts",
        "Nicky Romero": "Nicky Romero",
        "Pulsar Modular": "Pulsar Modular",
        "Riverflux Audio": "Riverflux Audio",
        "Techivation": "Techivation",
        "TBProAudio": "TBProAudio",
        "Xfer Records": "Xfer Records",
        "Wide Blue Sound": "Wide Blue Sound",
        "oeksound": "oeksound",
        "AnalogObsession": "Analog Obsession",
    }
    if label in known_labels:
        return known_labels[label]

    if name.startswith("P42 "):
        return "Pulsar Modular"
    if name.startswith("uaudio_"):
        return "Universal Audio"
    if name.startswith("UADx "):
        return "Universal Audio"
    if name.startswith("Valhalla"):
        return "Valhalla DSP"
    if name.startswith("Maag "):
        return "Plugin Alliance"
    if name.startswith("RF-"):
        return "Riverflux Audio"

    return "Needs Manufacturer Review"


def main():
    apply = sys.argv[1:] == ["--apply"]
    sources = sorted(ROOT.glob("*.fst"))
    if not sources:
        raise SystemExit(f"No top-level .fst files found in {ROOT}")

    if apply and (CATEGORIES.exists() or MANUFACTURERS.exists()):
        raise SystemExit("Target organization folders already exist; refusing to overwrite.")

    rows = []
    for path in sources:
        label = embedded_label(path)
        rows.append((path, category_for(path.name), manufacturer_for(path, label)))

    print(f"Source presets: {len(rows)}")
    print("Categories:")
    for name, count in sorted(Counter(row[1] for row in rows).items()):
        print(f"  {name}: {count}")
    print("Manufacturers:")
    for name, count in sorted(Counter(row[2] for row in rows).items()):
        print(f"  {name}: {count}")

    if not apply:
        return

    for path, category, manufacturer in rows:
        for base, folder in (
            (CATEGORIES, category),
            (MANUFACTURERS, manufacturer),
        ):
            target = base / folder / path.name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)

    print(f"Created category and manufacturer copies under {ROOT}")


if __name__ == "__main__":
    main()
