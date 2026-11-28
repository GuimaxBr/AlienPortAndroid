"""Read-only heuristic inventory of a local SDK checkout."""
import argparse
import json
import re
from pathlib import Path

PATTERNS = {
    "windows": r"\b(?:windows\.h|WinMain|LoadLibrary[AW]?|GetProcAddress|_WIN32)\b",
    "directx": r"\b(?:d3d9\.h|d3d11\.h|IDirect3D\w*|Direct3DCreate9)\b",
    "steam": r"\b(?:SteamAPI_\w+|steam_api\.h|ISteam\w+)\b",
    "assembly": r"\b(?:__asm|_asm|__i386__|_M_IX86)\b",
    "interfaces": r"\b(?:CreateInterface|CreateInterfaceFn)\b",
}
def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sdk", type=Path)
    root = parser.parse_args().sdk.resolve()
    if not root.is_dir():
        parser.error("SDK directory does not exist")
    report = {"matches": {k: [] for k in PATTERNS}, "build_files": [], "binaries": [], "errors": []}
    for path in sorted(root.rglob("*")):
        if path.is_symlink() or ".git" in path.relative_to(root).parts or not path.is_file():
            continue
        name = path.relative_to(root).as_posix()
        suffix = path.suffix.lower()
        if suffix in {".sln", ".vcxproj", ".vpc", ".mak"} or path.name == "CMakeLists.txt":
            report["build_files"].append(name)
        if suffix in {".dll", ".lib", ".so", ".a", ".exe"}:
            report["binaries"].append(name)
        if suffix not in {".h", ".hpp", ".c", ".cpp", ".inl", ".vcxproj", ".vpc"}:
            continue
        try:
            if path.stat().st_size > 4_000_000:
                report["errors"].append({"file": name, "reason": "size limit"})
                continue
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError as exc:
            report["errors"].append({"file": name, "reason": str(exc)})
            continue
        for number, line in enumerate(lines, 1):
            for key, pattern in PATTERNS.items():
                if re.search(pattern, line, re.I):
                    report["matches"][key].append({"file": name, "line": number})
    print(json.dumps(report, indent=2))
if __name__ == "__main__":
    main()
