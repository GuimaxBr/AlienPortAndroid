"""Bounded Source MDL skeletal metadata and local non-sectioned animation sampling.

Independent format reader. No engine code is copied. Unsupported delta, external,
sectioned or procedural animation is explicitly rejected, not guessed.
"""
import math
import struct

def read(fmt,data,p):
    if p<0 or p+struct.calcsize(fmt)>len(data):raise ValueError("MDL range")
    return struct.unpack_from(fmt,data,p)

def integer(data,p):return read("<i",data,p)[0]

def table(data,p,n,stride,cap):
    if p<0 or n<0 or n>cap or p+n*stride>len(data):raise ValueError("MDL table")

def string(data,p):
    if not 0<=p<len(data):raise ValueError("MDL string")
    end=data.find(b"\0",p,p+512)
    if end<0:raise ValueError("MDL string terminator")
    return data[p:end].decode("utf-8","replace")

def finite(values):
    if not all(math.isfinite(v) and abs(v)<1e7 for v in values):raise ValueError("MDL numeric value")
    return values

def unit(q):
    length=math.sqrt(sum(v*v for v in q))
    if not .01<length<2:raise ValueError("quaternion length")
    return tuple(v/length for v in q)

def skeleton(data):
    if data[:4]!=b"IDST" or not 44<=integer(data,4)<=49:raise ValueError("MDL header")
    n,p=read("<2i",data,156)
    table(data,p,n,216,256)
    bones=[]
    for j in range(n):
        b=p+j*216
        parent=integer(data,b+4)
        if parent<-1 or parent>=j:raise ValueError("bone hierarchy")
        bones.append({"name":string(data,b+integer(data,b)),"parent":parent,
            "pos":finite(read("<3f",data,b+32)),
            "quat":unit(finite(read("<4f",data,b+44))),
            "rot":finite(read("<3f",data,b+60)),
            "posscale":finite(read("<3f",data,b+72)),
            "rotscale":finite(read("<3f",data,b+84)),
            "inverse_bind":finite(read("<12f",data,b+96)),
            "procedure":integer(data,b+164)})
    return bones

def clips(data):
    n,p=read("<2i",data,180)
    table(data,p,n,100,4096)
    result=[]
    for j in range(n):
        b=p+j*100
        fps,flags,frames=read("<fii",data,b+8)
        block,index=read("<ii",data,b+52)
        section=integer(data,b+84)
        if integer(data,b+80)!=0 and section==0:section=-1
        if not math.isfinite(fps) or fps<0 or fps>1000 or not 0<frames<=100000:raise ValueError("clip bounds")
        result.append({"name":string(data,b+integer(data,b+4)),"fps":fps,"frames":frames,
                       "flags":flags,"block":block,"section":section,
                       "offset":b+index if index>0 else -1})
    return result

def axis_value(data,p,frame,end):
    """Decode one signed-short run stream at an integer frame."""
    if frame<0 or frame>100000:raise ValueError("frame")
    while frame>=0:
        if p<0 or p+2>end:raise ValueError("run bounds")
        valid,total=read("<BB",data,p)
        if not 0<valid<=total or p+2+valid*2>end:raise ValueError("run header")
        if frame<total:return read("<h",data,p+2+2*min(frame,valid-1))[0]
        frame-=total;p+=2+valid*2
    raise ValueError("run")

def channels(data,p,frame,end):
    if p+6>end:raise ValueError("channel table")
    offsets=read("<3h",data,p)
    if any(v<0 or 0<v<6 for v in offsets):raise ValueError("channel offset")
    return tuple(axis_value(data,p+v,frame,end) if v else 0 for v in offsets)

def euler_quat(rot):
    x,y,z=(v*.5 for v in rot)
    a,b,c=math.sin(x),math.sin(y),math.sin(z)
    d,e,f=math.cos(x),math.cos(y),math.cos(z)
    return unit((a*e*f-d*b*c,d*b*f+a*e*c,d*e*c-a*b*f,d*e*f+a*b*c))

def packed_quat(data,p,bits):
    if bits==48:
        a,b,c=read("<3H",data,p)
        xyz=((a-32768)/32768,(b-32768)/32768,((c&32767)-16384)/16384)
        neg=c>>15
    elif bits==64:
        word=read("<Q",data,p)[0]
        xyz=tuple((((word>>(21*i))&2097151)-1048576)/1048576.5 for i in range(3))
        neg=word>>63
    else:raise ValueError("quaternion encoding")
    remain=1-sum(v*v for v in xyz)
    if remain<-.001:raise ValueError("packed quaternion")
    return unit(xyz+((-1 if neg else 1)*math.sqrt(max(0,remain)),))

