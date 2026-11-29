"""Private GPU-skinned actors with bounded original local MDL animation samples."""
import os,math,struct,hashlib,json,zipfile
from pathlib import Path
from array import array
from collections import defaultdict
from godot_export import Glb,xyz,require,read_entry
from collect_preview_materials import parse_vpk,safe_file,normal as safe_name,LIMIT
from collect_preview_models import mdl_triangles
from collect_actor_preview import retarget_map,included_pose,skin_vertex
from studio_animation import skeleton,clips,sample,global_pose,rotate
from godot_actor_export import normal,scalar

SPECS={
 "marine":("models/swarm/marine/marine","models/swarm/marine/marine_anims",
           {"idle":"@Idle_Angry","run":"a_RunN","reload":"@reload_smg1","hurt":"@flinch1"}),
 "drone":("models/aliens/drone/drone",None,
          {"idle":"@Run_idle_pose","run":"@Run","attack":"@Attack01","hurt":"@Flinch_Small","death":"@Death01"})
}

def reader(game, audio=False, color_luts=False, particles=False, mail=False):
    game=Path(game)
    roots=[p for p in (game/"reactivedrop",game/"swarm") if p.is_dir()]
    require(roots,"game missing")
    index={}
    for root in roots:
        for p in sorted(root.glob("*_dir.vpk"))[:32]:
            if safe_file(game,p):
                for key,value in parse_vpk(p,audio=audio,sound_scripts=audio,color_luts=color_luts,particles=particles,mail=mail).items():index.setdefault(key,value)
    def read(name):
        if not name or safe_name(name)!=name:return None
        for root in roots:
            p=safe_file(root,root/name)
            if p and p.stat().st_size<=LIMIT:return p.read_bytes()
        if name in index:
            path,offset,length,preload=index[name]
            p=safe_file(game,path)
            if p and 0<=offset and 0<=length<=LIMIT and offset+length<=p.stat().st_size:
                with p.open("rb") as f:
                    f.seek(offset);return preload+f.read(length)
        return None
    read.index=tuple(index)
    return read

def quat(q):return (q[0],q[2],-q[1],q[3])

def inverse_matrix(pos,q):
    p=xyz(pos);x,y,z,w=quat(q);inv=(-x,-y,-z,w)
    cols=[rotate(inv,b) for b in ((1,0,0),(0,1,0),(0,0,1))]
    return [v for c in cols for v in (*c,0)]+[*rotate(inv,tuple(-v for v in p)),1]

