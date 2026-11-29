"""Private BSP convex collision export, independent of render triangles."""
import hashlib,json,math,struct,zipfile
from pathlib import Path
from itertools import combinations
from godot_export import lump,require,read_entry,xyz
from godot_map_audit import rows

SOLID=1;WINDOW=2;GRATE=8;PLAYERCLIP=0x10000;MONSTERCLIP=0x20000
def dot(a,b):return sum(x*y for x,y in zip(a,b))
def cross(a,b):return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])
def vertices(planes):
    require(4<=len(planes)<=64,"brush plane budget")
    out={}
    for a,b,c in combinations(planes,3):
        bc=cross(b[:3],c[:3]);ca=cross(c[:3],a[:3]);ab=cross(a[:3],b[:3])
        det=dot(a[:3],bc)
        if abs(det)<1e-7:continue
        p=tuple((a[3]*bc[k]+b[3]*ca[k]+c[3]*ab[k])/det for k in range(3))
        if max(map(abs,p))>1e7 or any(dot(q[:3],p)>q[3]+.02 for q in planes):continue
        out.setdefault(tuple(round(x,3) for x in p),p)
    pts=list(out.values())
    require(4<=len(pts)<=256,"degenerate convex brush")
    a=pts[0];b=max(pts[1:],key=lambda p:math.dist(p,a))
    ab=tuple(y-x for x,y in zip(a,b))
    n=max((cross(ab,tuple(y-x for x,y in zip(a,p))) for p in pts),key=lambda n:dot(n,n))
    require(max(abs(dot(n,tuple(y-x for x,y in zip(a,p)))) for p in pts)>1e-5,"zero volume")
    return pts

def extract_collision(data):
    planes,nodes,models,leafbrush,brushes,sides=[lump(data,i,s) for i,s in ((1,20),(5,32),(14,48),(17,2),(18,12),(19,8))]
    version=struct.unpack_from("<i",data,8+10*16+8)[0]
    require(version in (0,1),"leaf version")
    stride=56 if version==0 else 32
    leaves=lump(data,10,stride)
    def model_brushes(index):
        require(0<=index<len(models)//48,"model index")
        stack=[struct.unpack_from("<i",models,index*48+36)[0]]
        seen=set();selected=set()
        while stack:
            i=stack.pop()
            if i in seen:continue
            seen.add(i)
            if i>=0:
                require(i<len(nodes)//32,"node index")
                stack.extend(struct.unpack_from("<2i",nodes,i*32+4))
            else:
                j=-i-1
                require(j<len(leaves)//stride,"leaf index")
                f,n=struct.unpack_from("<2H",leaves,j*stride+24)
                require(f+n<=len(leafbrush)//2,"leafbrush range")
                selected.update(struct.unpack_from("<H",leafbrush,k*2)[0] for k in range(f,f+n))
        require(all(i<len(brushes)//12 for i in selected),"brush index")
        return sorted(selected)
    def hull(index):
        f,n,contents=struct.unpack_from("<3i",brushes,index*12)
        require(0<=f and 4<=n<=64 and f+n<=len(sides)//8,"brush sides")
        eq=[]
        for j in range(f,f+n):
            p=struct.unpack_from("<H",sides,j*8)[0]
            require(p<len(planes)//20,"plane index")
            a=struct.unpack_from("<4f",planes,p*20)
            length=math.sqrt(dot(a[:3],a[:3]))
            require(.9<=length<=1.1 and all(math.isfinite(v) for v in a),"plane values")
            eq.append(tuple(x/length for x in a))
        pts=vertices(eq)
        return {"brush":index,"contents":contents,"points":[[round(x,6) for x in xyz(p)] for p in pts]}
    world=[];entities=[];errors=[];ignored={}
    ids=model_brushes(0)
    for i in ids:
        contents=struct.unpack_from("<i",brushes,i*12+8)[0]
        if not contents&(SOLID|WINDOW|GRATE|PLAYERCLIP|MONSTERCLIP):
            ignored[str(contents)]=ignored.get(str(contents),0)+1;continue
        try:world.append(hull(i))
        except ValueError as e:errors.append({"brush":i,"reason":str(e)})
    for eid,(fields,_) in enumerate(rows(data)):
        model=fields.get("model","")
        if not model.startswith("*"):continue
        index=int(model[1:])
        cls=fields.get("classname","")
        origin=[float(x) for x in fields.get("origin","0 0 0").split()]
        angles=[float(x) for x in fields.get("angles","0 0 0").split()]
        record={"id":eid,"cls":cls,"name":fields.get("targetname",""),"origin":xyz(origin),"angles":angles,"keys":{k.lower():v for k,v in fields.items() if k.lower() not in ("model","classname","origin","angles","hammerid","targetname")},"hulls":[]}
        for i in model_brushes(index):
            try:record["hulls"].append(hull(i))
            except ValueError as e:errors.append({"entity":eid,"brush":i,"reason":str(e)})
        entities.append(record)
    return {"map_sha256":hashlib.sha256(data).hexdigest(),"world":world,"entities":entities,"world_referenced":len(ids),"ignored_world_contents":ignored,"errors":errors}

def stage_collision(apk,destination):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    report=extract_collision(data)
    require(json.loads((destination/"map_info.json").read_text(encoding="utf-8"))["map_sha256"]==report["map_sha256"],"map mismatch")
    layout=json.loads(json.dumps(report))
    p=destination/"brush_collision.json"
    if p.exists():require(json.loads(p.read_text(encoding="utf-8"))==layout,"existing collision layout differs")
    else:
        with p.open("x",encoding="utf-8") as f:json.dump(layout,f,separators=(",",":"))
    from collections import Counter
    return {"world":len(report["world"]),"world_referenced":report["world_referenced"],"contents":dict(Counter(hex(h["contents"]) for h in report["world"])),"entities":[{"id":e["id"],"cls":e["cls"],"hulls":len(e["hulls"]),"keys":e["keys"] if e["cls"] in ("func_brush","func_breakable","trigger_hurt") else {}} for e in report["entities"]],"errors":report["errors"]}
