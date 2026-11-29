"""Resolve a bounded set of local VMT/VTF dependencies for personal APK previews."""
import hashlib
import io
import re
import struct
from collections import Counter
from pathlib import Path
import zipfile

LIMIT = 8 * 1024 * 1024
TOTAL = 32 * 1024 * 1024
MAX_TEXTURES = 200

def normal(name):
    name = name.replace("\\", "/").lower().strip()
    parts = name.split("/")
    if not name or len(name) > 512 or any(not p or p in (".", "..") or ":" in p or "\0" in p for p in parts):
        return None
    return name

def material_path(name, suffix):
    name = normal(name)
    if not name:
        return None
    if not name.startswith("materials/"):
        name = "materials/" + name
    return name if name.endswith(suffix) else name + suffix

def safe_file(root, path):
    p = path.resolve()
    if not p.is_relative_to(root.resolve()) or not p.is_file():
        return None
    return p

def parse_vpk(path, audio=False, sound_scripts=False, color_luts=False, particles=False, mail=False):
    with path.open("rb") as f:
        head = f.read(12)
        magic, version, size = struct.unpack("<III", head)
        if magic != 0x55AA1234 or version not in (1, 2) or size > 32*1024*1024:
            raise ValueError("VPK header")
        start = 12 if version == 1 else 28
        f.seek(start)
        tree = f.read(size)
    if len(tree) != size:
        raise ValueError("VPK tree")
    pos = 0
    result = {}
    def string():
        nonlocal pos
        end = tree.find(b"\0", pos, min(len(tree), pos+4097))
        if end < 0:
            raise ValueError("VPK string")
        value = tree[pos:end].decode("utf-8", "replace")
        pos = end+1
        return value
    count = 0
    while (ext := string()):
        while (folder := string()):
            while (name := string()):
                _, preload, archive, offset, length, end = struct.unpack_from("<IHHIIH", tree, pos)
                pos += 18
                if end != 65535 or pos+preload > len(tree):
                    raise ValueError("VPK entry")
                count += 1
                if count > 500000:
                    raise ValueError("VPK entry limit")
                full = normal(("" if folder == " " else folder + "/") + name + "." + ext)
                if full and ((full.startswith("materials/") and ext.lower() in ("vmt", "vtf")) or (full.startswith("models/") and ext.lower() in ("mdl", "vvd", "vtx")) or (audio and full.startswith("sound/") and ext.lower()=="wav") or (sound_scripts and full.startswith("scripts/") and ext.lower()=="txt") or (color_luts and (full.startswith("materials/") or full.startswith("scripts/")) and ext.lower()=="raw") or (particles and ((full.startswith("particles/") and ext.lower() in ("pcf","txt")) or (full.startswith("scripts/") and ext.lower()=="txt"))) or (mail and full.startswith("resource/mail/") and ext.lower()=="txt")) and preload+length <= LIMIT:
                    target = path if archive == 0x7fff else path.with_name(path.name[:-8] + f"_{archive:03d}.vpk")
                    result[full] = (target, (start+size if archive == 0x7fff else 0)+offset, length, tree[pos:pos+preload])
                pos += preload
    return result

def bsp_lump(data, number):
    off, length, _, compressed = struct.unpack_from("<4i", data, 8+16*number)
    if off < 0 or length < 0 or off+length > len(data) or compressed:
        return b""
    return data[off:off+length]

def material_order(data):
    strings = bsp_lump(data, 43)
    table = bsp_lump(data, 44)
    names = []
    if len(table)%4:
        return names
    for (off,) in struct.iter_unpack("<i", table):
        end = strings.find(b"\0", off, off+1024) if 0 <= off < len(strings) else -1
        names.append(normal(strings[off:end].decode("utf-8", "replace")) if end >= 0 else None)
    texinfo, texdata, faces = (bsp_lump(data, n) for n in (6,2,7))
    freq = Counter()
    for p in range(0, len(faces)-55, 56):
        t = struct.unpack_from("<h", faces,p+10)[0]
        if 0 <= t < len(texinfo)//72:
            flags, td = struct.unpack_from("<ii",texinfo,t*72+64)
            if flags & 0x386 or not 0 <= td < len(texdata)//32:
                continue
            idx = struct.unpack_from("<i",texdata,td*32+12)[0]
            if 0 <= idx < len(names) and names[idx]:
                freq[names[idx]] += 1
    return [n for n,_ in freq.most_common()] + [n for n in dict.fromkeys(names) if n and n not in freq]

BASE = re.compile(r'(?i)(?:"\$basetexture"|\$basetexture)\s+"?([^"\s{}]+)')
INCLUDE = re.compile(r'(?i)(?:"include"|include)\s+"?([^"\s{}]+)')