def sample(data,bones,clip,frame):
    if clip["block"]!=0 or clip["section"]!=0 or clip["offset"]<0 or clip["flags"]&4:
        raise ValueError("unsupported clip storage or delta")
    if not 0<=frame<clip["frames"]:raise ValueError("clip frame")
    pose=[(b["pos"],b["quat"]) for b in bones]
    p=clip["offset"];seen=set()
    for _ in range(len(bones)+1):
        bone,flags,step=read("<BBh",data,p)
        if bone==255:return pose
        if bone>=len(bones) or bone in seen or step<0 or 0<step<4:raise ValueError("animation node")
        rawrot=flags&(2|32)
        if flags&~(1|2|4|8|32) or rawrot==(2|32) or (flags&1 and flags&4) or (rawrot and flags&(4|8)) or (flags&1 and flags&8):
            raise ValueError("unsupported node encoding")
        seen.add(bone);end=p+step if step else len(data)
        if end>len(data):raise ValueError("node range")
        q=p+4;b=bones[bone];pos,quat=pose[bone]
        if rawrot:
            size=6 if rawrot==2 else 8
            if q+size>end:raise ValueError("raw rotation")
            quat=packed_quat(data,q,size*8);q+=size
        if flags&8:
            v=channels(data,q,frame,end);q+=6
            quat=euler_quat(tuple(b["rot"][i]+v[i]*b["rotscale"][i] for i in range(3)))
        if flags&4:
            v=channels(data,q,frame,end)
            pos=finite(tuple(b["pos"][i]+v[i]*b["posscale"][i] for i in range(3)))
        elif flags&1:
            if q+6>end:raise ValueError("raw position")
            pos=finite(read("<3e",data,q))
        pose[bone]=(pos,quat)
        if not step:return pose
        p=end
    raise ValueError("node limit")

def rotate(q,v):
    x,y,z,w=q;a,b,c=v
    tx,ty,tz=2*(y*c-z*b),2*(z*a-x*c),2*(x*b-y*a)
    return (a+w*tx+y*tz-z*ty,b+w*ty+z*tx-x*tz,c+w*tz+x*ty-y*tx)

def multiply(a,b):
    x,y,z,w=a;u,v,s,t=b
    return unit((w*u+x*t+y*s-z*v,w*v-x*s+y*t+z*u,w*s+x*v-y*u+z*t,w*t-x*u-y*v-z*s))

def global_pose(bones,pose):
    result=[]
    for b,(pos,quat) in zip(bones,pose):
        parent=b["parent"]
        if parent>=0:
            p,q=result[parent];v=rotate(q,pos)
            pos=tuple(p[i]+v[i] for i in range(3));quat=multiply(q,quat)
        result.append((pos,quat))
    return result

def inventory(data):
    bones=skeleton(data);animations=clips(data)
    sampled=0;errors={}
    for clip in animations[:256]:
        if not bones:break
        try:
            for f in {0,clip["frames"]//2,clip["frames"]-1}:
                global_pose(bones,sample(data,bones,clip,f))
            sampled+=1
        except (ValueError,struct.error) as exc:
            errors[str(exc)]=errors.get(str(exc),0)+1
    return {"bones":len(bones),"procedural_bones":sum(b["procedure"]!=0 for b in bones),
            "local_clips":len(animations),"sampled_clips":sampled,"sample_limit":256,"unsupported":errors}

def attachments(data,bones):
    """Read local authored attachment transforms from supported studio headers."""
    if data[:4]!=b"IDST" or not 44<=integer(data,4)<=49:raise ValueError("MDL header")
    n,off=read("<2i",data,240)
    table(data,off,n,92,256)
    result={}
    for j in range(n):
        p=off+j*92
        name=string(data,p+integer(data,p))
        flags,bone=read("<2i",data,p+4)
        matrix=finite(read("<12f",data,p+12))
        if not 0<=bone<len(bones):raise ValueError("attachment bone")
        result[name]={"bone":bone,"flags":flags,"matrix":matrix}
    return result
