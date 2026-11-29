package br.guimax.alienport;

import java.io.IOException;
import java.nio.*;
import java.util.*;

/** Bounded static world brush clipping; not Source physics or character movement. */
final class BspCollision {
    private final float[][] hulls;
    final int count;
    private BspCollision(float[][] hulls){this.hulls=hulls;count=hulls.length;}
    private static ByteBuffer lump(byte[] data,int id,int stride)throws IOException{
        if(data.length<1036)throw new IOException("BSP header");
        ByteBuffer h=ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
        if(h.getInt(0)!=0x50534256)throw new IOException("VBSP magic");
        int p=8+id*16,o=h.getInt(p),n=h.getInt(p+4);
        if(o<0||n<0||(long)o+n>data.length||n%stride!=0||h.getInt(p+12)!=0)throw new IOException("Collision lump "+id);
        return ByteBuffer.wrap(data,o,n).slice().order(ByteOrder.LITTLE_ENDIAN);
    }
    static BspCollision read(byte[] data)throws IOException{
        ByteBuffer planes=lump(data,1,20),nodes=lump(data,5,32),models=lump(data,14,48);
        ByteBuffer header=ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
        int leafVersion=header.getInt(8+10*16+8);
        if(leafVersion!=0&&leafVersion!=1)throw new IOException("Leaf version");
        int stride=leafVersion==0?56:32;
        ByteBuffer leaves=lump(data,10,stride),leafbrush=lump(data,17,2),brushes=lump(data,18,12),sides=lump(data,19,8);
        int bc=brushes.limit()/12,nc=nodes.limit()/32,lc=leaves.limit()/stride;
        if(models.limit()<48||bc>65536||nc>262144||lc>262144)throw new IOException("Collision limit");
        BitSet seenNodes=new BitSet(nc),seenLeaves=new BitSet(lc),selected=new BitSet(bc);
        ArrayDeque<Integer> stack=new ArrayDeque<>();stack.push(models.getInt(36));
        while(!stack.isEmpty()){
            int i=stack.pop();
            if(i>=0){
                if(i>=nc)throw new IOException("Node index");
                if(seenNodes.get(i))continue;
                seenNodes.set(i);stack.push(nodes.getInt(i*32+4));stack.push(nodes.getInt(i*32+8));
            }else{
                long li=-(long)i-1;
                if(li>=lc)throw new IOException("Leaf index");
                int l=(int)li;if(seenLeaves.get(l))continue;seenLeaves.set(l);
                int p=l*stride,f=Short.toUnsignedInt(leaves.getShort(p+24)),n=Short.toUnsignedInt(leaves.getShort(p+26));
                if((long)f+n>leafbrush.limit()/2)throw new IOException("Leafbrush range");
                for(int k=f;k<f+n;k++){
                    int b=Short.toUnsignedInt(leafbrush.getShort(k*2));
                    if(b>=bc)throw new IOException("Brush index");selected.set(b);
                }
            }
        }
        List<float[]> result=new ArrayList<>();int total=0;
        for(int b=selected.nextSetBit(0);b>=0;b=selected.nextSetBit(b+1)){
            int p=b*12,f=brushes.getInt(p),n=brushes.getInt(p+4),flags=brushes.getInt(p+8);
            if((flags&(1|2|8|0x10000))==0)continue;
            if(f<0||n<4||n>256||(long)f+n>sides.limit()/8)throw new IOException("Brush sides");
            if((total+=n)>250000)throw new IOException("Hull plane limit");
            float[] hull=new float[n*4];
            for(int i=0;i<n;i++){
                int plane=Short.toUnsignedInt(sides.getShort((f+i)*8))*20;
                if(plane>=planes.limit())throw new IOException("Brush plane");
                float x=planes.getFloat(plane),y=planes.getFloat(plane+4),z=planes.getFloat(plane+8),d=planes.getFloat(plane+12);
                float len=(float)Math.sqrt(x*x+y*y+z*z);
                if(!Float.isFinite(len)||len<.9f||len>1.1f||!Float.isFinite(d)||Math.abs(d)>1e7f)throw new IOException("Invalid plane");
                hull[i*4]=x/len;hull[i*4+1]=y/len;hull[i*4+2]=z/len;hull[i*4+3]=d/len;
            }
            result.add(hull);
        }
        return new BspCollision(result.toArray(new float[0][]));
    }
    /** Trace a point with a conservative expanded convex brush radius. */
    float fraction(float x,float y,float z,float dx,float dy,float dz,float radius){
        float nearest=1;
        for(float[] h:hulls){
            float enter=0,exit=nearest;boolean outside=false,canExit=false,miss=false;
            for(int i=0;i<h.length;i+=4){
                float a=h[i]*x+h[i+1]*y+h[i+2]*z-h[i+3]-radius;
                float b=a+h[i]*dx+h[i+1]*dy+h[i+2]*dz;
                if(a>0)outside=true;
                if(b>0)canExit=true;
                if(a>0&&b>0){miss=true;break;}
                if(a>b&&a>0)enter=Math.max(enter,(a-.125f)/(a-b));
                else if(b>a&&b>0)exit=Math.min(exit,a/(a-b));
                if(enter>exit){miss=true;break;}
            }
            if(miss)continue;
            if(!outside){if(!canExit)nearest=0;continue;}
            nearest=Math.max(0,Math.min(nearest,enter));
        }
        return nearest;
    }
    boolean occupied(float x,float y,float z,float radius){
        for(float[] h:hulls){
            boolean in=true;
            for(int i=0;i<h.length;i+=4)
                if(h[i]*x+h[i+1]*y+h[i+2]*z>h[i+3]+radius){in=false;break;}
            if(in)return true;
        }
        return false;
    }
    float[] move(float x,float y,float z,float dx,float dy,float dz,float radius){
        // Axis-separated sweeps preserve simple wall sliding without tunneling.
        x+=dx*fraction(x,y,z,dx,0,0,radius);
        y+=dy*fraction(x,y,z,0,dy,0,radius);
        z+=dz*fraction(x,y,z,0,0,dz,radius);
        return new float[]{x,y,z};
    }
}
