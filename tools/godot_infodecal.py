"""Project the authored infodecal onto the nearest actual world face.
Static decal placement approximation; preserve VMT scale and original texture.
"""
import hashlib,json,math,zipfile
from pathlib import Path
from godot_export import Glb,read_entry,require,world,SCALE,xyz
from godot_overlays import sub,dot,cross,unit,projected

def source(p):
    return (p[0]/SCALE,-p[2]/SCALE,p[1]/SCALE)

def find_plane(triangles,origin):
    best=None
    for tri in triangles:
        a,b,c=tri
        n=cross(sub(b,a),sub(c,a))
        if dot(n,n)<1e-12:continue
        n=unit(n)
        d=dot(sub(origin,a),n)
        if abs(d)>8 or (best is not None and abs(d)>=best[0]):continue
        point=tuple(origin[i]-n[i]*d for i in range(3))
        if min(dot(cross(sub(y,x),sub(point,x)),n) for x,y in ((a,b),(b,c),(c,a)))<-.01:continue
        if d<0:n=tuple(-x for x in n)
        best=(abs(d),point,n)
    require(best is not None,"infodecal surface not found")
    return best

def stage_infodecal(apk,destination):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    layout=json.loads((destination/"scenery_layout.json").read_text())
    require(layout["map_sha256"]==digest,"decal layout mismatch")
    rows=[r for r in layout["entities"] if r["cls"]=="infodecal"]
    require(len(rows)==1,"expected one static decal")
    row=rows[0];mat=layout["textures"][row["material"]]
    origin=source(row["position"])
    groups,_=world(data)
    triangles=[tuple(source(r[0]) for r in vertices[j:j+3]) for vertices in groups.values() for j in range(0,len(vertices),3)]
    distance,center,n=find_plane(triangles,origin)
    axis=(0,0,1) if abs(n[2])<.95 else (0,1,0)
    u=unit(cross(axis,n));v=unit(cross(n,u))
    scale=float(mat["fields"].get("$decalscale","0.25"))
    width,height=(x*scale for x in mat["dimensions"])
    corners=[(-width/2,-height/2),(-width/2,height/2),(width/2,height/2),(width/2,-height/2)]
    uvs=[(0,1),(0,0),(1,0),(1,1)]
    vertices=[]
    for tri in triangles:
        # Restrict to coplanar world triangles near the selected plane.
        if any(abs(dot(sub(p,center),n))>.5 for p in tri):continue
        area=cross(sub(tri[1],tri[0]),sub(tri[2],tri[0]))
        if dot(area,area)<1e-12 or abs(dot(unit(area),n))<.98:continue
        vertices.extend(projected([(p,p) for p in tri],corners,uvs,center,u,v,n,.25))
    require(0<len(vertices)<=18000,"decal mesh")
    image=(destination/"scenery_textures"/mat["file"]).read_bytes()
    class DecalGlb(Glb):
        def material(self,key):
            if key in self.materials:return self.materials[key]
            im=self.add("images",{"bufferView":self.view(image),"mimeType":"image/png"})
            tex=self.add("textures",{"source":im,"sampler":0})
            index=self.add("materials",{"name":"infodecal","pbrMetallicRoughness":{"baseColorTexture":{"index":tex},"metallicFactor":0,"roughnessFactor":1},"doubleSided":True,"alphaMode":"BLEND"})
            self.materials[key]=index
            return index
    g=DecalGlb(lambda _:None);g.node("infodecal",g.mesh({"infodecal":vertices},"infodecal"))
    blob=g.bytes()
    report={"map_sha256":digest,"id":row["id"],"material":row["material"],"triangles":len(vertices)//3,"distance_m":distance*SCALE,"center":xyz(center),"normal":(n[0],n[2],-n[1]),"dimensions_m":[width*SCALE,height*SCALE],"glb_sha256":hashlib.sha256(blob).hexdigest()}
    for name,raw in (("map_infodecal.glb",blob),("map_infodecal.json",json.dumps(report,separators=(",",":")).encode())):
        p=destination/name
        if p.exists():require(p.read_bytes()==raw,"existing decal differs")
        else:
            with p.open("xb") as f:f.write(raw)
    return report