def packed(g,values,typecode,component,kind,width,target=None):
    require(len(values)%width==0 and len(values)>0,"accessor count")
    data=array(typecode,values)
    if os.sys.byteorder!="little":data.byteswap()
    return g.add("accessors",{"bufferView":g.view(data.tobytes(),target),"componentType":component,"count":len(data)//width,"type":kind})

def build_actor(read,tile,name,spec=None):
    root,anim_root,selection=spec if spec is not None else SPECS[name]
    mdl,vvd=read(root+".mdl"),read(root+".vvd")
    vtx=read(root+".dx90.vtx") or read(root+".vtx")
    require(mdl and vvd and vtx,"actor files missing")
    bones=skeleton(mdl);bind=global_pose(bones,[(b["pos"],b["quat"]) for b in bones])
    require(0<len(bones)<=256,"skin bone count")
    # Larger shieldbug has no smaller authored LOD within the common budget.
    # Permit its separate bounded mesh budget, without changing other actors.
    budget=120000 if name=="shieldbug" else 60000
    rows=[]
    for lod in range(2,8):
        rows=mdl_triangles(mdl,vvd,vtx,lod_level=lod,textured=True,weighted=True)
        if 0<len(rows)<=budget:break
    require(0<len(rows)<=budget,"actor triangle budget")
    # Check original inverse bind data against the geometry before using the equivalent rigid matrices.
    error=max(math.dist(p,skin_vertex(p,w,bones,bind)) for p,uv,refs,w in rows)
    require(error<2,"bind mismatch")
    anim=read(anim_root+".mdl") if anim_root else mdl
    require(anim,"animation model missing")
    source=skeleton(anim)
    mapping=retarget_map(bones,source) if anim_root else list(range(len(bones)))
    require(sum(i>=0 for i in mapping)>=len(bones)*.65,"bone mapping")
    by_name={c["name"].lower():c for c in clips(anim)}
    g=Glb(tile);g.doc.update(skins=[],animations=[])
    # Keep authored hierarchy, including every root, and skin mesh as sibling.
    for i,b in enumerate(bones):
        node={"name":b["name"],"translation":xyz(b["pos"]),"rotation":quat(b["quat"])}
        children=[j for j,k in enumerate(bones) if k["parent"]==i]
        if children:node["children"]=children
        g.add("nodes",node)
        if b["parent"]<0:g.doc["scenes"][0]["nodes"].append(i)
    inverse=packed(g,[v for p,q in bind for v in inverse_matrix(p,q)],"f",5126,"MAT4",16)
    g.add("skins",{"joints":list(range(len(bones))),"inverseBindMatrices":inverse})
    groups=defaultdict(list);resolved={}
    for j in range(0,len(rows),3):
        tri=rows[j:j+3];refs=tri[0][2]
        if refs not in resolved:
            chosen=""
            for ref in refs:
                key=safe_name(ref)
                if key.startswith("materials/"):key=key[10:]
                if key.endswith(".vmt"):key=key[:-4]
                if tile(key) is not None:chosen=key;break
            resolved[refs]=chosen
        pts=[xyz(r[0]) for r in tri]
        norm=normal(*pts)
        if norm is None:continue
        for pt,(_,uv,_,weights) in zip(pts,tri):
            total=sum(w for _,w in weights)
            require(.95<=total<=1.05 and all(0<=i<len(bones) and w>=0 for i,w in weights),"vertex weights")
            ids=[i for i,w in weights];ws=[w/total for i,w in weights]
            groups[resolved[refs]].append((pt,uv,norm,tuple(ids+[0]*(4-len(ids))),tuple(ws+[0.]*(4-len(ws)))))
    primitives=[];vertices=triangles=0
    for mat,items in groups.items():
        unique={};verts=[];indices=[]
        for row in items:
            if row not in unique:unique[row]=len(verts);verts.append(row)
            indices.append(unique[row])
        require(len(verts)<65536,"index width")
        attrs={}
        for key,k,width in (("POSITION",0,3),("TEXCOORD_0",1,2),("NORMAL",2,3),("WEIGHTS_0",4,4)):
            attrs[key]=g.accessor([v for row in verts for v in row[k]],width,key=="POSITION")
        attrs["JOINTS_0"]=packed(g,[v for row in verts for v in row[3]],"H",5123,"VEC4",4,34962)
        primitives.append({"attributes":attrs,"indices":packed(g,indices,"H",5123,"SCALAR",1,34963),"material":g.material(mat)})
        vertices+=len(verts);triangles+=len(indices)//3
    require(primitives,"empty actor")
    mesh=g.add("meshes",{"name":name,"primitives":primitives})
    g.doc["scenes"][0]["nodes"].append(g.add("nodes",{"name":name+"_mesh","mesh":mesh,"skin":0}))
    report={}
    for label,original in selection.items():
        clip=by_name.get(original.lower())
        require(clip and clip["fps"]>0,"missing clip "+original)
        last=clip["frames"]-1
        intervals=max(1,min(last,math.ceil(last/clip["fps"]*20)))
        frames=sorted(set(round(k*last/intervals) for k in range(intervals+1)))
        poses=[sample(anim,source,clip,f) for f in frames]
        if label=="idle" and original==selection.get("run"):
            poses=poses[:1];frames=frames[:1]
        if anim_root:poses=[included_pose(bones,mapping,p) for p in poses]
        times=[f/clip["fps"] for f in frames]
        if len(times)==1:times.append(1.0);poses.append(poses[0])
        time=scalar(g,times,True)
        animation={"name":label,"samplers":[],"channels":[]}
        for i,b in enumerate(bones):
            translations=[xyz(p[i][0]) for p in poses]
            rotations=[]
            for p in poses:
                q=quat(p[i][1])
                if rotations and sum(a*b for a,b in zip(q,rotations[-1]))<0:q=tuple(-v for v in q)
                rotations.append(q)
            for path,values,width in (("translation",translations,3),("rotation",rotations,4)):
                out=packed(g,[v for row in values for v in row],"f",5126,"VEC"+str(width),width)
                index=len(animation["samplers"])
                animation["samplers"].append({"input":time,"output":out,"interpolation":"LINEAR"})
                animation["channels"].append({"sampler":index,"target":{"node":i,"path":path}})
        g.add("animations",animation)
        report[label]={"source":original,"samples":len(times),"seconds":times[-1]}
    blob=g.bytes()
    require(len(blob)<16*1024*1024,"skeletal GLB budget")
    return blob,{"name":name,"triangles":triangles,"vertices":vertices,"bones":len(bones),"clips":report,"bytes":len(blob),"textured_materials":len(g.doc.get("images",[])),"bind_error":error,"requested_lod":lod}

def stage_skeletal(apk,destination,game=None):
    destination=Path(destination)
    require((destination/"project.godot").is_file(),"existing project required")
    if game is None:
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    result=[]
    with zipfile.ZipFile(apk) as z:
        bsp=read_entry(z,"assets/original_map.bsp",64*1024*1024)
        require(json.loads((destination/"map_info.json").read_text())["map_sha256"]==hashlib.sha256(bsp).hexdigest(),"map mismatch")
        cache={}
        def tile(name):
            if name not in cache:
                try:cache[name]=read_entry(z,"assets/preview_materials/"+hashlib.sha256(name.encode()).hexdigest()+".rgba",16384)
                except KeyError:cache[name]=None
            return cache[name]
        read=reader(game)
        for name in SPECS:
            output=destination/(name+"_skeletal.glb")
            if output.exists():
                result.append({"name":name,"status":"existing, preserved"});continue
            blob,report=build_actor(read,tile,name)
            with output.open("xb") as f:f.write(blob)
            result.append(report)
    return result
