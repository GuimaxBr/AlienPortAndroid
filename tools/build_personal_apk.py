"""Build a local Android preview APK with one original, locally obtained BSP."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PRIVATE = ROOT / ".private-assets"
MAX = 64 * 1024 * 1024

def validate_map(path):
    size = path.stat().st_size
    if not 1036 <= size <= MAX:
        raise ValueError("BSP size outside viewer limits")
    with path.open("rb") as stream:
        header = stream.read(1036)
        magic, version = struct.unpack_from("<4si", header)
        if magic != b"VBSP" or version not in (19, 20, 21):
            raise ValueError("unsupported BSP version")
        spans = []
        for index, stride in ((3, 12), (12, 4)):
            offset, length, _, fourcc = struct.unpack_from("<4i", header, 8 + index * 16)
            if offset < 0 or length <= 0 or offset + length > size or length % stride or fourcc:
                raise ValueError("unsupported or compressed geometry")
            spans.append((offset, length))
        if spans[1][1] // 4 > 300000:
            raise ValueError("too many edges")
        stream.seek(spans[1][0])
        edges = stream.read(spans[1][1])
        if any(i >= spans[0][1] // 12 for (i,) in struct.iter_unpack("<H", edges)):
            raise ValueError("invalid vertex index")
    return size

def pick_map(game, requested=None):
    maps = game / "reactivedrop" / "maps"
    if not maps.is_dir():
        raise SystemExit("Game directory must contain reactivedrop/maps; install with Steam or specify --game-dir.")
    if requested and (Path(requested).name != requested or not requested.lower().endswith(".bsp")):
        raise SystemExit("--map must be a BSP filename, not a path.")
    candidates = [maps / requested] if requested else sorted(maps.glob("*.bsp"))
    valid = []
    for p in candidates:
        if p.is_file():
            try:
                valid.append((validate_map(p), p))
            except (ValueError, OSError) as exc:
                print(f"Skipping {p.name}: {exc}")
    if not valid:
        raise SystemExit("No compatible BSP found. Compressed or large maps are not supported yet.")
    return min(valid, key=lambda x: (x[0], x[1].name))[1]

def stage_map(path, destination):
    validate_map(path)
    destination.mkdir(parents=True, exist_ok=True)
    target = destination / "original_map.bsp"
    shutil.copyfile(path, target)
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    (destination / "original_map.txt").write_text(path.name + "\nSHA-256: " + digest + "\n", encoding="utf-8")
    return digest

def default_game():
    roots = [Path(os.environ.get("PROGRAMFILES(X86)", r"C:\Program Files (x86)")) / "Steam",
             Path.home() / ".steam" / "steam", Path.home() / ".local/share/Steam"]
    for root in roots:
        path = root / "steamapps/common/Alien Swarm Reactive Drop"
        if (path / "reactivedrop/maps").is_dir():
            return path
    return None

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game-dir", type=Path)
    parser.add_argument("--steamcmd", help="SteamCMD executable; attempt anonymous download if no local game")
    parser.add_argument("--map", help="Optional BSP filename")
    parser.add_argument("--gradle", default="gradle")
    parser.add_argument("--personal-use", action="store_true", required=True, help="Build for personal local use; do not publish original assets without permission")
    args = parser.parse_args()
    if os.environ.get("CI") or os.environ.get("GITHUB_ACTIONS"):
        parser.error("Personal assets must not be built by public CI")
    game = args.game_dir or default_game()
    if not game and args.steamcmd:
        game = PRIVATE / "steam-game"
        game.mkdir(parents=True, exist_ok=True)
        steamcmd = shutil.which(args.steamcmd) or str(Path(args.steamcmd).resolve())
        subprocess.run([steamcmd, "+@ShutdownOnFailedCommand", "1", "+@NoPromptForPassword", "1",
                        "+@sSteamCmdForcePlatformType", "windows", "+force_install_dir", str(game),
                        "+login", "anonymous", "+app_update", "563560", "validate", "+quit"], check=True)
    if not game:
        parser.error("Install the game via Steam or pass --game-dir or --steamcmd.")
    selected = pick_map(game.resolve(), args.map)
    PRIVATE.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=PRIVATE, prefix="stage-") as tmp:
        digest = stage_map(selected, Path(tmp))
        from collect_preview_materials import stage_materials
        print("Preview materials:", stage_materials(game.resolve(), selected, Path(tmp), include_models=True), flush=True)
        gradle = shutil.which(args.gradle) or args.gradle
        subprocess.run([gradle, "-p", str(ROOT / "android-app"), "--no-daemon",
                        "-PpersonalAssetsDir=" + tmp, ":app:assembleDebug"], check=True)
        apk = ROOT / "android-app/app/build/outputs/apk/debug/app-debug.apk"
        with zipfile.ZipFile(apk) as z:
            actual = hashlib.sha256(z.read("assets/original_map.bsp")).hexdigest()
            if actual != digest:
                raise SystemExit("APK asset checksum mismatch")
            for texture in (Path(tmp) / "preview_materials").iterdir():
                if hashlib.sha256(z.read("assets/preview_materials/" + texture.name)).digest() != hashlib.sha256(texture.read_bytes()).digest():
                    raise SystemExit("APK texture checksum mismatch")
            for sound in (Path(tmp) / "preview_audio").glob("*.wav"):
                if hashlib.sha256(z.read("assets/preview_audio/" + sound.name)).digest() != hashlib.sha256(sound.read_bytes()).digest():
                    raise SystemExit("APK audio checksum mismatch")
            actor = Path(tmp) / "preview_actor.bin"
            if actor.exists() and hashlib.sha256(z.read("assets/preview_actor.bin")).digest() != hashlib.sha256(actor.read_bytes()).digest():
                raise SystemExit("APK actor checksum mismatch")
            marine = Path(tmp) / "preview_marine.bin"
            if marine.exists() and hashlib.sha256(z.read("assets/preview_marine.bin")).digest() != hashlib.sha256(marine.read_bytes()).digest():
                raise SystemExit("APK marine checksum mismatch")
            props = Path(tmp) / "preview_props.bin"
            if props.exists() and hashlib.sha256(z.read("assets/preview_props.bin")).digest() != hashlib.sha256(props.read_bytes()).digest():
                raise SystemExit("APK prop mesh checksum mismatch")
        output = PRIVATE / "AlienPort-personal.apk"
        shutil.copyfile(apk, output)
        print(f"Original map: {selected.name}\nSHA-256: {digest}\nPrivate APK: {output}")

if __name__ == "__main__":
    main()
