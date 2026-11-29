"""Decode bounded, opaque Source VTF preview tiles without third-party libraries."""
import struct

TILE=64

def decode_tile(data,tile=TILE,preserve_alpha=False,frame=None,preserve_aspect=False):
    def need(ok):
        if not ok:raise ValueError("unsupported or truncated VTF")
    def u16(p):return struct.unpack_from("<H",data,p)[0]
    def i32(p):return struct.unpack_from("<i",data,p)[0]
    def size(fmt,w,h):
        if fmt in (13,20):return ((w+3)//4)*((h+3)//4)*8
        if fmt in (14,15):return ((w+3)//4)*((h+3)//4)*16
        stride={0:4,1:4,2:3,3:3,4:2,5:1,6:2,8:1,11:4,12:4,16:4,17:2,18:2,19:2,21:2}.get(fmt)
        if stride is None:raise ValueError("unsupported VTF format")
        return w*h*stride
    need(len(data)>=64 and data[:4]==b"VTF\0" and i32(4)==7 and 1<=tile<=(512 if preserve_alpha else 128))
    minor,head=i32(8),i32(12)
    w,h=u16(16),u16(18)
    fmt,flags,mips=i32(52),i32(20),data[56]
    need(0<=minor<=5 and 64<=head<=len(data) and 1<=w<=8192 and 1<=h<=8192 and (u16(24)==1 if frame is None else 1<=u16(24)<=64 and 0<=frame<u16(24)) and not flags&0x4000 and 1<=mips<=15)
    if minor>=2:need(head>=65 and u16(63)==1)
    off=head
    if minor<3:
        if data[61] and data[62]:off+=size(i32(57),data[61],data[62])
    else:
        need(head>=80)
        resources=i32(68)
        need(0<=resources<=256 and 80+resources*8<=head)
        off=-1
        for j in range(resources):
            p=80+j*8
            if data[p:p+3]==b"\x30\0\0" and not data[p+3]&2:
                off=struct.unpack_from("<I",data,p+4)[0]
        need(off>=head)
    chosen=0
    while chosen<mips-1 and max(w>>chosen,h>>chosen)>tile*2:chosen+=1
    for level in range(mips-1,chosen,-1):
        off+=size(fmt,max(1,w>>level),max(1,h>>level))*u16(24)
    w,h=max(1,w>>chosen),max(1,h>>chosen)
    if frame is not None:off+=size(fmt,w,h)*frame
    need(off>=0 and off+size(fmt,w,h)<=len(data))
    def rgb565(value):
        return ((value>>11&31)*255//31,(value>>5&63)*255//63,(value&31)*255//31)
    def blend(a,b,x,y,div):
        return tuple((p*x+q*y)//div for p,q in zip(a,b))
    ow,oh=(min(w,tile),min(h,tile)) if preserve_aspect else (tile,tile)
    if preserve_aspect and max(w,h)>tile:
        ow=max(1,round(w*tile/max(w,h)));oh=max(1,round(h*tile/max(w,h)))
    out=bytearray(ow*oh*4)
    blocks={}
    for y in range(oh):
        for x in range(ow):
            sx,sy=x*w//ow,y*h//oh
            alpha=255
            if fmt in (13,14,15,20):
                blocksize=8 if fmt in (13,20) else 16
                pos=off+((sy//4)*((w+3)//4)+sx//4)*blocksize+(8 if blocksize==16 else 0)
                if pos not in blocks:
                    c0,c1,bits=struct.unpack_from("<HHI",data,pos)
                    a,b=rgb565(c0),rgb565(c1)
                    palette=(a,b,blend(a,b,2,1,3),blend(a,b,1,2,3)) if c0>c1 or blocksize==16 else (a,b,blend(a,b,1,1,2),(0,0,0))
                    blocks[pos]=(palette,bits)
                palette,bits=blocks[pos]
                pixel=sy%4*4+sx%4
                index=bits>>(pixel*2)&3
                r,g,b=palette[index]
                if preserve_alpha:
                    if fmt in (13,20):
                        c0,c1=struct.unpack_from("<HH",data,pos)
                        if c0<=c1 and index==3:alpha=0
                    elif fmt==14:
                        alpha=((data[pos-8+pixel//2]>>(4*(pixel%2)))&15)*17
                    else:
                        a0,a1=data[pos-8:pos-6]
                        values=[a0,a1]+([( (7-i)*a0+i*a1)//7 for i in range(1,7)] if a0>a1 else [((5-i)*a0+i*a1)//5 for i in range(1,5)]+[0,255])
                        code=int.from_bytes(data[pos-6:pos],"little")>>(pixel*3)&7
                        alpha=values[code]
            else:
                stride=size(fmt,1,1);p=off+(sy*w+sx)*stride
                if fmt in (0,2):r,g,b=data[p:p+3]
                elif fmt in (3,12,16):b,g,r=data[p:p+3]
                elif fmt==1:_,b,g,r=data[p:p+4]
                elif fmt==11:_,r,g,b=data[p:p+4]
                elif fmt in (5,6):r=g=b=data[p]
                elif fmt==8:r=g=b=255
                else:
                    v=u16(p)
                    if fmt==4:r,g,b=rgb565(v)
                    elif fmt==17:b,g,r=rgb565(v)
                    elif fmt==19:r,g,b=(v>>8&15)*17,(v>>4&15)*17,(v&15)*17
                    else:r,g,b=(v>>10&31)*255//31,(v>>5&31)*255//31,(v&31)*255//31
                if preserve_alpha:
                    if fmt in (0,12):alpha=data[p+3]
                    elif fmt in (1,11):alpha=data[p]
                    elif fmt==6:alpha=data[p+1]
                    elif fmt==8:alpha=data[p]
                    elif fmt==19:alpha=(v>>12&15)*17
                    elif fmt==21:alpha=255 if v&0x8000 else 0
            q=(y*ow+x)*4
            out[q:q+4]=bytes((r,g,b,alpha))
    return (ow,oh,bytes(out)) if preserve_aspect else bytes(out)