def stage_materials(game, bsp, destination, include_models=False):
    if not bsp.is_file() or bsp.stat().st_size > 64*1024*1024:
        raise ValueError("BSP size")
    data = bsp.read_bytes()
    names = material_order(data)
    roots = [p for p in (game/"reactivedrop", game/"swarm", game/"platform") if p.is_dir()]
    index = {}
    for root in roots:
        for path in sorted(root.glob("*_dir.vpk"))[:32]:
            try:
                p = safe_file(game, path)
                if p:
                    for key, entry in parse_vpk(p,audio=include_models).items():
                        index.setdefault(key, entry)
            except (OSError, ValueError, struct.error):
                continue
    try:
        pak = zipfile.ZipFile(io.BytesIO(bsp_lump(data,40)))
        embedded = {normal(info.filename): info for info in pak.infolist() if info.file_size <= LIMIT}
    except (zipfile.BadZipFile, OSError):
        pak, embedded = None, {}
    def read(name):
        if not name:
            return None
        if pak and name in embedded:
            try:
                with pak.open(embedded[name]) as f:
                    value = f.read(LIMIT+1)
                    if len(value) <= LIMIT:
                        return value
            except (OSError, RuntimeError, NotImplementedError, zipfile.BadZipFile):
                pass
        for root in roots:
            try:
                p = safe_file(root, root/name)
                if p and p.stat().st_size <= LIMIT:
                    return p.read_bytes()
            except OSError:
                pass
        entry = index.get(name)
        if entry:
            path, off, length, preload = entry
            try:
                p = safe_file(game, path)
                if p and off+length <= p.stat().st_size:
                    with p.open("rb") as f:
                        f.seek(off)
                        return preload+f.read(length)
            except OSError:
                pass
        return None
    def base_texture(name, visited):
        if not name or name in visited or len(visited)>=8:
            return None
        visited.add(name)
        raw = read(name)
        if raw is None or len(raw)>65536:
            return None
        text = raw.decode("utf-8", "replace")
        text = re.sub(r"//[^\r\n]*", "", text)
        match = BASE.search(text)
        if match:
            return material_path(match.group(1), ".vtf")
        match = INCLUDE.search(text)
        return base_texture(material_path(match.group(1), ".vmt"), visited) if match else None
    dest = destination/"preview_materials"
    dest.mkdir(exist_ok=True)
    total = count = 0
    staged = set()
    rejected = set()
    tile_cache={}
    if include_models:
        from vtf_tiles import decode_tile
    def stage_one(name):
        nonlocal total,count
        name=normal(name)
        if not name:return None
        if name in staged:return name
        if name in rejected or count>=(768 if include_models else MAX_TEXTURES):return None
        texture=base_texture(material_path(name,".vmt"),set())
        if include_models and texture in tile_cache:
            raw=tile_cache[texture]
        else:
            raw=read(texture)
            if raw is not None and include_models:
                try:raw=decode_tile(raw)
                except (ValueError,struct.error):raw=None
                tile_cache[texture]=raw
        if raw is None or (not include_models and not raw.startswith(b"VTF\0")) or total+len(raw)>TOTAL:
            rejected.add(name);return None
        filename=hashlib.sha256(name.encode("utf-8")).hexdigest()+(".rgba" if include_models else ".vtf")
        (dest/filename).write_bytes(raw)
        total+=len(raw);count+=1;staged.add(name)
        return name
    def resolve_model(candidates):
        for candidate in candidates:
            name=normal(candidate)
            if not name:continue
            if name.startswith("materials/"):name=name[10:]
            if name.endswith(".vmt"):name=name[:-4]
            match=stage_one(name)
            if match:return match
        return None
    try:
        for name in names:stage_one(name)
        world_count=count
        model_report = None
        if include_models:
            from collect_preview_models import stage_instances
            model_report = stage_instances(data, destination, read, resolve_model)
            print("Preview models:", model_report, flush=True)
            from collect_actor_preview import stage_actor
            print("Preview actor:",stage_actor(data,destination,read,resolve_model),flush=True)
            print("Preview marine:",stage_actor(data,destination,read,resolve_model,"models/swarm/marine/marine","models/swarm/marine/marine_anims","preview_marine.bin"),flush=True)
            from collect_preview_audio import stage_audio
            print("Preview audio:",stage_audio(destination,read,combat=True),flush=True)
    finally:
        if pak:
            pak.close()
    return {"references":len(names),"resolved":world_count,"model_materials":count-world_count,"bytes":total}
