"""Static ELF triage; does not execute candidate binaries."""
import argparse
import json
import re
import subprocess
from pathlib import Path

def inspect(path, readelf):
    header = subprocess.run([readelf, "-h", str(path)], capture_output=True, text=True)
    if header.returncode:
        return {"file": str(path), "error": header.stderr.strip()}
    symbols = subprocess.run([readelf, "--dyn-syms", "--wide", str(path)], capture_output=True, text=True)
    dynamic = subprocess.run([readelf, "-d", str(path)], capture_output=True, text=True)
    exports = []
    for line in symbols.stdout.splitlines():
        columns = line.split()
        if len(columns) >= 8 and columns[0].endswith(":") and columns[4] in ("GLOBAL", "WEAK") and columns[6] != "UND":
            exports.append(columns[7].split("@")[0])
    return {"file": str(path),
            "aarch64": bool(re.search(r"Machine:\s*AArch64\b", header.stdout)),
            "elf64": bool(re.search(r"Class:\s*ELF64\b", header.stdout)),
            "create_interface_export": "CreateInterface" in exports,
            "needed": re.findall(r"\(NEEDED\).*?\[(.*?)\]", dynamic.stdout),
            "inspection_errors": [x.stderr.strip() for x in (symbols, dynamic) if x.returncode]}

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--readelf", default="llvm-readelf")
    args = parser.parse_args()
    if not args.directory.is_dir():
        parser.error("directory does not exist")
    files = sorted(p for p in args.directory.rglob("*.so") if p.is_file() and not p.is_symlink())
    print(json.dumps({"libraries": [inspect(p, args.readelf) for p in files], "compatibility_proven": False}, indent=2))
    return 0 if files else 2

if __name__ == "__main__":
    raise SystemExit(main())
